// The per-frame audio data handed to the OpenGL renderers (filled by AudioAnalyzer in Swift).
#pragma once
#include <stdint.h>

#define LD_AUDIO_TEXTURE_WIDTH 512

typedef struct {
    uint8_t spectrum[LD_AUDIO_TEXTURE_WIDTH];   // audio texture row 0
    uint8_t waveform[LD_AUDIO_TEXTURE_WIDTH];   // audio texture row 1
    float bass, mid, treble;                    // 0 to 1
    float levelLeft, levelRight;                // VU, 0.93 is about 0 dBFS
    float beat;                                 // 1 on a beat, decaying
    float sampleRate;
} LDAudioFrame;
