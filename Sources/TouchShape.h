#pragma once
#include <math.h>
#include <stdbool.h>

// Distances are in UIKit points. The first two contacts can arrive far earlier
// than the thumb and little finger, so only commit a scene change on release.
typedef struct { double x,y; } NoelTip;
typedef struct {
    unsigned contacts, peak;
    NoelTip tips[5], center;
    double initial, ratio, radius, turn, amount;
} NoelTouchShape;

static inline double touchLimit(double n, double lo, double hi) {
    return fmin(hi,fmax(lo,n));
}
static inline void measureNoelHand(NoelTouchShape *state, const NoelTip *points,
                                   unsigned count, double shortSide) {
    if (count < 2 || count > 5 || shortSide < 1) return;
    NoelTip center={0};
    for (unsigned i=0;i<count;i++) {
        center.x+=points[i].x/count;
        center.y+=points[i].y/count;
    }
    double moment=0, dot=0, cross=0;
    for (unsigned i=0;i<count;i++) {
        double x=points[i].x-center.x, y=points[i].y-center.y;
        moment+=x*x+y*y;
        if (count==state->contacts) {
            double px=state->tips[i].x-state->center.x, py=state->tips[i].y-state->center.y;
            dot+=x*px+y*py;
            cross+=y*px-x*py;
        }
        state->tips[i]=points[i];
    }
    double r=sqrt(moment/count);
    if (count!=state->contacts) {
        state->initial=fmax(8,r);
        state->ratio=1;
        if(count>=3 && state->peak<3) state->turn=0;
    } else {
        if(r>16 && state->radius>16 && fabs(cross)+fabs(dot)>1)
            state->turn+=atan2(cross,dot);
        state->ratio=r/state->initial;
    }
    state->center=center;
    state->radius=r;
    state->contacts=count;
    if(state->peak<count) state->peak=count;
    if(count==2) {
        // Symmetric zoom, unaffected by a pure twist or translation.
        double scale=log(fmax(.05,state->ratio));
        state->amount=copysign(touchLimit((fabs(scale)-.035)/.67,0,1),scale);
    } else {
        // The absolute spread works even when all fingertips land at once.
        double closed=touchLimit(.095*shortSide,34,52);
        double open=touchLimit(.345*shortSide,120,158);
        double level=(r-closed)/(open-closed);
        state->amount=touchLimit((2*level-1)*1.08,-1,1);
    }
}
static inline int noelSceneOnRelease(NoelTouchShape s, bool cancelled) {
    if (cancelled || s.peak!=2 || fabs(s.turn)>.36) return 0;
    return s.ratio>1.28?1:(s.ratio<.74?-1:0);
}
