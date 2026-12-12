#pragma once
#import <AVFAudio/AVFAudio.h>
#import <Foundation/Foundation.h>
#include <math.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

// A tuned steel tine with a short mallet transient and two beating partials.
// Recurrences keep the creation of a full keyboard inexpensive on launch.
static inline void NoelStrike(float *samples, int count, int rate,
                              double delay, int semitones, double velocity) {
    static const double partials[][3] = {
        // frequency ratio, gain, decay time in seconds
        {1.0000,.84,.229}, {1.0039,.16,.204}, {2.002,.245,.16},
        {2.754,.089,.052}, {4.087,.077,.046}, {5.393,.081,.026},
        {7.632,.048,.013}, {.5,.112,.14}
    };
    const int start = (int)(rate * delay + .5);
    const double hz = 587.329535835 * exp2(semitones / 12.0);
    for (unsigned j=0; j<sizeof(partials)/sizeof(partials[0]); ++j) {
        const double frequency = hz * partials[j][0];
        if (frequency >= .44 * rate) continue;
        const double phase = 2.0 * M_PI * frequency / rate;
        const double c = 2.0 * cos(phase);
        const double tail = partials[j][2];
        const double decay = exp(-1.0/(rate*tail));
        const double attack = exp(-1.0/(rate*.0027));
        double envelope = velocity*partials[j][1], hammer = 1.0;
        double y0 = -sin(phase), y1 = 0;
        const int end = MIN(count,start + (int)(tail*rate*7));
        for (int i=start; i<end; ++i) {
            const double y2 = c*y1-y0;
            samples[i] += (float)(y2*envelope*(1.0-hammer));
            y0=y1; y1=y2;
            hammer*=attack; envelope*=decay;
        }
    }
}

static AVAudioPlayer *NoelChime(int degree) {
    // D5 E5 F#5 G5 A5 B5 C#6 D6, then the gift flourish and victory cadence.
    static const int scale[8]={0,2,4,5,7,9,11,12};
    if (degree<0 || degree>9) return nil;
    enum { rate = 44100 };
    const int count = degree==9 ? rate*2 : degree==8 ? rate*3/2 : rate;
    float *samples = (float *)calloc((size_t)count,sizeof(float));
    if (!samples) return nil;
    if (degree<8) {
        NoelStrike(samples,count,rate,0,scale[degree],.45);
    } else if (degree==8) {
        const int chord[]={-5,0,4,7,12,16};
        for (int i=0;i<6;++i) NoelStrike(samples,count,rate,.076*i,chord[i],.244+.021*i);
    } else {
        // A7 resolving to an ascending D major chord.
        NoelStrike(samples,count,rate,0,-5,.25);
        NoelStrike(samples,count,rate,.016,4,.31);
        NoelStrike(samples,count,rate,.163,4,.32);
        NoelStrike(samples,count,rate,.315,7,.32);
        NoelStrike(samples,count,rate,.476,11,.28);
        NoelStrike(samples,count,rate,.667,-12,.208);
        NoelStrike(samples,count,rate,.686,4,.19);
        NoelStrike(samples,count,rate,.710,7,.154);
        NoelStrike(samples,count,rate,.739,12,.35);
        NoelStrike(samples,count,rate,.811,19,.166);
    }

    // PCM WAV in little-endian order on Apple platforms.
    const uint32_t payload = (uint32_t)count*2;
    const uint32_t header[11]={
        0x46464952u,36+payload,0x45564157u,0x20746d66u,16,
        0x00010001u,rate,rate*2,0x00100002u,0x61746164u,payload
    };
    NSMutableData *data=[NSMutableData dataWithLength:sizeof(header)+payload];
    if (!data) { free(samples); return nil; }
    memcpy(data.mutableBytes,header,sizeof(header));
    int16_t *pcm=(int16_t *)((uint8_t *)data.mutableBytes+sizeof(header));
    const int echo1=rate*63/1000,echo2=rate*107/1000;
    for (int i=0;i<count;++i) {
        float x=samples[i];
        if (i>=echo1) x+=samples[i-echo1]*.118f;
        if (i>=echo2) x+=samples[i-echo2]*.063f;
        float tail=MIN(1.f,(count-1-i)/(rate*.125f));
        tail=tail*tail*(3.f-2.f*tail);
        pcm[i]=(int16_t)lrintf(32767.f*tail*x/(1.f+.44f*fabsf(x)));
    }
    free(samples);
    return [[AVAudioPlayer alloc] initWithData:data error:nil];
}
