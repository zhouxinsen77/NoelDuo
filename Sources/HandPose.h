#pragma once
#include <math.h>
#include <stdbool.h>

// Vision coordinates are normalized and unmirrored, with y pointing up.
// Keeping geometry independent of Vision lets synthetic joints exercise the
// same code path as live hands, without a capture session.
typedef struct { float x,y,confidence; } NoelJoint;
typedef struct { NoelJoint base, pip, dip, tip; } NoelFinger;
typedef struct {
    NoelJoint wrist, thumb;
    NoelFinger finger[4];  // Index, middle, ring, little.
} NoelSkeleton;
typedef struct {
    int count;
    float spread,x,y;
    bool victory;
} NoelPose;
typedef struct {
    NoelPose pose;
    float size;
} NoelPalm;

static inline float handRamp(float lo,float hi,float n) {
    float u=fminf(1,fmaxf(0,(n-lo)/(hi-lo)));
    return u*u*(3-2*u);
}
static inline bool handValid(NoelJoint p) {
    return p.confidence>=.23f && p.x>=0 && p.x<=1 && p.y>=0 && p.y<=1;
}
static inline float handDistance(NoelJoint a,NoelJoint b,float aspect) {
    return hypotf((a.x-b.x)*aspect,a.y-b.y);
}

static inline NoelPalm measurePalm(const NoelSkeleton *s,float aspect) {
    NoelPalm result={0};
    if(!handValid(s->wrist)) return result;
    int bases=0;
    float length=0;
    NoelJoint center={0};
    for(int i=0;i<4;i++) {
        NoelJoint b=s->finger[i].base;
        if(!handValid(b)) continue;
        bases++;
        center.x+=b.x; center.y+=b.y;
        length+=handDistance(s->wrist,b,aspect);
    }
    if(bases<2) return result;
    center.x/=bases; center.y/=bases;
    length/=bases;
    float width=length*.86f;
    if(handValid(s->finger[0].base) && handValid(s->finger[3].base))
        width=handDistance(s->finger[0].base,s->finger[3].base,aspect);
    // Blend the two palm axes. This compensates for a tilted palm without
    // dividing by a vanishing knuckle span when seen edge-on.
    float palm=fmaxf(length,width*.91f);
    if(palm<.033f*fminf(1,aspect) || palm>.62f*fmaxf(1,aspect))return result;
    float lateral=fminf(1.10f*palm,fmaxf(.53f*palm,width/.86f));
    float reach[4]={0}, extension=0;
    bool reliable[4]={false};
    NoelJoint tips[5]={s->thumb};
    int fingers=0;
    for(int i=0;i<4;i++){
        NoelFinger f=s->finger[i];
        tips[i+1]=f.tip;
        // Folded and bunched fingers often hide the distal joint or tip.
        // Use the closest visible joint and its own expected reach.
        bool tip=handValid(f.tip),dip=handValid(f.dip);
        NoelJoint end=tip?f.tip:(dip?f.dip:f.pip);
        if(!handValid(end))continue;
        float scale=handValid(f.base)? .72f*handDistance(f.base,s->wrist,aspect)+.28f*palm:palm;
        float d=handDistance(s->wrist,end,aspect)/scale;
        float full=(i==3?.83f:1.f);
        reach[i]=handRamp(tip?1.12f:1.08f,1+full*(tip?.67f:dip?.49f:.30f),d);
        reliable[i]=tip||dip;
        extension+=reach[i]; fingers++;
    }
    if(fingers<2)return result;
    extension/=fingers;

    // If three or more fingertips disappear together, reconstruct the ends
    // only for aperture estimation, following the last visible phalanx.
    // Never use an inferred tip as evidence of a V sign.
    int visible=0;
    for(int i=0;i<5;i++)visible+=handValid(tips[i]);
    if(visible<3)for(int i=0;i<4;i++) {
        NoelFinger f=s->finger[i];
        if(handValid(f.tip) || !handValid(f.dip) || !handValid(f.pip))continue;
        tips[i+1]=(NoelJoint){f.dip.x+.68f*(f.dip.x-f.pip.x),
                              f.dip.y+.68f*(f.dip.y-f.pip.y),.24f};
    }

    // RMS radius of *all five* tips relative to the palm. The sum of the
    // squared pair distances equals n times the sum about the centroid.
    // Compare only visible pairs against the same subset of a fanned hand,
    // so an occluded thumb doesn't suddenly look like a closed hand.
    const NoelJoint fan[5]={{-1.04f,.96f,1},{-.71f,1.87f,1},{-.12f,2.04f,1},
                            {.42f,1.86f,1},{.93f,1.43f,1}};
    float radius2=0,open2=0;
    int pairs=0;
    for(int i=0;i<5;i++) if(handValid(tips[i]))
        for(int j=0;j<i;j++) if(handValid(tips[j])){
            float d=handDistance(tips[i],tips[j],aspect);
            float ref=hypotf((fan[i].x-fan[j].x)*lateral,(fan[i].y-fan[j].y)*palm);
            radius2+=d*d; open2+=ref*ref; pairs++;
        }
    float spread=extension;
    if(pairs>=3) {
        float aperture=sqrtf(radius2/open2);
        spread=fminf(extension,handRamp(.23f,.93f,aperture));
    } else if(pairs==1 && radius2<.04f*palm*palm) {
        // Two nearly coincident tips, with the remaining tips hidden.
        spread=0;
    }
    // Require two divergent, extended fingers and positive evidence that
    // the other two are folded. Missing fingers alone are never a V.
    bool victory=false;
    if(reach[0]>.82f && reach[1]>.82f && reach[2]<.26f && reach[3]<.26f &&
       reliable[2] && reliable[3] && tips[1].confidence>.43f && tips[2].confidence>.43f &&
       handValid(tips[1]) && handValid(tips[2]) &&
       handValid(s->finger[0].base) && handValid(s->finger[1].base)) {
        NoelJoint a=s->finger[0].base,b=s->finger[1].base;
        float divergence=handDistance(tips[1],tips[2],aspect);
        float direction=(tips[1].x-tips[2].x)*(a.x-b.x)*aspect*aspect+
                        (tips[1].y-tips[2].y)*(a.y-b.y);
        victory=direction>0 && divergence>fmaxf(.46f*lateral,1.48f*handDistance(a,b,aspect));
    }
    float x=1-(.42f*s->wrist.x+.58f*center.x);
    float y=1-(.42f*s->wrist.y+.58f*center.y);
    result.pose=(NoelPose){1,spread,x,y,victory};
    result.size=palm;
    return result;
}

static inline NoelPose measureHands(const NoelSkeleton *hands,int count,float aspect) {
    NoelPalm palms[2];
    int n=0;
    for(int i=0;i<count && n<2;i++){
        NoelPalm p=measurePalm(hands+i,aspect);
        if(p.pose.count)palms[n++]=p;
    }
    if(!n)return (NoelPose){0,.5f,.5f,.5f,false};
    NoelPose a=palms[0].pose;
    if(n==1)return a;
    NoelPose b=palms[1].pose;
    float size=.5f*(palms[0].size+palms[1].size);
    float d=hypotf((a.x-b.x)*aspect,a.y-b.y);
    if(d<.48f*size)return a; // Duplicate observation of one hand.
    float shortSide=fminf(1,aspect);
    float unit=fminf(.17f*shortSide,fmaxf(.083f*shortSide,size));
    return (NoelPose){2,handRamp(1.28f*unit,4.8f*unit,d),.5f*(a.x+b.x),.5f*(a.y+b.y),false};
}

typedef struct {
    NoelPose current;
    int pending, repeats, votes, releases;
    bool latched;
    double seen, sampled;
} NoelHandFilter;

static inline float handSmooth(float previous,float next,float dt) {
    float gap=fabsf(previous-next);
    if(gap<.012f)return next==0 || next==1?next:previous;
    return previous+(next-previous)*(1-expf(-dt*(7+fminf(12,30*gap))));
}

// Returns true only when a new callback should be emitted. Victory is an
// onset event, rather than a repeated action while a pose is being held.
static inline bool updateHands(NoelHandFilter *f,NoelPose raw,double now) {
    double interval=now-f->sampled;
    f->sampled=now;
    if(interval>.33)f->repeats=f->votes=0;
    if(raw.count!=f->pending){ f->pending=raw.count; f->repeats=0; }
    if(f->repeats<2)f->repeats++;
    bool v=raw.count==1 && raw.victory;
    if(v) {
        f->releases=0;
        if(f->votes<3)f->votes++;
    } else {
        f->votes=0;
        if(f->releases<2)f->releases++;
        if(f->releases>=2)f->latched=false;
    }
    bool changing=f->current.count!=raw.count;
    if(!raw.count || (changing && f->repeats<2)) {
        if(!f->current.count || now-f->seen<.30)return false;
        *f=(NoelHandFilter){.current={0,.5f,.5f,.5f,false}};
        return true;
    }
    if(!changing) {
        float dt=fminf(.22f,(float)(now-f->seen));
        raw.x=handSmooth(f->current.x,raw.x,dt);
        raw.y=handSmooth(f->current.y,raw.y,dt);
        raw.spread=handSmooth(f->current.spread,raw.spread,dt);
    }
    raw.victory=v && f->votes>=3 && !f->latched;
    if(raw.victory)f->latched=true;
    f->seen=now;
    f->current=raw;
    return true;
}
