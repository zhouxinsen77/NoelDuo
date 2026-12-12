// Spark showers, interactive comet ink and a five-point Christmas constellation.
struct Ember { float2 origin; float born, kind; };
vertex Dot sparkVertex(uint i [[vertex_id]], uint slot [[instance_id]],
                        constant Frame &f [[buffer(1)]], constant Ember *bursts [[buffer(3)]]) {
    Ember b=bursts[slot];
    float age=f.seconds-b.born;
    uint k=i*31u+slot*911u;
    float a=random01(k+1u)*6.283185f, r=random01(k+2u), z=random01(k+3u);
    bool ink=b.kind==8.f, festival=b.kind>=10.f;
    float span=ink?.89f:festival?1.94f:1.28f;
    float life=age/(span*(.53f+.47f*z));
    Dot d;
    d.position=float4(3,3,0,1); d.size=1;d.color=half4(0);d.kind=0;d.light=1;
    if(age<0.f || life>=1.f || (ink && i>=13u) || (!festival&&!ink&&i>=82u))return d;
    float u=min(f.viewport.x,f.viewport.y);
    float2 v=float2(cos(a),sin(a));
    float2 p=b.origin*f.viewport;
    float radius=ink?.046f:festival?.188f:.112f;
    if(festival && (i%5u)<3u){
        
        float factor=fract(float(i)/137.f*9.f)*5.f;
        float a0=floor(factor)*1.256637f-1.570796f;
        v=mix(float2(cos(a0),sin(a0)),float2(cos(a0+2.513274f),sin(a0+2.513274f)),fract(factor));
        r=.99f;
    }
    if(ink)v=turn(v,life*1.6f);
    float travel=(1.f-exp(-age*(ink?4.3f:3.65f)))*(.2f+.8f*sqrt(r));
    p+=v*(radius*u*travel)*(.26f+.74f*f.motion);
    p.y+=u*(ink?-.055f*age:festival?.046f*age*age:.091f*age*age-.039f*age)*f.motion;
    float hue=fract((b.kind+.1f)*.36f);
    float3 tint=mix(float3(1.f,.28f,.24f),float3(.25f,.85f,1.f),smoothstep(.26f,.72f,hue));
    tint=mix(tint,float3(1,.69f,.25f),smoothstep(.34f,.72f,random01(k+7u)));
    float alpha=(1.f-smoothstep(.26f,1.f,life))*(.70f+.30f*sin(age*11.f+a));
    float sz=u*(.0045f+.014f*powr(z,3.f))*(1.f-life*.68f);
    if(festival){sz*=1.65f;alpha*=1.22f;}
    if(ink){sz*=1.24f;alpha*=1.19f;}
    if(i==0){p=b.origin*f.viewport;sz=u*(ink?.05f:.16f);alpha=.83f*exp(-age*8.f); }
    d.position=float4(p/f.viewport*float2(2,-2)+float2(-1,1),0,1);
    d.size=clamp(sz,1.5f,420.f);
    d.kind=half(i==0?0:((i%5u==1u)?2:1));
    d.color=half4(half3(tint),half(alpha));
    return d;
}
fragment half4 sparkFragment(Dot d [[stage_in]],float2 uv [[point_coord]]) {
    half2 q=abs(half2(uv*2-1));
    half r=length(q);
    if(r>=1.h) discard_fragment();
    half beam=d.kind==2.h ? saturate(1.h-8.h*min(q.x,q.y))*(1.h-r):0.h;
    half core=1.h-smoothstep(.02h,.30h,r);
    half strength=exp(-r*4.6h)+(d.kind==0.h?0.h:.82h*core+beam);
    return half4(mix(d.color.rgb,half3(1,.96h,.87h),core),d.color.a*strength);
}

struct Cord { float4 line; float4 params; };
struct Glint { float4 position [[position]]; float2 xy; float4 props; };
constant float2 glintCorners[6]={float2(0,-1),float2(0,1),float2(1,-1),float2(1,-1),float2(0,1),float2(1,1)};
vertex Glint cordVertex(uint i [[vertex_id]], uint slot [[instance_id]], constant Frame &f [[buffer(1)]],
                          constant Cord *lines [[buffer(2)]]) {
    Cord l=lines[slot]; float2 q=glintCorners[i];
    float2 v=l.line.zw-l.line.xy;
    float2 n=float2(v.y,-v.x)/max(1.f,length(v));
    float2 p=l.line.xy+q.x*v+q.y*n*max(4.f,.008f*min(f.viewport.x,f.viewport.y));
    return {float4(p/f.viewport*float2(2,-2)+float2(-1,1),0,1),q,l.params};
}
fragment half4 cordFragment(Glint g [[stage_in]]) {
    float d=abs(g.xy.y),lit=g.props.x;
    float spark=exp(-32.f*abs(fract(g.xy.x-g.props.y*.54f)-.5f));
    float dash=.27f+.52f*smoothstep(.38f,.49f,fract(g.xy.x*34.f));
    float mask=1.f-smoothstep(.046f,.16f,d)+.33f*exp(-d*4.f);
    float a=mix(.44f*dash*mask,mask*(.74f+.4f*spark)+spark*.7f*(1.f-d),lit);
    return half4(half3(mix(float3(.40f,.79f,1.f),float3(1,.79f,.30f),lit)),half(a*g.props.z));
}

// The sleigh and deer are drawn separately; each harness follows the two endpoints.
struct Flight { float4 position [[position]]; float2 uv; float4 props; };
float2 flightPoint(float i,constant Frame &f) {
    float u=min(f.viewport.x,f.viewport.y);
    float t=f.sleigh;
    float x=mix(-.56f*u,f.viewport.x+.14f*u,t/7.6f)+i*.154f*u;
    float y=(.173f+.035f*sin(x/f.viewport.x*5.5f+.9f))*f.viewport.y;
    return float2(x,y+u*(.012f*sin(t*3.f-i*1.02f)-.009f*i));
}
vertex Flight flightVertex(uint i [[vertex_id]], uint slot [[instance_id]], constant Frame &f [[buffer(1)]]) {
    float2 q=glintCorners[i]*float2(1,.5f)+float2(0,.5f);
    float u=min(f.viewport.x,f.viewport.y);
    float2 origin=flightPoint(float(slot),f);
    float2 z=(q-.5f)*u*(slot==0?.195f:.139f);
    float slope=.085f*cos(f.sleigh*2.9f-float(slot)*1.2f)-.078f;
    float2 p=origin+turn(z,slope);
    float2 uv=float2(q.x*.5f+(slot==0?0.f:.5f),q.y);
    if (slot>=4u) {
        float s=float(slot-4u);
        float2 v=flightPoint(s+1.f,f)-flightPoint(s,f);
        float x=q.x;
        p=flightPoint(s,f)+x*v;
        p.y+=u*(x*(1.f-x)*.046f-.006f+.003f*(q.y-.5f));
    }
    return {float4(p/f.viewport*float2(2,-2)+float2(-1,1),0,1),uv,float4(float(slot),q.y,0,0)};
}
fragment half4 flightFragment(Flight g [[stage_in]],texture2d<half> art [[texture(0)]]) {
    if(g.props.x>=4.f)return half4(1,.74h,.29h,.88h);
    constexpr sampler smp(coord::normalized,address::clamp_to_edge,filter::linear);
    half4 col=art.sample(smp,g.uv);
    return half4(col.rgb/max(.001h,col.a),col.a);
}
vertex Dot glitterVertex(uint i [[vertex_id]],constant Frame &f [[buffer(1)]]) {
    float n=random01(i+103u), delay=fract(n+f.sleigh*.89f),z=random01(i+221u);
    float2 q=flightPoint(0,f); float u=min(f.viewport.x,f.viewport.y);
    float a=f.sleigh-delay*1.11f;
    q.x-=(f.viewport.x+.70f*u)*delay*1.11f/7.6f+.057f*u;
    q.y=(.173f+.035f*sin(q.x/f.viewport.x*5.5f+.9f))*f.viewport.y;
    q.y+=u*(.036f+.012f*sin(a*3.f)+delay*(z-.38f)*.12f);
    Dot pt;
    pt.position=float4(q/f.viewport*float2(2,-2)+float2(-1,1),0,1);
    pt.kind=2;pt.light=1;
    pt.size=clamp(u*(.004f+.015f*powr(z,6.f)),1.6f,48.f);
    pt.color=half4(1,.74h,.29h,half((1.f-delay)*(.5f+.46f*sin(7.f*a+n*99.f))));
    return pt;
}

// Five star threads meet at the same off-axis anchor as the particle globe.
vertex Dot filamentVertex(uint i [[vertex_id]],uint finger [[instance_id]],
                          constant Frame &f [[buffer(1)]], constant float2 *tips [[buffer(4)]]) {
    float u=min(f.viewport.x,f.viewport.y);
    float2 start=tips[finger]*f.viewport;
    float3 core=float3((f.palmX-.5f)*.38f,1.09f+(.5f-f.palmY)*.30f,0);
    float2 end=(project(core,f).clip.xy*float2(.5f,-.5f)+.5f)*f.viewport;
    float2 normal=float2(start.y-end.y,end.x-start.x)/max(length(end-start),1.f);
    float seed=random01(i*17u+71u*finger);
    float t=f.seconds*f.motion;
    float w=fract(float(i)/106.f+t*(.29f+.16f*f.gather-.56f*f.expand));
    float2 pos=mix(start,end,w)+normal*u*sin(M_PI_F*w)*
               (.036f*sin(w*4.f+t*1.9f+finger*.98f)+.014f*(seed-.5f));
    float power=(.32f+.45f*seed)*(.3f+.7f*sin(M_PI_F*w));
    float size=.0022f+.0055f*powr(seed,6.f);
    if(i>=106u) {
        float a=(float(i-106u)/44.f)*2.f*M_PI_F+t;
        pos=start+float2(cos(a),sin(a))*u*(.0375f+.002f*sin(t*2.f));
        size=.0042f+.005f*powr(abs(cos(2.5f*a)),12.f);
        power=.65f+.32f*sin(5.f*a);
    }
    if(i==0u){pos=start;size=.132f;power=.53f;}
    float3 color=mix(float3(1,.74f,.34f),float3(.29f,.91f,1.f),.5f+.5f*(f.expand-f.gather));
    Dot d;
    d.position=float4(pos/f.viewport*float2(2,-2)+float2(-1,1),0,1);
    d.size=clamp(u*size,1.5f,410.f);d.kind=(i==0u?0.h:2.h);d.light=1;
    d.color=half4(half3(color),half(power));return d;
}
