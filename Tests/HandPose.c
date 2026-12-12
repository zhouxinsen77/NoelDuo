// From NoelDuo: cc -std=c11 -O2 -ISources Tests/HandPose.c -lm -o /tmp/check-hands && /tmp/check-hands
#include <assert.h>
#include <stdio.h>
#include "HandPose.h"

typedef struct { float x,y; } XY;
typedef struct { float aspect,side,scale,angle,wristX,wristY; } View;

static NoelJoint point(View v,XY p) {
    float c=cosf(v.angle),s=sinf(v.angle);
    float x=v.scale*v.side*p.x,y=v.scale*p.y;
    return (NoelJoint){v.wristX+(c*x-s*y)/v.aspect,v.wristY+c*y+s*x,.91f};
}

static XY interpolate(XY p,XY q,float t) {
    return (XY){p.x+t*(q.x-p.x),p.y+t*(q.y-p.y)};
}

static NoelSkeleton pose(View view,float fan,int extended) {
    const XY bases[]={{-.39f,.89f},{-.12f,.99f},{.18f,.96f},{.43f,.81f}};
    const XY tips[]={{-.73f,1.82f},{-.11f,2.01f},{.42f,1.81f},{.94f,1.45f}};
    // All fingers held straight and close together. Merely detecting curled
    // fingers cannot distinguish this shape from a completely open palm.
    XY cluster={-.15f,1.60f};
    NoelSkeleton h={.wrist=point(view,(XY){0,0}),
                    .thumb=point(view,interpolate((XY){-.25f,1.53f},(XY){-1.09f,1.03f},fan))};
    for(int i=0;i<4;i++) {
        XY base=bases[i];
        XY tip=interpolate((XY){cluster.x+.055f*i,cluster.y-.02f*i},tips[i],fan);
        XY pip=interpolate(base,tip,.46f),dip=interpolate(base,tip,.76f);
        if(i>=extended) {
            pip=(XY){base.x,base.y+.13f};
            dip=(XY){base.x,.88f};
            tip=(XY){base.x*.83f,.69f};
        }
        h.finger[i]=(NoelFinger){point(view,base),point(view,pip),point(view,dip),point(view,tip)};
    }
    return h;
}

static void checkView(View v) {
    NoelSkeleton open=pose(v,1,4),pinch=pose(v,0,4),fist=pose(v,0,0),peace=pose(v,1,2);
    NoelPose full=measureHands(&open,1,v.aspect),closed=measureHands(&pinch,1,v.aspect);
    assert(full.count==1 && full.spread>.94f && !full.victory);
    assert(closed.count==1 && closed.spread<.04f && !closed.victory);
    assert(measureHands(&fist,1,v.aspect).spread==0);
    assert(measureHands(&peace,1,v.aspect).victory);
    float last=0;
    for(int i=0;i<=20;i++) {
        NoelSkeleton h=pose(v,i*.05f,4);
        NoelPose p=measureHands(&h,1,v.aspect);
        assert(p.count==1 && !p.victory && p.spread>=last-.002f && p.spread<=1);
        if(i==11)assert(p.spread>.21f && p.spread<.83f);
        last=p.spread;
    }
    // All fingertip visibility subsets, with distal joints still available.
    for(int mask=0;mask<32;mask++) {
        NoelSkeleton a=open,b=pinch;
        for(int i=0;i<4;i++)if(mask&(1<<i))
            a.finger[i].tip.confidence=b.finger[i].tip.confidence=0;
        if(mask&16)a.thumb.confidence=b.thumb.confidence=0;
        assert(measureHands(&a,1,v.aspect).spread>.86f);
        assert(measureHands(&b,1,v.aspect).spread<.13f);
    }
    for(int i=0;i<4;i++)fist.finger[i].tip.confidence=.05f;
    assert(measureHands(&fist,1,v.aspect).spread<.05f);
    peace.finger[3].tip.confidence=peace.finger[3].dip.confidence=0;
    assert(!measureHands(&peace,1,v.aspect).victory);
    peace=pose(v,1,2);
    peace.finger[1].tip=peace.finger[0].tip;
    assert(!measureHands(&peace,1,v.aspect).victory);
    open.wrist.confidence=.01f;
    assert(measureHands(&open,1,v.aspect).count==0);
}

int main(void) {
    int views=0;
    for(int i=0;i<3;i++) for(int j=-2;j<=2;j++)if(j)
    for(int k=0;k<4;k++)for(int m=0;m<3;m++) {
        View v={(float[]){.75f,1,1.778f}[i],j*.5f,.053f+.038f*m,k*1.23f,.5f,.5f};
        checkView(v);views++;
    }
    View v={.75f,1,.071f,0,.24f,.56f};
    NoelSkeleton two[2]={pose(v,1,4)};
    NoelPose one=measureHands(two,1,v.aspect);
    assert(fabsf(one.x-.76f)<.01f && fabsf(one.y-.403f)<.01f);
    float last=0;
    for(int i=0;i<=16;i++){
        v.wristX=.34f+i*.026f;v.side=-1;
        two[1]=pose(v,1,2);
        NoelPose p=measureHands(two,2,v.aspect);
        assert(p.count==2 && !p.victory && p.spread>=last);
        if(!i)assert(p.spread<.02f);
        if(i==16)assert(p.spread>.98f && fabsf(p.x-.5f)<.01f);
        last=p.spread;
    }
    NoelPose both=measureHands(two,2,v.aspect),none=measureHands(NULL,0,v.aspect);
    NoelPose victory=measureHands(two+1,1,v.aspect);
    NoelHandFilter filter={0};
    assert(!updateHands(&filter,victory,1.0));
    assert(updateHands(&filter,victory,1.1) && !filter.current.victory);
    assert(updateHands(&filter,victory,1.2) && filter.current.victory);
    for(int t=13;t<30;t++)assert(updateHands(&filter,victory,t*.1) && !filter.current.victory);
    assert(!updateHands(&filter,none,3.0));
    assert(updateHands(&filter,victory,3.1) && !filter.current.victory);
    assert(!updateHands(&filter,both,3.2) && filter.current.count==1);
    assert(updateHands(&filter,both,3.3) && filter.current.count==2);
    assert(!updateHands(&filter,one,3.4));
    assert(updateHands(&filter,one,3.5) && filter.current.count==1);
    one.x+=.006f;
    float before=filter.current.x;
    assert(updateHands(&filter,one,3.6) && filter.current.x==before);
    assert(!updateHands(&filter,none,3.71));
    assert(!updateHands(&filter,none,3.8));
    assert(updateHands(&filter,none,3.91) && filter.current.count==0 && filter.current.spread==.5f);
    assert(!updateHands(&filter,none,4.0));
    // Isolated positive frames and alternating estimates must not latch a hand.
    assert(!updateHands(&filter,one,5.1));
    assert(updateHands(&filter,one,5.2));
    assert(!updateHands(&filter,both,5.31));
    assert(!updateHands(&filter,none,5.42));
    assert(updateHands(&filter,both,5.53) && filter.current.count==0);
    printf("PASS %d views, five-tip aperture, tilt, scale, occlusion, fist, mirrored coordinates, "
           "two-hand separation, V onset, jitter and loss.\n",views);
}
