// From NoelDuo: cc -std=c11 -O2 -ISources Tests/TouchShape.c -lm -o /tmp/check-touch
#include <assert.h>
#include <stdio.h>
#include "TouchShape.h"

static bool near(double a,double b) { return fabs(a-b)<1e-8; }

// Keep each finger's identity while moving, resizing and turning the hand.
// A regular polygon gives a known RMS radius for every contact count.
static void place(NoelTouchShape *s,unsigned n,double side,double x,double y,double r,double angle) {
    NoelTip tips[5];
    for(unsigned i=0;i<n;i++) {
        double a=angle+2*acos(-1.)*i/n;
        tips[i]=(NoelTip){x+r*cos(a),y+r*sin(a)};
    }
    measureNoelHand(s,tips,n,side);
    assert(s->contacts==n && s->peak>=n && s->peak<=5);
    assert(near(s->center.x,x) && near(s->center.y,y) && near(s->radius,r));
    assert(isfinite(s->turn) && isfinite(s->ratio) && s->ratio>=0);
    assert(s->amount>=-1 && s->amount<=1);
}

static void twist(unsigned n) {
    NoelTouchShape s={0};
    place(&s,n,400,180,270,88,3.05);
    // Cross the +/-pi boundary and accumulate more than a complete revolution.
    for(int i=1;i<=36;i++) {
        place(&s,n,400,180+i,270-i,88,3.05+i*.25);
        assert(near(s.turn,i*.25) && near(s.amount,0));
        assert(!noelSceneOnRelease(s,false));
    }
    place(&s,n,400,200,240,88,3.05+9-.41);
    assert(near(s.turn,9-.41));
}

static void pinch(void) {
    const struct { double ratio,turn; int scene; } cases[]={
        {.73,0,-1},{.75,0,0},{.98,0,0},{1.02,0,0},{1.27,0,0},{1.29,0,1},
        {.50,-.35,-1},{.50,-.37,0},{1.65,.35,1},{1.65,.37,0}
    };
    for(unsigned i=0;i<sizeof(cases)/sizeof(cases[0]);i++) {
        NoelTouchShape s={0};
        place(&s,2,400,190,220,80,0);
        place(&s,2,400,210,280,80*cases[i].ratio,cases[i].turn);
        assert(near(s.ratio,cases[i].ratio) && near(s.turn,cases[i].turn));
        if(fabs(s.ratio-1)<.03)assert(near(s.amount,0));
        assert(noelSceneOnRelease(s,false)==cases[i].scene);
        assert(!noelSceneOnRelease(s,true));
    }
    NoelTouchShape s={0};
    place(&s,2,400,200,250,80,0);
    for(int i=1;i<=10;i++) {
        double ratio=1+.11*i;
        place(&s,2,400,200,250,80/ratio,0);
        double gather=s.amount;
        place(&s,2,400,200,250,80*ratio,0);
        assert(gather<0 && near(-gather,s.amount));
    }
    assert(near(s.amount,1));
    place(&s,2,400,200,250,80,0);
    assert(!noelSceneOnRelease(s,false)); // Released after returning to neutral.
}

static void spread(unsigned n,double side,double closed,double open) {
    NoelTouchShape s={0};
    for(int i=0;i<=20;i++) {
        double previous=s.amount;
        place(&s,n,side,side*.5,side*.5,closed+(open-closed)*i/20.,.03*i);
        if(i==0)assert(near(s.amount,-1)); // All fingers landed together.
        else assert(s.amount>previous);
        if(i==10)assert(near(s.amount,0));
        if(i==20)assert(near(s.amount,1));
        assert(!noelSceneOnRelease(s,false));
    }
    place(&s,n,side,side*.5,side*.5,20,.6);
    assert(near(s.amount,-1) && !noelSceneOnRelease(s,false));
}

static void staggered(void) {
    NoelTouchShape s={0};
    place(&s,2,400,190,235,60,0);
    place(&s,2,400,200,240,105,.24);
    assert(s.ratio>1.28 && near(s.turn,.24));
    // A late third contact cancels the tentative two-finger twist.
    for(unsigned n=3;n<=5;n++) {
        place(&s,n,400,205,240,30,n*.9);
        assert(s.peak==n && near(s.ratio,1) && near(s.turn,0));
        assert(near(s.amount,-1) && !noelSceneOnRelease(s,false));
    }
    place(&s,5,400,200,240,140,4.8);
    assert(near(s.turn,.30) && near(s.amount,1));
    for(unsigned n=4;n>=2;n--) {
        place(&s,n,400,205,260,88,-.1*n);
        assert(s.peak==5 && near(s.ratio,1) && near(s.turn,.30));
    }
    // The last two contacts can still move substantially as the hand lifts.
    place(&s,2,400,205,260,35,-.2);
    assert(s.ratio<.74 && !noelSceneOnRelease(s,false));
    place(&s,2,400,205,260,145,-.2);
    assert(s.ratio>1.28 && !noelSceneOnRelease(s,false));
}

int main(void) {
    for(unsigned n=2;n<=5;n++)twist(n);
    for(unsigned n=3;n<=5;n++) {
        spread(n,320,34,120);
        spread(n,400,38,138);
        spread(n,670,52,158);
    }
    pinch();
    staggered();
    NoelTouchShape s={0};
    NoelTip tips[6]={{0}};
    measureNoelHand(&s,tips,1,400);
    measureNoelHand(&s,tips,6,400);
    measureNoelHand(&s,tips,2,0);
    assert(!s.contacts && !noelSceneOnRelease(s,false));
    place(&s,2,400,200,220,0,0);
    place(&s,2,400,200,220,5,2.4);
    assert(!s.turn && s.initial>0);
    puts("PASS 2-5 finger rotation, spread, pinch, staggered contacts, scene release and cancellation.");
    return 0;
}
