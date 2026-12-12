# Lesson 11 — A Godot extension in C

## Contents

- [Goal](#goal)
- [Concepts](#concepts)
- [Step 1: Generate the interface files](#step-1-generate-the-interface-files)
- [Step 2: Types that mirror Godot data](#step-2-types-that-mirror-godot-data)
- [Step 3: The API loader header](#step-3-the-api-loader-header)
- [Step 4: The API loader](#step-4-the-api-loader)
- [Step 5: The class helpers header](#step-5-the-class-helpers-header)
- [Step 6: The class helpers](#step-6-the-class-helpers)
- [Step 7: The entry point](#step-7-the-entry-point)
- [Step 8: Build](#step-8-build)
- [Credits](#credits)
- [Summary](#summary)

## Goal

Build the bridge that lets Godot 4.7 use C code: a GDExtension written directly against Godot's C interface, without the C++ helper library (godot-cpp).

## Concepts

**Shared library.** `make godot` builds `libgameai_godot.so`, a shared library: compiled code that another program loads while it runs. Godot loads it when the project opens, using the description in `gameai.gdextension` (lesson 12).

**Entry point.** Godot looks inside the library for one function whose name is given by `entry_symbol`: here `gameai_library_init`. Godot passes it:

- `get_proc_address`: a function that returns any interface function by name, such as `"classdb_register_extension_class6"`. Everything else comes from it.
- `library`: a pointer that identifies this extension in later calls.
- `init`: a struct to fill with the initialize and deinitialize callbacks.

**Initialization levels.** Godot starts in stages: CORE, SERVERS, SCENE, EDITOR. `initialize` is called once per level. Nodes belong to the SCENE level, so the classes are registered there.

**Godot types seen from C.** Godot hands its values over as raw memory:

- `StringName`: Godot's fast, unique string used for class, method and property names. C code reserves 8 bytes for it, creates it with `string_name_new_with_latin1_chars` and must release it with its destructor.
- `Variant`: Godot's "any type" box (24 bytes) used by GDScript.
- `Vector2`: two 32-bit floats, so C can read its fields directly.

The sizes come from `extension_api.json`, section `builtin_class_sizes`, configuration `float_64` (the official 64-bit build).

**Classes in C.** C has no classes. A Godot class written in C is a struct plus callbacks: Godot calls `create_instance` when a node is created, `free_instance` when it is deleted, and a virtual-method callback for `_process`. The struct's first field stores the engine object (a `Node2D`) that the C data is attached to.

**Two ways of calling a method:**

- **ptrcall**: the types are known exactly (statically typed GDScript, the engine itself); values arrive as raw C data.
- **call**: the types are not known (untyped GDScript); values arrive wrapped in `Variant` and must be checked before use.

Every exposed method needs both.

**Engine methods and hashes.** To call an engine method such as `Node2D.set_position`, the extension asks for its "method bind" with the class name, the method name and a **hash**: a number that identifies the exact signature (argument and return types). If a future Godot version changes the method, the hash lets Godot provide a compatible version. Hashes are listed in `extension_api.json`.

| Method | Hash |
|---|---|
| `Object.notification` | 4023243586 |
| `Node2D.get_position` | 3341600327 |
| `Node2D.set_position` | 743155724 |
| `Node2D.set_rotation` | 373806689 |

## Step 1: Generate the interface files

The header `gdextension_interface.h` describes every function Godot offers to extensions. It belongs to Godot (MIT license), so it is not stored in the repository: each developer generates it from the installed Godot. `.gitignore` already excludes it.

```bash
cd godot/extension/src
godot --headless --dump-gdextension-interface
cd ../../..
mkdir -p build
cd build
godot --headless --dump-extension-api
cd ..
```

This creates `godot/extension/src/gdextension_interface.h` and `build/extension_api.json`. `--headless` runs Godot without opening a window. The JSON file is only a reference for sizes and hashes; to find a class in it, search for its name, for example `grep -n '"name": "Node2D"' build/extension_api.json`, and open the file at that line in VS Code (`Ctrl+G` goes to a line number).

## Step 2: Types that mirror Godot data

Create `godot/extension/src/gd_types.h`:

```c
/*
 * gd_types.h - C types that mirror Godot data in memory.
 *
 * Godot passes its own types (StringName, String, Variant, Vector2...)
 * through the GDExtension interface as raw memory. C code only needs
 * blocks of the right size to hold them. The sizes come from the
 * "builtin_class_sizes" section of extension_api.json (configuration
 * "float_64": 64-bit Godot with single-precision floats, the official
 * build).
 */
#ifndef GD_TYPES_H
#define GD_TYPES_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "gdextension_interface.h"

/* Makes a function visible outside the shared library, so that Godot
 * can find the entry point by name. */
#if defined(_WIN32)
#define GD_EXPORT __declspec(dllexport)
#elif defined(__GNUC__)
#define GD_EXPORT __attribute__((visibility("default")))
#else
#define GD_EXPORT
#endif

/* Opaque types: only the size matters, the content belongs to Godot. */
typedef struct { uint8_t data[8]; }  GdStringName;
typedef struct { uint8_t data[8]; }  GdString;
typedef struct { uint8_t data[24]; } GdVariant;

/* Vector2 is two 32-bit floats in the official build, so its fields can
 * be used directly. */
typedef struct {
    float x;
    float y;
} GdVector2;

/* Values from extension_api.json, "global_enums". */
enum {
    GD_PROPERTY_HINT_NONE = 0,
    GD_PROPERTY_USAGE_STORAGE = 2,
    GD_PROPERTY_USAGE_EDITOR = 4,
    GD_PROPERTY_USAGE_DEFAULT = GD_PROPERTY_USAGE_STORAGE | GD_PROPERTY_USAGE_EDITOR,
    GD_NOTIFICATION_POSTINITIALIZE = 0
};

#endif /* GD_TYPES_H */
```

## Step 3: The API loader header

Create `godot/extension/src/gd_api.h`:

```c
/*
 * gd_api.h - Access to the Godot GDExtension interface.
 *
 * Godot gives the extension one function, get_proc_address, that returns
 * any other interface function by name. gd_api_load() asks for every
 * function this project uses once and keeps them in the global "gd"
 * struct. Engine methods (such as Node2D.set_position) can only be looked
 * up later, when the engine classes exist, by gd_api_load_methods().
 */
#ifndef GD_API_H
#define GD_API_H

#include "gd_types.h"

typedef struct {
    GDExtensionClassLibraryPtr library; /* identifies this extension */

    /* Interface functions. */
    GDExtensionInterfaceStringNameNewWithLatin1Chars        string_name_new;
    GDExtensionInterfaceStringNewWithUtf8Chars              string_new;
    GDExtensionInterfaceClassdbRegisterExtensionClass6      register_class;
    GDExtensionInterfaceClassdbRegisterExtensionClassMethod register_method;
    GDExtensionInterfaceClassdbRegisterExtensionClassProperty register_property;
    GDExtensionInterfaceClassdbConstructObject3             construct_object;
    GDExtensionInterfaceClassdbGetMethodBind                get_method_bind;
    GDExtensionInterfaceObjectSetInstance                   object_set_instance;
    GDExtensionInterfaceObjectSetInstanceBinding            object_set_instance_binding;
    GDExtensionInterfaceObjectMethodBindPtrcall             method_ptrcall;
    GDExtensionInterfaceMemAlloc2                           mem_alloc;
    GDExtensionInterfaceMemFree2                            mem_free;
    GDExtensionInterfaceVariantGetType                      variant_get_type;
    GDExtensionInterfacePrintError                          print_error;

    /* Destructors and operators of built-in types. */
    GDExtensionPtrDestructor        string_name_destroy;
    GDExtensionPtrDestructor        string_destroy;
    GDExtensionPtrOperatorEvaluator string_name_equal;

    /* Conversions between C values and Variant. */
    GDExtensionVariantFromTypeConstructorFunc variant_from_float;
    GDExtensionVariantFromTypeConstructorFunc variant_from_int;
    GDExtensionVariantFromTypeConstructorFunc variant_from_vector2;
    GDExtensionTypeFromVariantConstructorFunc float_from_variant;
    GDExtensionTypeFromVariantConstructorFunc int_from_variant;
    GDExtensionTypeFromVariantConstructorFunc vector2_from_variant;

    /* Engine methods, filled by gd_api_load_methods(). */
    GDExtensionMethodBindPtr object_notification;
    GDExtensionMethodBindPtr node2d_get_position;
    GDExtensionMethodBindPtr node2d_set_position;
    GDExtensionMethodBindPtr node2d_set_rotation;
} GdApi;

extern GdApi gd;

void gd_api_load(GDExtensionInterfaceGetProcAddress get_proc_address,
                 GDExtensionClassLibraryPtr library);
void gd_api_load_methods(void);

/* StringName helpers. A StringName made by gd_sn() must be released with
 * gd_sn_free(). */
void gd_sn(GdStringName *out, const char *text);
void gd_sn_free(GdStringName *name);
bool gd_sn_equals(GDExtensionConstStringNamePtr name, const char *text);

/* Calls on Node2D objects. */
GdVector2 gd_node2d_get_position(GDExtensionObjectPtr node);
void      gd_node2d_set_position(GDExtensionObjectPtr node, GdVector2 position);
void      gd_node2d_set_rotation(GDExtensionObjectPtr node, double radians);

/* Prints an error in the Godot output panel. */
#define GD_ERROR(message) gd.print_error((message), __func__, __FILE__, __LINE__, true)

#endif /* GD_API_H */
```

All interface functions live in one global struct, `gd`. Code anywhere in the extension calls, for example, `gd.mem_alloc(...)`.

## Step 4: The API loader

Create `godot/extension/src/gd_api.c`:

```c
/*
 * gd_api.c - Loads the GDExtension interface functions used by this project.
 */
#include "gd_api.h"

GdApi gd;

/* Shortcut: ask Godot for a function by name and cast it to its type. */
#define LOAD(field, type, name) gd.field = (type)get_proc_address(name)

void gd_api_load(GDExtensionInterfaceGetProcAddress get_proc_address,
                 GDExtensionClassLibraryPtr library)
{
    gd.library = library;

    LOAD(string_name_new, GDExtensionInterfaceStringNameNewWithLatin1Chars, "string_name_new_with_latin1_chars");
    LOAD(string_new, GDExtensionInterfaceStringNewWithUtf8Chars, "string_new_with_utf8_chars");
    LOAD(register_class, GDExtensionInterfaceClassdbRegisterExtensionClass6, "classdb_register_extension_class6");
    LOAD(register_method, GDExtensionInterfaceClassdbRegisterExtensionClassMethod, "classdb_register_extension_class_method");
    LOAD(register_property, GDExtensionInterfaceClassdbRegisterExtensionClassProperty, "classdb_register_extension_class_property");
    LOAD(construct_object, GDExtensionInterfaceClassdbConstructObject3, "classdb_construct_object3");
    LOAD(get_method_bind, GDExtensionInterfaceClassdbGetMethodBind, "classdb_get_method_bind");
    LOAD(object_set_instance, GDExtensionInterfaceObjectSetInstance, "object_set_instance");
    LOAD(object_set_instance_binding, GDExtensionInterfaceObjectSetInstanceBinding, "object_set_instance_binding");
    LOAD(method_ptrcall, GDExtensionInterfaceObjectMethodBindPtrcall, "object_method_bind_ptrcall");
    LOAD(mem_alloc, GDExtensionInterfaceMemAlloc2, "mem_alloc2");
    LOAD(mem_free, GDExtensionInterfaceMemFree2, "mem_free2");
    LOAD(variant_get_type, GDExtensionInterfaceVariantGetType, "variant_get_type");
    LOAD(print_error, GDExtensionInterfacePrintError, "print_error");

    /* These helpers are only needed here, so they are local variables. */
    GDExtensionInterfaceVariantGetPtrDestructor get_destructor =
        (GDExtensionInterfaceVariantGetPtrDestructor)get_proc_address("variant_get_ptr_destructor");
    GDExtensionInterfaceVariantGetPtrOperatorEvaluator get_operator =
        (GDExtensionInterfaceVariantGetPtrOperatorEvaluator)get_proc_address("variant_get_ptr_operator_evaluator");
    GDExtensionInterfaceGetVariantFromTypeConstructor get_from_type =
        (GDExtensionInterfaceGetVariantFromTypeConstructor)get_proc_address("get_variant_from_type_constructor");
    GDExtensionInterfaceGetVariantToTypeConstructor get_to_type =
        (GDExtensionInterfaceGetVariantToTypeConstructor)get_proc_address("get_variant_to_type_constructor");

    gd.string_name_destroy = get_destructor(GDEXTENSION_VARIANT_TYPE_STRING_NAME);
    gd.string_destroy = get_destructor(GDEXTENSION_VARIANT_TYPE_STRING);
    gd.string_name_equal = get_operator(GDEXTENSION_VARIANT_OP_EQUAL,
                                        GDEXTENSION_VARIANT_TYPE_STRING_NAME,
                                        GDEXTENSION_VARIANT_TYPE_STRING_NAME);

    gd.variant_from_float = get_from_type(GDEXTENSION_VARIANT_TYPE_FLOAT);
    gd.variant_from_int = get_from_type(GDEXTENSION_VARIANT_TYPE_INT);
    gd.variant_from_vector2 = get_from_type(GDEXTENSION_VARIANT_TYPE_VECTOR2);
    gd.float_from_variant = get_to_type(GDEXTENSION_VARIANT_TYPE_FLOAT);
    gd.int_from_variant = get_to_type(GDEXTENSION_VARIANT_TYPE_INT);
    gd.vector2_from_variant = get_to_type(GDEXTENSION_VARIANT_TYPE_VECTOR2);
}

/* Looks up one engine method. The hash identifies the exact signature;
 * it is listed next to the method in extension_api.json. */
static GDExtensionMethodBindPtr method(const char *class_name, const char *method_name,
                                       GDExtensionInt hash)
{
    GdStringName cls, name;
    gd_sn(&cls, class_name);
    gd_sn(&name, method_name);
    GDExtensionMethodBindPtr bind = gd.get_method_bind(&cls, &name, hash);
    gd_sn_free(&cls);
    gd_sn_free(&name);
    if (bind == NULL) {
        GD_ERROR("Engine method not found (wrong name or hash).");
    }
    return bind;
}

void gd_api_load_methods(void)
{
    gd.object_notification = method("Object", "notification", 4023243586);
    gd.node2d_get_position = method("Node2D", "get_position", 3341600327);
    gd.node2d_set_position = method("Node2D", "set_position", 743155724);
    gd.node2d_set_rotation = method("Node2D", "set_rotation", 373806689);
}

void gd_sn(GdStringName *out, const char *text)
{
    gd.string_name_new(out, text, false);
}

void gd_sn_free(GdStringName *name)
{
    gd.string_name_destroy(name);
}

bool gd_sn_equals(GDExtensionConstStringNamePtr name, const char *text)
{
    GdStringName other;
    GDExtensionBool equal = false;
    gd_sn(&other, text);
    gd.string_name_equal(name, &other, &equal);
    gd_sn_free(&other);
    return equal;
}

GdVector2 gd_node2d_get_position(GDExtensionObjectPtr node)
{
    GdVector2 position = { 0.0f, 0.0f };
    gd.method_ptrcall(gd.node2d_get_position, node, NULL, &position);
    return position;
}

void gd_node2d_set_position(GDExtensionObjectPtr node, GdVector2 position)
{
    GDExtensionConstTypePtr args[1] = { &position };
    gd.method_ptrcall(gd.node2d_set_position, node, args, NULL);
}

void gd_node2d_set_rotation(GDExtensionObjectPtr node, double radians)
{
    /* In ptrcall, every float argument travels as a double. */
    GDExtensionConstTypePtr args[1] = { &radians };
    gd.method_ptrcall(gd.node2d_set_rotation, node, args, NULL);
}
```

Points to notice:

- The `LOAD` macro avoids writing the same cast 14 times. `(type)` converts the generic function pointer returned by `get_proc_address` into the exact function type, which is how the interface is meant to be used.
- Engine methods are looked up in `gd_api_load_methods`, called at the SCENE level, because engine classes do not exist yet when `gd_api_load` runs.
- `gd_node2d_set_rotation` passes a `double`: in ptrcall, every float argument travels as a 64-bit `double`, even when the engine stores it as a 32-bit `float`.

## Step 5: The class helpers header

Create `godot/extension/src/gd_class.h`:

```c
/*
 * gd_class.h - Registers C structs as Godot classes.
 *
 * C has no classes, so a Godot class written in C is three things:
 *   1. a C struct whose FIRST field is "GDExtensionObjectPtr object"
 *      (the Godot object this struct is attached to);
 *   2. a GdClassInfo that describes the struct to Godot;
 *   3. "fields": struct members exposed as Godot properties, visible in
 *      the Inspector and usable from GDScript (node.max_speed = 200).
 *
 * gd_bind_field() creates a getter (get_<name>), a setter (set_<name>)
 * and the property itself from just the member's type and position
 * (offsetof) inside the struct.
 */
#ifndef GD_CLASS_H
#define GD_CLASS_H

#include "gd_types.h"

typedef void (*GdLifecycleFn)(void *self);
typedef void (*GdProcessFn)(void *self, double delta);

typedef struct {
    const char   *name;      /* class name seen in Godot, e.g. "SteeringAgent2D" */
    const char   *parent;    /* engine class it extends, e.g. "Node2D"          */
    size_t        size;      /* sizeof(the C struct)                             */
    GdLifecycleFn construct; /* sets default values; may be NULL                 */
    GdLifecycleFn destruct;  /* releases resources; may be NULL                  */
    GdProcessFn   process;   /* Godot's _process(delta); may be NULL             */
} GdClassInfo;

typedef enum {
    GD_FIELD_FLOAT,   /* C type double    - Godot float   */
    GD_FIELD_INT,     /* C type int64_t   - Godot int     */
    GD_FIELD_VECTOR2  /* C type GdVector2 - Godot Vector2 */
} GdFieldType;

/* The info must stay valid while the extension is loaded (use static). */
void gd_register_class(const GdClassInfo *info);

/* Exposes a struct member as a property. read_only = true creates only
 * the getter. */
void gd_bind_field(const GdClassInfo *info, const char *property,
                   GdFieldType type, size_t offset, bool read_only);

#endif /* GD_CLASS_H */
```

The design goal: an AI node should describe **what** it exposes (a property name, a type and the field's position in the struct) and not repeat the long registration code. `offsetof(Struct, field)` (from `stddef.h`) gives the position of a field in bytes from the start of the struct.

## Step 6: The class helpers

Create `godot/extension/src/gd_class.c`:

```c
/*
 * gd_class.c - Class registration and property binding.
 */
#include <stdio.h>
#include <string.h>

#include "gd_api.h"
#include "gd_class.h"

/* ---------------------------------------------------------------------
 * Object creation and destruction
 * ------------------------------------------------------------------- */

/* Every class struct starts with this field (see gd_class.h). */
typedef struct {
    GDExtensionObjectPtr object;
} GdHeader;

static const GDExtensionInstanceBindingCallbacks no_binding_callbacks = { NULL, NULL, NULL };

/* Called by Godot whenever a node of one of our classes is created. */
static GDExtensionObjectPtr create_instance(void *class_userdata,
                                            GDExtensionBool notify_postinitialize)
{
    const GdClassInfo *info = class_userdata;
    GdStringName name;

    /* 1. Create the engine object of the parent class (Node2D). */
    gd_sn(&name, info->parent);
    GDExtensionObjectPtr object = gd.construct_object(&name);
    gd_sn_free(&name);

    /* 2. Create our C struct, all bytes zero, and run its constructor. */
    void *self = gd.mem_alloc(info->size, false);
    memset(self, 0, info->size);
    ((GdHeader *)self)->object = object;
    if (info->construct != NULL) {
        info->construct(self);
    }

    /* 3. Attach the struct to the engine object. */
    gd_sn(&name, info->name);
    gd.object_set_instance(object, &name, self);
    gd_sn_free(&name);
    gd.object_set_instance_binding(object, gd.library, self, &no_binding_callbacks);

    /* 4. Tell the object that construction is finished, when asked to. */
    if (notify_postinitialize) {
        int64_t what = GD_NOTIFICATION_POSTINITIALIZE;
        GDExtensionBool reversed = false;
        GDExtensionConstTypePtr args[2] = { &what, &reversed };
        gd.method_ptrcall(gd.object_notification, object, args, NULL);
    }
    return object;
}

/* Called by Godot when the node is deleted. Godot frees its own object;
 * only our struct is freed here. */
static void free_instance(void *class_userdata, GDExtensionClassInstancePtr instance)
{
    const GdClassInfo *info = class_userdata;
    if (instance == NULL) {
        return;
    }
    if (info->destruct != NULL) {
        info->destruct(instance);
    }
    gd.mem_free(instance, false);
}

/* ---------------------------------------------------------------------
 * Virtual methods (_process)
 * ------------------------------------------------------------------- */

/* Godot asks, once per virtual method name, whether the class overrides
 * it. Returning non-NULL means "yes"; the returned pointer comes back in
 * call_virtual(). The class info itself is used for that. */
static void *get_virtual(void *class_userdata, GDExtensionConstStringNamePtr name,
                         uint32_t hash)
{
    const GdClassInfo *info = class_userdata;
    (void)hash;
    if (info->process != NULL && gd_sn_equals(name, "_process")) {
        return class_userdata;
    }
    return NULL;
}

static void call_virtual(GDExtensionClassInstancePtr instance,
                         GDExtensionConstStringNamePtr name, void *userdata,
                         const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret)
{
    const GdClassInfo *info = userdata;
    (void)name;
    (void)ret;
    /* _process has one argument, delta, passed as a pointer to double. */
    info->process(instance, *(const double *)args[0]);
}

void gd_register_class(const GdClassInfo *info)
{
    GdStringName name, parent;
    gd_sn(&name, info->name);
    gd_sn(&parent, info->parent);

    GDExtensionClassCreationInfo6 creation = {
        .is_virtual = false,
        .is_abstract = false,
        .is_exposed = true,
        /* Runtime class: the AI only runs when the game runs, not while
         * the scene is being edited. */
        .is_runtime = true,
        .create_instance_func = create_instance,
        .free_instance_func = free_instance,
        .get_virtual_call_data_func = get_virtual,
        .call_virtual_with_data_func = call_virtual,
        .class_userdata = (void *)info,
    };
    gd.register_class(gd.library, &name, &parent, &creation);

    gd_sn_free(&name);
    gd_sn_free(&parent);
}

/* ---------------------------------------------------------------------
 * Field binding
 * ------------------------------------------------------------------- */

typedef struct {
    GdFieldType type;
    size_t      offset;
} GdField;

/* Descriptors must outlive the registration, so they live here. */
#define GD_MAX_FIELDS 64
static GdField fields[GD_MAX_FIELDS];
static int field_count = 0;

static GDExtensionVariantType variant_type(GdFieldType type)
{
    switch (type) {
    case GD_FIELD_FLOAT:   return GDEXTENSION_VARIANT_TYPE_FLOAT;
    case GD_FIELD_INT:     return GDEXTENSION_VARIANT_TYPE_INT;
    case GD_FIELD_VECTOR2: return GDEXTENSION_VARIANT_TYPE_VECTOR2;
    }
    return GDEXTENSION_VARIANT_TYPE_NIL;
}

static size_t field_size(GdFieldType type)
{
    switch (type) {
    case GD_FIELD_FLOAT:   return sizeof(double);
    case GD_FIELD_INT:     return sizeof(int64_t);
    case GD_FIELD_VECTOR2: return sizeof(GdVector2);
    }
    return 0;
}

static void *field_address(GDExtensionClassInstancePtr instance, const GdField *field)
{
    return (char *)instance + field->offset;
}

/* Godot calls methods in two ways:
 *   ptrcall - types are known exactly; values arrive as raw C data;
 *   call    - types are not known (GDScript without type hints); values
 *             arrive wrapped in Variant and must be checked. */

static void getter_ptrcall(void *userdata, GDExtensionClassInstancePtr instance,
                           const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret)
{
    const GdField *field = userdata;
    (void)args;
    memcpy(ret, field_address(instance, field), field_size(field->type));
}

static void getter_call(void *userdata, GDExtensionClassInstancePtr instance,
                        const GDExtensionConstVariantPtr *args, GDExtensionInt arg_count,
                        GDExtensionVariantPtr ret, GDExtensionCallError *error)
{
    const GdField *field = userdata;
    (void)args;
    if (arg_count != 0) {
        error->error = GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
        error->expected = 0;
        return;
    }
    void *value = field_address(instance, field);
    switch (field->type) {
    case GD_FIELD_FLOAT:   gd.variant_from_float(ret, value); break;
    case GD_FIELD_INT:     gd.variant_from_int(ret, value); break;
    case GD_FIELD_VECTOR2: gd.variant_from_vector2(ret, value); break;
    }
}

static void setter_ptrcall(void *userdata, GDExtensionClassInstancePtr instance,
                           const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret)
{
    const GdField *field = userdata;
    (void)ret;
    memcpy(field_address(instance, field), args[0], field_size(field->type));
}

static void setter_call(void *userdata, GDExtensionClassInstancePtr instance,
                        const GDExtensionConstVariantPtr *args, GDExtensionInt arg_count,
                        GDExtensionVariantPtr ret, GDExtensionCallError *error)
{
    const GdField *field = userdata;
    (void)ret;
    if (arg_count != 1) {
        error->error = (arg_count < 1) ? GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS
                                       : GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
        error->expected = 1;
        return;
    }

    GDExtensionVariantType got = gd.variant_get_type(args[0]);
    GDExtensionVariantPtr arg = (GDExtensionVariantPtr)args[0];
    void *value = field_address(instance, field);

    if (field->type == GD_FIELD_FLOAT && got == GDEXTENSION_VARIANT_TYPE_INT) {
        /* Accept whole numbers for float properties (speed = 200). */
        int64_t whole;
        gd.int_from_variant(&whole, arg);
        *(double *)value = (double)whole;
        return;
    }
    if (got != variant_type(field->type)) {
        error->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
        error->argument = 0;
        error->expected = variant_type(field->type);
        return;
    }
    switch (field->type) {
    case GD_FIELD_FLOAT:   gd.float_from_variant(value, arg); break;
    case GD_FIELD_INT:     gd.int_from_variant(value, arg); break;
    case GD_FIELD_VECTOR2: gd.vector2_from_variant(value, arg); break;
    }
}

/* A GDExtensionPropertyInfo points to a StringName and a String that the
 * caller owns. This struct keeps them together so they can be freed. */
typedef struct {
    GDExtensionPropertyInfo info;
    GdStringName name;
    GdStringName class_name;
    GdString     hint_string;
} GdProperty;

static void property_make(GdProperty *p, GDExtensionVariantType type, const char *name)
{
    gd_sn(&p->name, name);
    gd_sn(&p->class_name, "");
    gd.string_new(&p->hint_string, "");
    p->info.type = type;
    p->info.name = &p->name;
    p->info.class_name = &p->class_name;
    p->info.hint = GD_PROPERTY_HINT_NONE;
    p->info.hint_string = &p->hint_string;
    p->info.usage = GD_PROPERTY_USAGE_DEFAULT;
}

static void property_free(GdProperty *p)
{
    gd_sn_free(&p->name);
    gd_sn_free(&p->class_name);
    gd.string_destroy(&p->hint_string);
}

static void register_method(const char *class_name, const char *method_name,
                            GdField *field, bool is_getter)
{
    GdStringName cls, name;
    GdProperty value;
    GDExtensionClassMethodArgumentMetadata metadata = GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;

    gd_sn(&cls, class_name);
    gd_sn(&name, method_name);
    property_make(&value, variant_type(field->type), is_getter ? "" : "value");

    GDExtensionClassMethodInfo method = {
        .name = &name,
        .method_userdata = field,
        .call_func = is_getter ? getter_call : setter_call,
        .ptrcall_func = is_getter ? getter_ptrcall : setter_ptrcall,
        .method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT,
        .has_return_value = is_getter,
        .return_value_info = is_getter ? &value.info : NULL,
        .return_value_metadata = metadata,
        .argument_count = is_getter ? 0 : 1,
        .arguments_info = is_getter ? NULL : &value.info,
        .arguments_metadata = is_getter ? NULL : &metadata,
    };
    gd.register_method(gd.library, &cls, &method);

    property_free(&value);
    gd_sn_free(&cls);
    gd_sn_free(&name);
}

void gd_bind_field(const GdClassInfo *info, const char *property,
                   GdFieldType type, size_t offset, bool read_only)
{
    char getter[128];
    char setter[128];
    GdStringName cls, getter_name, setter_name;
    GdProperty prop;

    if (field_count >= GD_MAX_FIELDS) {
        GD_ERROR("Too many fields: increase GD_MAX_FIELDS.");
        return;
    }
    GdField *field = &fields[field_count++];
    field->type = type;
    field->offset = offset;

    snprintf(getter, sizeof(getter), "get_%s", property);
    snprintf(setter, sizeof(setter), "set_%s", property);

    register_method(info->name, getter, field, true);
    if (!read_only) {
        register_method(info->name, setter, field, false);
    }

    gd_sn(&cls, info->name);
    gd_sn(&getter_name, getter);
    gd_sn(&setter_name, read_only ? "" : setter);
    property_make(&prop, variant_type(type), property);
    if (read_only) {
        /* Shown in the Inspector but not saved in the scene file. */
        prop.info.usage = GD_PROPERTY_USAGE_EDITOR;
    }
    gd.register_property(gd.library, &cls, &prop.info, &setter_name, &getter_name);

    property_free(&prop);
    gd_sn_free(&cls);
    gd_sn_free(&getter_name);
    gd_sn_free(&setter_name);
}
```

How it works, from top to bottom:

1. **`create_instance`** builds the engine object of the parent class, allocates the C struct with Godot's allocator (`mem_alloc2`), zeroes it, calls the class constructor and attaches the struct to the object. Godot 4.7 also asks for the `POSTINITIALIZE` notification to be sent once construction is complete.
2. **`free_instance`** calls the destructor and frees only the C struct; Godot frees its own object.
3. **`get_virtual`** answers "does this class override `_process`?". It returns the class info as a non-`NULL` marker, and Godot passes that pointer back to **`call_virtual`** every frame.
4. **`gd_register_class`** fills `GDExtensionClassCreationInfo6`. `is_runtime = true` makes the class active only while the game runs: in the editor the node is a placeholder, so agents do not walk away while a scene is being edited.
5. **Field binding.** One `GdField` (type and offset) describes each property. The same four functions (`getter_ptrcall`, `getter_call`, `setter_ptrcall`, `setter_call`) serve every property of every class, because the `GdField` arrives as `method_userdata`. Each descriptor lives in a static array, since Godot keeps the pointer for as long as the extension is loaded.
6. **`setter_call`** checks the argument count and type, and accepts a whole number for a `float` property, so that GDScript can write `agent.max_speed = 200`.
7. **`GdProperty`** keeps a `GDExtensionPropertyInfo` together with the `StringName` and `String` objects it points to, so they can be released after registration.

## Step 7: The entry point

Create `godot/extension/src/gameai_extension.c`. This first version registers no class yet; lesson 12 adds the two AI nodes.

```c
/*
 * gameai_extension.c - Entry point of the Godot extension.
 *
 * Godot loads libgameai_godot.so and calls gameai_library_init(), the
 * function named by "entry_symbol" in gameai.gdextension. Godot then calls
 * initialize() once per initialization level (core, servers, scene,
 * editor). Node classes are registered at the SCENE level.
 */
#include "gd_api.h"

static void initialize(void *userdata, GDExtensionInitializationLevel level)
{
    (void)userdata;
    if (level != GDEXTENSION_INITIALIZATION_SCENE) {
        return;
    }
    gd_api_load_methods();
}

static void deinitialize(void *userdata, GDExtensionInitializationLevel level)
{
    (void)userdata;
    (void)level;
    /* Godot unregisters the classes by itself. */
}

GD_EXPORT GDExtensionBool gameai_library_init(GDExtensionInterfaceGetProcAddress get_proc_address,
                                              GDExtensionClassLibraryPtr library,
                                              GDExtensionInitialization *init)
{
    gd_api_load(get_proc_address, library);
    init->initialize = initialize;
    init->deinitialize = deinitialize;
    init->userdata = NULL;
    init->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
    return true;
}
```

`(void)userdata;` tells the compiler that the parameter is unused on purpose, which silences the `-Wextra` warning about it.

## Step 8: Build

```bash
make godot
```

The result is `godot/project/bin/libgameai_godot.so`. The `godot` rule of the `Makefile` compiles the extension files **and** the core files together with `-fPIC -shared` (position independent code, required for shared libraries), so the `.so` contains the whole AI library and needs nothing else at run time.

## Credits

The structure of this bridge (entry point, API loader, ptrcall and call wrappers, virtual `_process`) follows the approach of the official Godot tutorial "GDExtension C example" (Godot Engine documentation, license CC BY 3.0, <https://docs.godotengine.org/en/stable/engine_details/engine_api/gdextension/gdextension_c_example.html>). The code of this course is its own: it targets the Godot 4.7 interface (`classdb_register_extension_class6`, `classdb_construct_object3`, `mem_alloc2`, `mem_free2`) and replaces per-type wrappers with a generic field-binding mechanism.

## Summary

The extension loads into Godot and has helpers that turn C structs into Godot classes with a few lines each. The next lesson writes the two AI nodes and a playable demo scene.
