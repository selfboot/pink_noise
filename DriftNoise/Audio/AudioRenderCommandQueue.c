#include "AudioRenderCommandQueue.h"

#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>

#define DRIFT_AUDIO_MAILBOX_DIRTY 4U
#define DRIFT_AUDIO_MAILBOX_SLOT_MASK 3U

// One atomic snapshot: zero disables metering, the top two bits distinguish
// a fresh start from a published reading, and each band uses ten bits.
#define DRIFT_METER_START (1U << 31)
#define DRIFT_METER_READY (1U << 30)
#define DRIFT_METER_MASK 1023U

typedef struct {
    float bass, body;
    DriftAudioLevels power;
} DriftChannelMeter;

struct DriftAudioCommandQueue {
    _Atomic uint32_t publishedCommand;
    uint32_t commandWriteSlot;
    uint32_t commandReadSlot;
    DriftAudioRenderCommand commands[3];
    _Atomic uint32_t publishedRenderState;
    uint32_t renderStateWriteSlot;
    uint32_t renderStateReadSlot;
    DriftAudioRenderState renderStates[3];
    _Atomic uint64_t renderEpoch;
    _Atomic bool fadeInPending;
    _Atomic uint32_t visualization;
    DriftChannelMeter meters[2];
};

DriftAudioCommandQueue *DriftAudioCommandQueueCreate(void) {
    DriftAudioCommandQueue *queue = calloc(1, sizeof(DriftAudioCommandQueue));
    if (queue == NULL) { return NULL; }
    atomic_init(&queue->publishedCommand, 1U);
    queue->commandReadSlot = 2U;
    atomic_init(&queue->publishedRenderState, 1U);
    queue->renderStateReadSlot = 2U;
    atomic_init(&queue->renderEpoch, 0);
    atomic_init(&queue->fadeInPending, false);
    atomic_init(&queue->visualization, 0);
    return queue;
}

void DriftAudioCommandQueueDestroy(DriftAudioCommandQueue *queue) {
    free(queue);
}

DriftAudioRenderCommand DriftAudioRenderCommandMake(float masterGain) {
    DriftAudioRenderCommand command = {0};
    command.masterGain = masterGain;
    return command;
}

void DriftAudioRenderCommandSetLayer(
    DriftAudioRenderCommand *command,
    uint32_t index,
    uint64_t identity,
    int32_t sourceType,
    int32_t sourceValue,
    uintptr_t samplePointer,
    float gain,
    float tone,
    float warmth,
    float width
) {
    if (command == NULL || index >= DRIFT_AUDIO_MAX_LAYERS) { return; }
    DriftAudioLayerCommand layer = {
        .identity = identity,
        .sourceType = sourceType,
        .sourceValue = sourceValue,
        .samplePointer = samplePointer,
        .gain = gain,
        .tone = tone,
        .warmth = warmth,
        .width = width
    };
    command->layers[index] = layer;
    if (command->layerCount <= index) { command->layerCount = index + 1U; }
}

DriftAudioLayerCommand DriftAudioRenderCommandGetLayer(
    const DriftAudioRenderCommand *command,
    uint32_t index
) {
    if (command == NULL || index >= command->layerCount || index >= DRIFT_AUDIO_MAX_LAYERS) {
        DriftAudioLayerCommand empty = {0};
        empty.sourceType = -1;
        return empty;
    }
    return command->layers[index];
}

bool DriftAudioCommandQueueEnqueue(
    DriftAudioCommandQueue *queue,
    const DriftAudioRenderCommand *command
) {
    if (queue == NULL || command == NULL) { return false; }
    DriftAudioCommandQueuePublish(queue, command);
    return true;
}

uint64_t DriftAudioCommandQueuePublish(
    DriftAudioCommandQueue *queue,
    const DriftAudioRenderCommand *command
) {
    if (queue == NULL || command == NULL) { return 0; }
    uint32_t slot = queue->commandWriteSlot;
    queue->commands[slot] = *command;
    uint32_t previous = atomic_exchange_explicit(
        &queue->publishedCommand,
        slot | DRIFT_AUDIO_MAILBOX_DIRTY,
        memory_order_acq_rel
    );
    queue->commandWriteSlot = previous & DRIFT_AUDIO_MAILBOX_SLOT_MASK;
    return (previous & DRIFT_AUDIO_MAILBOX_DIRTY) != 0
        ? queue->commands[queue->commandWriteSlot].generation : 0;
}

bool DriftAudioCommandQueueDequeue(
    DriftAudioCommandQueue *queue,
    DriftAudioRenderCommand *command
) {
    if (queue == NULL || command == NULL) { return false; }
    uint32_t published = atomic_load_explicit(&queue->publishedCommand, memory_order_acquire);
    if ((published & DRIFT_AUDIO_MAILBOX_DIRTY) == 0) { return false; }
    uint32_t previous = atomic_exchange_explicit(
        &queue->publishedCommand,
        queue->commandReadSlot,
        memory_order_acq_rel
    );
    queue->commandReadSlot = previous & DRIFT_AUDIO_MAILBOX_SLOT_MASK;
    *command = queue->commands[queue->commandReadSlot];
    return true;
}

DriftAudioRenderState DriftAudioRenderStateMake(uint64_t generation) {
    DriftAudioRenderState state = {0};
    state.generation = generation;
    return state;
}

void DriftAudioRenderStateAddSample(DriftAudioRenderState *state, uintptr_t pointer) {
    if (state == NULL || pointer == 0 || state->sampleCount >= DRIFT_AUDIO_MAX_RUNTIMES) { return; }
    state->samplePointers[state->sampleCount++] = pointer;
}

uintptr_t DriftAudioRenderStateGetSample(const DriftAudioRenderState *state, uint32_t index) {
    if (state == NULL || index >= state->sampleCount || index >= DRIFT_AUDIO_MAX_RUNTIMES) { return 0; }
    return state->samplePointers[index];
}

void DriftAudioCommandQueuePublishRenderState(
    DriftAudioCommandQueue *queue,
    const DriftAudioRenderState *state
) {
    if (queue == NULL || state == NULL) { return; }
    uint32_t slot = queue->renderStateWriteSlot;
    queue->renderStates[slot] = *state;
    uint32_t previous = atomic_exchange_explicit(
        &queue->publishedRenderState,
        slot | DRIFT_AUDIO_MAILBOX_DIRTY,
        memory_order_acq_rel
    );
    queue->renderStateWriteSlot = previous & DRIFT_AUDIO_MAILBOX_SLOT_MASK;
}

bool DriftAudioCommandQueueReadRenderState(
    DriftAudioCommandQueue *queue,
    DriftAudioRenderState *state
) {
    if (queue == NULL || state == NULL) { return false; }
    uint32_t published = atomic_load_explicit(&queue->publishedRenderState, memory_order_acquire);
    if ((published & DRIFT_AUDIO_MAILBOX_DIRTY) == 0) { return false; }
    uint32_t previous = atomic_exchange_explicit(
        &queue->publishedRenderState,
        queue->renderStateReadSlot,
        memory_order_acq_rel
    );
    queue->renderStateReadSlot = previous & DRIFT_AUDIO_MAILBOX_SLOT_MASK;
    *state = queue->renderStates[queue->renderStateReadSlot];
    return true;
}

void DriftAudioCommandQueueRequestFadeIn(DriftAudioCommandQueue *queue) {
    if (queue == NULL) { return; }
    atomic_store_explicit(&queue->fadeInPending, true, memory_order_release);
}

bool DriftAudioCommandQueueTakeFadeIn(DriftAudioCommandQueue *queue) {
    if (queue == NULL || !atomic_load_explicit(&queue->fadeInPending, memory_order_acquire)) {
        return false;
    }
    return atomic_exchange_explicit(&queue->fadeInPending, false, memory_order_acq_rel);
}

void DriftAudioCommandQueueMarkRender(DriftAudioCommandQueue *queue) {
    if (queue == NULL) { return; }
    atomic_fetch_add_explicit(&queue->renderEpoch, 1, memory_order_relaxed);
}

uint64_t DriftAudioCommandQueueRenderEpoch(const DriftAudioCommandQueue *queue) {
    if (queue == NULL) { return 0; }
    return atomic_load_explicit(&queue->renderEpoch, memory_order_relaxed);
}

void DriftAudioCommandQueueSetVisualizationEnabled(DriftAudioCommandQueue *queue, bool enabled) {
    if (queue == NULL) { return; }
    bool active = atomic_load_explicit(&queue->visualization, memory_order_relaxed) != 0;
    if (enabled != active) {
        atomic_store_explicit(&queue->visualization, enabled ? DRIFT_METER_START : 0, memory_order_relaxed);
    }
}

DriftAudioLevels DriftAudioCommandQueueVisualizationLevels(const DriftAudioCommandQueue *queue) {
    if (queue == NULL) { return (DriftAudioLevels){0}; }
    uint32_t value = atomic_load_explicit(&queue->visualization, memory_order_relaxed);
    return (DriftAudioLevels){
        .low = (value & DRIFT_METER_MASK) / (float)DRIFT_METER_MASK,
        .mid = ((value >> 10) & DRIFT_METER_MASK) / (float)DRIFT_METER_MASK,
        .high = ((value >> 20) & DRIFT_METER_MASK) / (float)DRIFT_METER_MASK
    };
}

static uint32_t meterLevel(float power) {
    // Compress around -26 dBFS to retain movement on quieter mixes.
    if (!(power > 0) || !isfinite(power)) { return 0; }
    float rms = sqrtf(power);
    return (uint32_t)(DRIFT_METER_MASK * rms / (rms + 0.05f));
}

void DriftAudioCommandQueueMeasureOutput(
    DriftAudioCommandQueue *queue, const float *left, const float *right,
    uint32_t frames, uint32_t stride, float sampleRate
) {
    if (queue == NULL) { return; }
    uint32_t previous = atomic_load_explicit(&queue->visualization, memory_order_relaxed);
    if (!previous || !left || !frames || !stride || !(sampleRate > 0)) { return; }
    if (previous == DRIFT_METER_START) {
        queue->meters[0] = queue->meters[1] = (DriftChannelMeter){0};
    }

    // Two one-pole crossovers and a 10 ms energy envelope. Keep channel
    // powers separate so wide stereo recordings don't cancel in the meter.
    float bassStep = 1 - expf(-2 * (float)M_PI * 220 / sampleRate);
    float bodyStep = 1 - expf(-2 * (float)M_PI * 2400 / sampleRate);
    float envelope = 1 - expf(-100 / sampleRate);
    int channels = right ? 2 : 1;
    DriftAudioLevels power = {0};
    for (int channel = 0; channel < channels; ++channel) {
        const float *samples = channel == 0 ? left : right;
        DriftChannelMeter meter = queue->meters[channel];
        for (uint32_t i = 0; i < frames; ++i) {
            float sample = samples[i * stride];
            meter.bass += (sample - meter.bass) * bassStep;
            meter.body += (sample - meter.body) * bodyStep;
            float mid = meter.body - meter.bass;
            float high = sample - meter.body;
            meter.power.low += (meter.bass * meter.bass - meter.power.low) * envelope;
            meter.power.mid += (mid * mid - meter.power.mid) * envelope;
            meter.power.high += (high * high - meter.power.high) * envelope;
        }
        queue->meters[channel] = meter;
        power.low += meter.power.low;
        power.mid += meter.power.mid;
        power.high += meter.power.high;
    }
    uint32_t levels = DRIFT_METER_READY | meterLevel(power.low / channels)
        | (meterLevel(power.mid / channels) << 10) | (meterLevel(power.high / channels) << 20);
    // A visibility change during this callback wins. Never retry on the audio thread.
    atomic_compare_exchange_strong_explicit(
        &queue->visualization, &previous, levels, memory_order_relaxed, memory_order_relaxed
    );
}
