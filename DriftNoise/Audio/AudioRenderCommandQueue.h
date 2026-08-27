#ifndef AudioRenderCommandQueue_h
#define AudioRenderCommandQueue_h

#include <stdbool.h>
#include <stdint.h>

#define DRIFT_AUDIO_MAX_LAYERS 3

typedef struct {
    uint64_t identity;
    int32_t sourceType;
    int32_t sourceValue;
    uintptr_t samplePointer;
    float gain;
    float tone;
    float warmth;
    float width;
} DriftAudioLayerCommand;

typedef struct {
    uint32_t layerCount;
    float masterGain;
    DriftAudioLayerCommand layers[DRIFT_AUDIO_MAX_LAYERS];
} DriftAudioRenderCommand;

typedef struct DriftAudioCommandQueue DriftAudioCommandQueue;

DriftAudioCommandQueue *DriftAudioCommandQueueCreate(void);
void DriftAudioCommandQueueDestroy(DriftAudioCommandQueue *queue);
DriftAudioRenderCommand DriftAudioRenderCommandMake(float masterGain);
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
);
DriftAudioLayerCommand DriftAudioRenderCommandGetLayer(
    const DriftAudioRenderCommand *command,
    uint32_t index
);
bool DriftAudioCommandQueueEnqueue(
    DriftAudioCommandQueue *queue,
    const DriftAudioRenderCommand *command
);
bool DriftAudioCommandQueueDequeue(
    DriftAudioCommandQueue *queue,
    DriftAudioRenderCommand *command
);
void DriftAudioCommandQueueMarkRender(DriftAudioCommandQueue *queue);
uint64_t DriftAudioCommandQueueRenderEpoch(const DriftAudioCommandQueue *queue);

#endif
