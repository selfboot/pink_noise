#ifndef AudioRenderCommandQueue_h
#define AudioRenderCommandQueue_h

#include <stdbool.h>
#include <stdint.h>

#define DRIFT_AUDIO_MAX_LAYERS 3
#define DRIFT_AUDIO_MAX_RUNTIMES 8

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
    uint64_t generation;
    uint32_t layerCount;
    float masterGain;
    DriftAudioLayerCommand layers[DRIFT_AUDIO_MAX_LAYERS];
} DriftAudioRenderCommand;

// Published by the render thread only after it has finished using a command.
// The control thread keeps samples alive until this acknowledgment no longer
// lists them and every command that could reference them has been consumed.
typedef struct {
    uint64_t generation;
    uint32_t sampleCount;
    uintptr_t samplePointers[DRIFT_AUDIO_MAX_RUNTIMES];
} DriftAudioRenderState;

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
// Returns the generation of a definitely unread command superseded by this
// publication, or zero. The producer can release that command's ownership now.
uint64_t DriftAudioCommandQueuePublish(
    DriftAudioCommandQueue *queue,
    const DriftAudioRenderCommand *command
);
// This is a latest-state SPSC mailbox, not a history queue. Publication always
// succeeds for valid arguments and supersedes an unread state. Calls on each
// side must be serialized; the two sides may run concurrently. Sample pointers
// are borrowed from the control thread's registry, never owned by the mailbox.
bool DriftAudioCommandQueueDequeue(
    DriftAudioCommandQueue *queue,
    DriftAudioRenderCommand *command
);
DriftAudioRenderState DriftAudioRenderStateMake(uint64_t generation);
void DriftAudioRenderStateAddSample(DriftAudioRenderState *state, uintptr_t pointer);
uintptr_t DriftAudioRenderStateGetSample(const DriftAudioRenderState *state, uint32_t index);
void DriftAudioCommandQueuePublishRenderState(
    DriftAudioCommandQueue *queue,
    const DriftAudioRenderState *state
);
bool DriftAudioCommandQueueReadRenderState(
    DriftAudioCommandQueue *queue,
    DriftAudioRenderState *state
);
// Independent of the latest-state mailbox so a scene edit cannot overwrite
// a pending fade-in between engine preparation and its first render.
void DriftAudioCommandQueueRequestFadeIn(DriftAudioCommandQueue *queue);
bool DriftAudioCommandQueueTakeFadeIn(DriftAudioCommandQueue *queue);
void DriftAudioCommandQueueMarkRender(DriftAudioCommandQueue *queue);
uint64_t DriftAudioCommandQueueRenderEpoch(const DriftAudioCommandQueue *queue);

// The control thread enables and reads the meter. Only the render thread
// touches its filter history, using the finished, gain-adjusted buffers.
typedef struct {
    float low, mid, high;
} DriftAudioLevels;

void DriftAudioCommandQueueSetVisualizationEnabled(DriftAudioCommandQueue *queue, bool enabled);
DriftAudioLevels DriftAudioCommandQueueVisualizationLevels(const DriftAudioCommandQueue *queue);
void DriftAudioCommandQueueMeasureOutput(
    DriftAudioCommandQueue *queue, const float *left, const float *right,
    uint32_t frames, uint32_t stride, float sampleRate
);

#endif
