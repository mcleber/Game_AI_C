# Lesson 09 — Neural networks from scratch

## Contents

- [Goal](#goal)
- [Concepts](#concepts)
- [Step 1: The header](#step-1-the-header)
- [Step 2: The implementation](#step-2-the-implementation)
- [Step 3: The test](#step-3-the-test)
- [Step 4: Build and run](#step-4-build-and-run)
- [Summary](#summary)

## Goal

Write a small fully connected neural network, also called a multilayer perceptron (MLP), with training by backpropagation, and teach it the XOR function.

## Concepts

**A neuron** receives numbers (inputs), multiplies each by a **weight**, adds them together with a **bias**, and passes the sum through an **activation function**:

```text
a = tanh(bias + w1*x1 + w2*x2 + ... + wn*xn)
```

`tanh` (hyperbolic tangent) squeezes any number into `(-1, 1)`. Without a non-linear activation like this, many layers would collapse into a single linear formula and could not learn curved decisions.

**A network** is a list of layers. Layer 0 holds the inputs; the last layer gives the outputs; the layers in between are **hidden layers**. Every neuron is connected to every neuron of the previous layer ("fully connected"). Shape `2-4-1` means 2 inputs, 4 hidden neurons, 1 output, for a total of `2*4 + 4` (weights and biases of the hidden layer) `+ 4*1 + 1` (output layer) = 17 parameters.

**The forward pass** computes the layers one after the other, from the inputs to the outputs.

**Training** changes the parameters so that the output gets closer to a known correct answer (the **target**):

1. Error of an output: `output - target`. The total error is the sum of the squares.
2. **Backpropagation** (Rumelhart, Hinton and Williams, 1986) computes, for every parameter, how much the error changes when that parameter changes a little: the **gradient**. It starts at the output layer and goes backward, one layer at a time. Each neuron gets a **delta**:
   - output neuron: `delta = (output - target) * (1 - output²)`;
   - hidden neuron: `delta = (sum of next_delta * connecting_weight) * (1 - a²)`.

   `1 - a²` is the derivative of `tanh` (the slope of the curve at that point), written with the neuron's own output `a`.
3. **Stochastic gradient descent (SGD)** moves each parameter a small step against its gradient: `weight -= learning_rate * delta * input`. "Stochastic" because the update happens after each single example instead of after the whole data set.

**XOR** (exclusive or) outputs 1 when exactly one of two inputs is 1. No single straight line separates its 1s from its 0s, so a network without a hidden layer cannot learn it. That makes it the classic first test of a working implementation.

**Memory layout.** All weights and biases are stored in **one flat array** (`params`), layer after layer: the weights of layer 1 (one row of `n_in` weights per neuron), then the biases of layer 1, then layer 2, and so on. Lesson 10 needs this: a whole network can then be copied, mutated and crossed as a plain array of floats.

## Step 1: The header

Create `core/include/gameai/nn.h`:

```c
/*
 * nn.h - Small fully connected neural network (multilayer perceptron, MLP).
 *
 * The network is a list of layers of neurons. Every neuron of one layer
 * is connected to every neuron of the next layer by a weight. Each neuron
 * also has a bias. A neuron computes
 *     a = tanh(bias + sum(weight_i * input_i))
 * where tanh (hyperbolic tangent) squeezes the result into (-1, 1).
 *
 * All weights and biases ("parameters") are stored in one flat array,
 * layer after layer: first the weights of layer 1 (one row per neuron),
 * then the biases of layer 1, then layer 2, and so on. The flat layout
 * makes it easy to copy a whole network, which neuroevolution needs.
 *
 * Training uses backpropagation with stochastic gradient descent (SGD):
 * after each example, every parameter moves a little in the direction
 * that reduces the error. Reference: D. E. Rumelhart, G. E. Hinton and
 * R. J. Williams, "Learning representations by back-propagating errors",
 * Nature, 1986.
 */
#ifndef GAMEAI_NN_H
#define GAMEAI_NN_H

#include "gameai/rng.h"

#define GAI_NN_MAX_LAYERS 6

typedef struct {
    int    layer_count;               /* input + hidden + output layers */
    int    sizes[GAI_NN_MAX_LAYERS];  /* neurons per layer              */
    int    param_count;
    float *params;                    /* weights and biases             */
    int    neuron_count;
    float *activations;               /* output of every neuron         */
    float *deltas;                    /* error signals for training     */
} gai_nn;

/* sizes[0] is the input size, sizes[layer_count - 1] the output size.
 * Parameters start small and random. Returns 0 on success, -1 on error. */
int  gai_nn_init(gai_nn *nn, const int *sizes, int layer_count, gai_rng *rng);
void gai_nn_free(gai_nn *nn);

/* Runs the network. Returns a pointer to the output layer values
 * (valid until the next call). */
const float *gai_nn_forward(gai_nn *nn, const float *input);

/* One training step on one example. Returns the squared error before
 * the update. learning_rate is usually between 0.01 and 0.5. */
float gai_nn_train(gai_nn *nn, const float *input, const float *target,
                   float learning_rate);

#endif /* GAMEAI_NN_H */
```

## Step 2: The implementation

Create `core/src/nn.c`:

```c
/*
 * nn.c - Multilayer perceptron implementation.
 */
#include <math.h>
#include <stdlib.h>

#include "gameai/nn.h"

/* Index of the first neuron of a layer inside activations/deltas. */
static int neuron_offset(const gai_nn *nn, int layer)
{
    int offset = 0;
    for (int l = 0; l < layer; l++) {
        offset += nn->sizes[l];
    }
    return offset;
}

/* Index of the first weight of a layer (layer >= 1) inside params.
 * The biases of that layer come right after its weights. */
static int param_offset(const gai_nn *nn, int layer)
{
    int offset = 0;
    for (int l = 1; l < layer; l++) {
        offset += nn->sizes[l] * nn->sizes[l - 1] + nn->sizes[l];
    }
    return offset;
}

int gai_nn_init(gai_nn *nn, const int *sizes, int layer_count, gai_rng *rng)
{
    nn->params = NULL;
    nn->activations = NULL;
    nn->deltas = NULL;
    if (layer_count < 2 || layer_count > GAI_NN_MAX_LAYERS) {
        return -1;
    }

    nn->layer_count = layer_count;
    nn->neuron_count = 0;
    nn->param_count = 0;
    for (int l = 0; l < layer_count; l++) {
        if (sizes[l] <= 0) {
            return -1;
        }
        nn->sizes[l] = sizes[l];
        nn->neuron_count += sizes[l];
        if (l > 0) {
            nn->param_count += sizes[l] * sizes[l - 1] + sizes[l];
        }
    }

    nn->params = malloc(sizeof(float) * (size_t)nn->param_count);
    nn->activations = calloc((size_t)nn->neuron_count, sizeof(float));
    nn->deltas = calloc((size_t)nn->neuron_count, sizeof(float));
    if (nn->params == NULL || nn->activations == NULL || nn->deltas == NULL) {
        gai_nn_free(nn);
        return -1;
    }

    /* Random weights in [-1/sqrt(n), 1/sqrt(n)], where n is the number of
     * inputs of the neuron. Biases start at 0. */
    for (int l = 1; l < layer_count; l++) {
        float limit = 1.0f / sqrtf((float)sizes[l - 1]);
        float *w = nn->params + param_offset(nn, l);
        int weights = sizes[l] * sizes[l - 1];
        for (int i = 0; i < weights; i++) {
            w[i] = gai_rng_range(rng, -limit, limit);
        }
        for (int i = 0; i < sizes[l]; i++) {
            w[weights + i] = 0.0f;
        }
    }
    return 0;
}

void gai_nn_free(gai_nn *nn)
{
    free(nn->params);
    free(nn->activations);
    free(nn->deltas);
    nn->params = NULL;
    nn->activations = NULL;
    nn->deltas = NULL;
}

const float *gai_nn_forward(gai_nn *nn, const float *input)
{
    float *in_layer = nn->activations; /* layer 0 = copy of the input */
    for (int i = 0; i < nn->sizes[0]; i++) {
        in_layer[i] = input[i];
    }

    for (int l = 1; l < nn->layer_count; l++) {
        int n_in = nn->sizes[l - 1];
        int n_out = nn->sizes[l];
        const float *prev = nn->activations + neuron_offset(nn, l - 1);
        float *out = nn->activations + neuron_offset(nn, l);
        const float *w = nn->params + param_offset(nn, l);
        const float *bias = w + n_out * n_in;

        for (int j = 0; j < n_out; j++) {
            float sum = bias[j];
            for (int i = 0; i < n_in; i++) {
                sum += w[j * n_in + i] * prev[i];
            }
            out[j] = tanhf(sum);
        }
    }
    return nn->activations + neuron_offset(nn, nn->layer_count - 1);
}

float gai_nn_train(gai_nn *nn, const float *input, const float *target,
                   float learning_rate)
{
    int last = nn->layer_count - 1;
    const float *output = gai_nn_forward(nn, input);
    float *out_delta = nn->deltas + neuron_offset(nn, last);
    float error = 0.0f;

    /* Output layer: delta = (output - target) * tanh'(sum).
     * tanh'(sum) can be written with the output itself: 1 - a^2. */
    for (int j = 0; j < nn->sizes[last]; j++) {
        float diff = output[j] - target[j];
        error += diff * diff;
        out_delta[j] = diff * (1.0f - output[j] * output[j]);
    }

    /* Hidden layers, from the back to the front: each neuron receives the
     * deltas of the next layer, weighted by the connecting weights. */
    for (int l = last - 1; l >= 1; l--) {
        int n_here = nn->sizes[l];
        int n_next = nn->sizes[l + 1];
        const float *a = nn->activations + neuron_offset(nn, l);
        float *delta = nn->deltas + neuron_offset(nn, l);
        const float *next_delta = nn->deltas + neuron_offset(nn, l + 1);
        const float *w_next = nn->params + param_offset(nn, l + 1);

        for (int i = 0; i < n_here; i++) {
            float sum = 0.0f;
            for (int j = 0; j < n_next; j++) {
                sum += w_next[j * n_here + i] * next_delta[j];
            }
            delta[i] = sum * (1.0f - a[i] * a[i]);
        }
    }

    /* Update: parameter -= learning_rate * gradient. */
    for (int l = 1; l < nn->layer_count; l++) {
        int n_in = nn->sizes[l - 1];
        int n_out = nn->sizes[l];
        const float *prev = nn->activations + neuron_offset(nn, l - 1);
        const float *delta = nn->deltas + neuron_offset(nn, l);
        float *w = nn->params + param_offset(nn, l);
        float *bias = w + n_out * n_in;

        for (int j = 0; j < n_out; j++) {
            for (int i = 0; i < n_in; i++) {
                w[j * n_in + i] -= learning_rate * delta[j] * prev[i];
            }
            bias[j] -= learning_rate * delta[j];
        }
    }
    return error;
}
```

Points to notice:

- `neuron_offset` and `param_offset` compute where each layer starts inside the flat arrays. Weight `j, i` of a layer (from input `i` to neuron `j`) is at `w[j * n_in + i]`.
- Initial weights are random in `[-1/√n, 1/√n]`, where `n` is the number of inputs of the neuron. Starting small keeps `tanh` in its steep middle part, where learning is fastest; starting random makes the neurons differ from each other.
- `gai_nn_train` runs a forward pass first, because backpropagation needs the activations of every layer.

## Step 3: The test

Create `tests/test_nn.c`:

```c
/*
 * test_nn.c - Tests for the neural network: it must learn XOR.
 *
 * XOR (exclusive or) outputs 1 when exactly one input is 1. A network
 * without a hidden layer cannot learn it, so it is the classic first test.
 */
#include "gameai/nn.h"
#include "test.h"

int main(void)
{
    static const float inputs[4][2] = { {0, 0}, {0, 1}, {1, 0}, {1, 1} };
    static const float targets[4][1] = { {0}, {1}, {1}, {0} };
    const int sizes[3] = { 2, 4, 1 };

    gai_rng rng;
    gai_rng_seed(&rng, 1u);
    gai_nn nn;
    CHECK(gai_nn_init(&nn, sizes, 3, &rng) == 0);
    CHECK(nn.param_count == 2 * 4 + 4 + 4 * 1 + 1);

    float first_error = 0.0f;
    float last_error = 0.0f;
    for (int epoch = 0; epoch < 5000; epoch++) {
        float error = 0.0f;
        for (int k = 0; k < 4; k++) {
            error += gai_nn_train(&nn, inputs[k], targets[k], 0.1f);
        }
        if (epoch == 0) {
            first_error = error;
        }
        last_error = error;
    }
    CHECK(last_error < first_error);
    CHECK(last_error < 0.01f);

    for (int k = 0; k < 4; k++) {
        const float *out = gai_nn_forward(&nn, inputs[k]);
        CHECK_NEAR(out[0], targets[k][0], 0.1);
    }

    /* Invalid shapes are rejected. */
    gai_nn bad;
    const int bad_sizes[1] = { 3 };
    CHECK(gai_nn_init(&bad, bad_sizes, 1, &rng) == -1);

    gai_nn_free(&nn);
    TEST_REPORT("nn");
}
```

One **epoch** is one pass over all four XOR examples. 5000 epochs at a learning rate of 0.1 bring the total squared error below 0.01.

## Step 4: Build and run

```bash
make test
```

Expected result:

```text
astar            17 checks, 0 failed
bt               17 checks, 0 failed
fsm              9 checks, 0 failed
nn               9 checks, 0 failed
rng              5 checks, 0 failed
steering         10 checks, 0 failed
utility          12 checks, 0 failed
vec2             12 checks, 0 failed
ALL TESTS PASSED
```

## Summary

The library has a working neural network written from zero. Backpropagation needs the right answer for every example, which games rarely have ("what is the correct paddle move right now?"). The next lesson trains networks without right answers, by evolution.
