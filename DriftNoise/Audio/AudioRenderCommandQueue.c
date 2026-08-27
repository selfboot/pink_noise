#include "AudioRenderCommandQueue.h"

#include <stdatomic.h>
#include <stdlib.h>

#define DRIFT_AUDIO_COMMAND_CAPACITY 256

struct DriftAudioCommandQueue {
    _Atomic uint32_t readIndex;
    _Atomic uint32_t writeIndex;
    _Atomic uint64_t renderEpoch;
    DriftAudioRenderCommand commands[DRIFT_AUDIO_COMMAND_CAPACITY];
};

DriftAudioCommandQueue *DriftAudioCommandQueueCreate(void) {
    return calloc(1, sizeof(DriftAudioCommandQueue));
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
    uint32_t write = atomic_load_explicit(&queue->writeIndex, memory_order_relaxed);
    uint32_t next = (write + 1U) % DRIFT_AUDIO_COMMAND_CAPACITY;
    uint32_t read = atomic_load_explicit(&queue->readIndex, memory_order_acquire);
    if (next == read) { return false; }
    queue->commands[write] = *command;
    atomic_store_explicit(&queue->writeIndex, next, memory_order_release);
    return true;
}

bool DriftAudioCommandQueueDequeue(
    DriftAudioCommandQueue *queue,
    DriftAudioRenderCommand *command
) {
    if (queue == NULL || command == NULL) { return false; }
    uint32_t read = atomic_load_explicit(&queue->readIndex, memory_order_relaxed);
    uint32_t write = atomic_load_explicit(&queue->writeIndex, memory_order_acquire);
    if (read == write) { return false; }
    *command = queue->commands[read];
    atomic_store_explicit(
        &queue->readIndex,
        (read + 1U) % DRIFT_AUDIO_COMMAND_CAPACITY,
        memory_order_release
    );
    return true;
}

void DriftAudioCommandQueueMarkRender(DriftAudioCommandQueue *queue) {
    if (queue == NULL) { return; }
    atomic_fetch_add_explicit(&queue->renderEpoch, 1, memory_order_relaxed);
}

uint64_t DriftAudioCommandQueueRenderEpoch(const DriftAudioCommandQueue *queue) {
    if (queue == NULL) { return 0; }
    return atomic_load_explicit(&queue->renderEpoch, memory_order_relaxed);
}
