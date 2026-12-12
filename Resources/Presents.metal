
// Layered silk, foil, enamel and ice. Work in pixels divided by the ornament
// radius. Accumulate premultiplied colors here, return straight alpha to Metal.
struct Present {
    float2 center;
    float radius, kind;
    float age, seed, lit, opacity;
};
struct PresentRaster {
    float4 clip [[position]];
    float2 pos;
    float4 style;
    float4 clock;
};
vertex PresentRaster presentVertex(uint vid [[vertex_id]], uint instance [[instance_id]],
                                   constant Frame &f [[buffer(1)]],
                                   constant Present *items [[buffer(2)]]) {
    const float2 corners[6]={{-1,-1},{-1,1},{1,-1},{1,-1},{-1,1},{1,1}};
    Present p=items[instance];
    bool ice=p.kind>2.5f;
    bool burst=p.age>=0.f && p.age<1.45f && f.motion>.5f;
    float width=ice?1.82f:(burst?2.85f:(p.lit>.5f?2.f:1.49f));
    float up=ice?1.82f:(burst?4.22f:(p.lit>.5f?3.52f:1.65f));
    float2 q=corners[vid];
    q.x*=width;
    q.y*=q.y<0.f?up:(ice?1.82f:1.47f);
    float2 xy=p.center+q*p.radius;
    PresentRaster out;
    out.clip=float4((xy/f.viewport-.5f)*float2(2,-2),.02f,1.f);
    out.pos=q;
    out.style=float4(p.kind,p.seed,p.lit,p.opacity);
    out.clock=float4(f.seconds*f.motion,p.age,1.f/max(p.radius,1.f),f.motion);
    return out;
}

float prEdge(float d,float aa) {return 1.f-smoothstep(-aa*.67f,aa*.67f,d);}
void prLayer(thread float4 &c,float3 rgb,float a) {
    a=saturate(a);
    c=c*(1.f-a)+float4(rgb,1.f)*a;
}
float prLine(float2 p,float2 a,float2 b) {
    float2 v=b-a;
    return length(p-a-v*saturate(dot(v,p-a)/dot(v,v)));
}
float prStar(float2 v,float width) {
    float2 d=abs(v)/width;
    return max(0.f,1.f-length(d)*.88f-6.f*min(d.x,d.y));
}

// The full crystal is constructed from a single 30 degree half-branch.
float4 prIce(float2 q,float time,float age,float seed,float lit,float aa,float motion) {
    float4 c=float4(0);
    float flash=age<0.f?0.f:motion*max(0.f,1.f-age*1.28f);
    float r=length(q);
    float a=atan2(q.x,q.y)+time*(.075f+.078f*seed)+seed*2.f+.63f*flash;
    float wedge=abs(fract(a*(3.f/M_PI_F)+.5f)-.5f)*M_PI_F/3.f;
    float2 p=float2(sin(wedge),cos(wedge))*(r/(1.f+flash*.22f));
    float shine=.65f+.35f*sin(2.6f*time+seed*19.f);
    float3 mist=mix(float3(.10f,.41f,1.f),float3(1.f,.44f,.08f),lit);
    float3 edge=mix(float3(.39f,.88f,1.f),float3(1.f,.78f,.24f),lit);
    float3 crystal=mix(float3(.98f,1.f,1.f),float3(1.f,.983f,.72f),lit);
    float shaft=prLine(p,float2(.0f,.1f),float2(.0f,.965f))-.036f;
    float forks=min(prLine(p,float2(.0f,.51f),float2(.255f,.735f))-.029f,
                    prLine(p,float2(.0f,.71f),float2(.151f,.857f))-.027f);
    float inside=abs(p.x*.50f+p.y*.866f-.31f)-.019f;
    float spokes=min(shaft,min(forks,inside));
    float crown=abs(p.x-.14f)+.71f*abs(p.y-.45f)-.062f;
    float drop=abs(p.x)+.51f*abs(p.y-.924f)-.077f;
    float core=abs(p.x)+.51f*abs(p.y)-.199f;
    float ice=min(spokes,min(min(crown,drop),core));
    float halo=exp(-3.35f*r*r)*(.64f+.33f*lit)+.26f*exp(-15.f*max(ice,.0f));
    prLayer(c,mist,halo);
    float detail=sin(p.y*36.f+time*3.1f+seed*31.f);
    float facet=step(.51f*p.y,p.x)+.55f*step(.94f,p.y);
    float3 body=mix(edge,crystal,.33f+.22f*detail+.38f*facet);
    if(core<0.f) body=mix(edge,crystal,.22f+.75f*step(p.y*.24f,p.x));
    prLayer(c,body,prEdge(ice,aa));
    prLayer(c,float3(1),prEdge(spokes+.022f,aa)*.95f);
    float beads=length(p-float2(.289f,.785f));
    prLayer(c,crystal,prEdge(beads-.039f,aa));
    float rays=prStar(q,.39f+.21f*lit+.12f*shine);
    prLayer(c,crystal,exp(-38.f*r*r)+rays*1.53f);
    if(lit>.5f) {
        float rr=1.21f+.036f*shine;
        float orbit=abs(r-rr)-.009f;
        float t=powr(.5f+.5f*cos(6.f*a),2.f);
        prLayer(c,edge,prEdge(orbit,aa)*(.31f+.52f*t));
        prLayer(c,crystal,prStar(p-float2(0,rr),.19f)*1.85f);
    }
    if(flash>.001f) prLayer(c,crystal,flash*prEdge(abs(r-(1.68f-1.48f*flash))-.019f,aa)*.86f);
    return c;
}

float3 prSatin(float x,float y,float time,float pink) {
    float s=.54f+.28f*cos(5.f*x+1.3f*y)+.21f*sin(9.f*x-.7f*y);
    float spec=powr(.5f+.5f*sin(6.f*x+y*3.7f+sin(time)),7.f);
    float3 shadow=mix(float3(.56f,.24f,.025f),float3(.45f,.015f,.08f),pink);
    float3 light=mix(float3(1.f,.855f,.32f),float3(1.f,.33f,.52f),pink);
    return mix(mix(shadow,light,saturate(s)),float3(1,.978f,.80f),spec*.86f);
}

// Orthographic box, dimensions u and v in [0,1]. The two surfaces meet
// exactly at the nearest vertical edge. Reuse the same axes for the lid.
void prParcel(thread float4 &c,float2 p,float k,float h,float3 paper,float pink,
              float t,float aa,bool lid,float open) {
    if(abs(p.x)>1.04f+aa || p.y>h+.35f+aa || p.y<-.34f-aa) return;
    float slope=.305f;
    float a=1.f+k,b=1.f-k;
    float2 uv=.5f+float2(a*p.x+b*p.y/slope,-b*p.x+a*p.y/slope)/(a*a+b*b);
    float u=min(1.f,(p.x+1.f)/a),v=min(1.f,(1.f-p.x)/b);
    float y=p.y-slope*(b*(u-.5f)+a*(v-.5f));
    float edge=max(max(abs(p.x)-1.f,y-h),max(-uv.x,-uv.y)*.61f);
    float cover=prEdge(edge,aa);
    if(cover<=0.f) return;
    bool left=p.x<k,top=y<0.f;
    float2 fabric=top?uv:float2(u,v);
    float seam=abs(p.x-k);
    float shade=left?1.f:.68f;
    float light=.85f+.15f*cos(p.x*3.f+y*.8f)+.13f*exp(-abs(p.x+.78f)*8.f);
    float3 printed=paper*light*shade;
    printed+=float3(.12f,.081f,.050f)*powr(.5f+.5f*cos(p.x*4.72f-y),5.f);
    if(!lid) {
        float2 tile=fract(float2((left?u:v)*6.f,y*4.2f)+float2(.0f,.5f))-.5f;
        float diamond=abs(tile.x)+abs(tile.y);
        float pattern=prEdge(diamond-.17f,aa*4.f);
        printed+=float3(.20f,.162f,.094f)*pattern*shade;
    }
    float3 goldEdge=mix(float3(1.f,.811f,.377f),float3(1.f,.92f,.78f),pink);
    float3 color=printed;
    if(top) {
        color=paper*1.07f+float3(.22f,.155f,.12f);
        color*=1.f-.17f*uv.x;
        if(!lid) {
            float distance=min(min(uv.x,1.f-uv.x),min(uv.y,1.f-uv.y));
            color=mix(goldEdge,mix(float3(1.f,.98f,.57f),float3(.77f,.131f,.016f),
                    saturate(length(uv-.5f)*1.75f)),smoothstep(.012f,.056f,distance));
        }
    }
    if(!top || lid) {
        float band=abs(fabric.x-.5f)<abs(fabric.y-.5f)?fabric.x-.5f:fabric.y-.5f;
        float ribbon=prEdge(abs(band)-.098f,top?aa*.97f:aa*.77f);
        float3 silk=prSatin(band*10.2f,y,t,pink)*mix(.96f,1.08f,float(top));
        if(!top && !left) silk*=.82f;
        silk=mix(silk,goldEdge,.80f*prEdge(abs(abs(band)-.087f)-.007f,aa*.44f));
        color=mix(color,silk,ribbon);
        color+=float3(.24f,.21f,.16f)*exp(-seam*30.f)*float(!top);
    }
    float distLip=abs(y-(lid?h-.04f:h-.063f))-.012f;
    color=mix(color,goldEdge,prEdge(distLip,aa)*.91f);
    color=mix(color,goldEdge,prEdge(abs(y)-.010f,aa)*.62f);
    if(!lid && !top) color*=1.f-.48f*(1.f-open)*exp(-max(0.f,y-.121f)*11.f);
    float highlight=exp(-abs(edge)*46.f);
    color=mix(color,goldEdge,.43f*highlight);
    prLayer(c,color,cover);
}

void prBow(thread float4 &c,float2 q,float t,float pink,float aa) {
    if (abs(q.x)>.89f || abs(q.y)>.7f) return;
    float signX=q.x<0? -1.f:1.f;
    float2 p=float2(abs(q.x),q.y);
    float2 uv=turn(p-float2(.322f,-.18f),.51f+signX*.059f);
    float2 outer=uv/float2(.367f,.177f);
    float2 inner=(uv-float2(-.034f,.035f))/float2(.282f,.091f);
    float outD=(length(outer)-1.f)*.19f;
    float inD=(length(inner)-1.f)*.113f;
    float3 silk=prSatin(outer.x+signX*.16f,outer.y,t,pink);
    float3 line=mix(float3(1.f,.889f,.49f),float3(1.f,.673f,.704f),pink);
    prLayer(c,float3(.115f,.038f,.025f),prEdge(outD-.015f,aa)*.43f);
    prLayer(c,silk*.48f,prEdge(outD,aa));
    prLayer(c,silk,prEdge(max(outD,-inD),aa));
    prLayer(c,line,.92f*prEdge(min(abs(outD),abs(inD))-.012f,aa));
    float2 tail=turn(p,-.38f);
    float w=.046f+.145f*tail.x;
    float curve=tail.y+.036f*sin(tail.x*8.2f);
    float d=max(abs(curve)-w,max(-tail.x,tail.x-.46f-abs(curve)*.77f));
    prLayer(c,prSatin(curve*7.8f,tail.x*2.f,t,pink),prEdge(d,aa));
    float knot=(length(q/float2(.136f,.112f))-1.f)*.125f;
    prLayer(c,prSatin(q.x*7.4f,q.y*5.f,t,pink),prEdge(knot,aa));
    prLayer(c,line,prEdge(abs(knot)-.012f,aa));
}

fragment half4 presentFragment(PresentRaster v [[stage_in]]) {
    float kind=v.style.x, seed=v.style.y, lit=step(.5f,v.style.z), opacity=v.style.w;
    float time=v.clock.x, age=v.clock.y, aa=v.clock.z, motion=v.clock.w;
    if (opacity<.002f) discard_fragment();
    float2 q=v.pos;
    float4 c=float4(0);
    if(kind>2.5f) {
        c=prIce(q,time,age,seed,lit,aa,motion);
    } else {
        float t=time+seed*5.f;
        float open=lit;
        float arc=0, hop=0;
        if(age>=0.f && age<1.45f && motion>.5f) {
            open=smoothstep(.055f,.53f,age);
            arc=sin(M_PI_F*min(1.f,max(0.f,age-.055f)/.59f));
            hop=sin(M_PI_F*saturate(age/.275f));
        }
        float body=kind<.5f?1.05f:(kind<1.5f?1.245f:.91f);
        float pink=step(1.5f,kind);
        float facing=kind>.5f && kind<1.5f?-1.f:1.f;
        float k=.341f*facing+.03f*sin(.98f*t);
        float3 paper=kind<.5f?float3(.91f,.069f,.142f):
                     kind<1.5f?float3(.014f,.68f,.518f):float3(.984f,.867f,.646f);
        float3 sun=float3(1.f,.687f,.202f);
        float2 sh=(q-float2(0,body*.5f+.31f))*float2(.95f,4.9f);
        prLayer(c,float3(.003f,.009f,.023f),.77f*exp(-dot(sh,sh)*1.9f));
        float2 p=turn(q+float2(0,.12f*hop+.027f*sin(t*1.9f)*motion),.041f*motion*sin(2.02f*t)+.077f*facing*hop);
        float2 lidPos=float2(facing*(.47f*open+.16f*arc),-body*.5f-.176f-1.36f*open-.61f*arc+open*.06f*sin(t*1.98f)*motion);
        float2 lid=turn(p-lidPos,facing*(.52f*open+.49f*arc));
        float2 star=p+float2(.0f,.5f*body+.395f+.092f*motion*sin(2.24f*t));
        float aura=exp(-2.16f*dot(star,star));
        prLayer(c,sun,(.66f*lit+.28f*arc)*aura);
        prParcel(c,(p+float2(0,body*.5f))/.928f,k,body/.928f,paper,pink,t,aa,false,open);
        if(open>0.f) {
            float r=length(star);
            float a=atan2(star.x,-star.y)+.18f*sin(t*1.23f);
            float angle=abs(fract(a*(2.5f/M_PI_F)+.5f)-.5f)*(M_PI_F*.4f);
            float2 s=r*float2(cos(angle),sin(angle));
            float d=s.x+.145f/.092f*s.y-.313f;
            float3 face=mix(sun,float3(1.f,.98f,.79f),step(.5f,fract(a*2.5f/M_PI_F)));
            prLayer(c,sun,open*.65f*exp(-7.f*r*r));
            prLayer(c,face,open*prEdge(d,aa));
            prLayer(c,float3(1.f,.978f,.83f),prStar(star,.24f)*open);
        }
        prParcel(c,lid,k,.292f,paper*1.09f,pink,t,aa,true,open);
        prBow(c,lid,t,pink,aa);
        float2 gleam=lid-float2(-.476f,-.34f);
        prLayer(c,float3(1,.986f,.886f),prStar(gleam,.168f)*(.88f+.36f*sin(t*3.f)));
        if(age>=0.f && age<1.36f && motion>.5f) {
            for (int i=0;i<12;++i) {
                float b=fract(float(i)*.61803f+seed);
                float life=saturate((age-.05f-.23f*b)/(.84f+.24f*b));
                float speed=1.76f+1.38f*fract(b*5.82f);
                float rise=life*(2.f-life*1.22f)*speed;
                float2 pos=float2((b-.5f)*4.59f*life,-.38f-rise);
                float2 dv=q-pos;
                float pulse=sin(M_PI_F*life);
                float spark=prStar(turn(dv,b+.92f*life),.15f+.09f*b);
                float glow=exp(-54.f*dot(dv,dv));
                prLayer(c,mix(sun,float3(1),b),pulse*(glow*.41f+spark*1.28f));
            }
        }
    }
    if(c.a<.003f) discard_fragment();
    return half4(half3(c.rgb/max(.002f,c.a)),half(opacity*c.a));
}

