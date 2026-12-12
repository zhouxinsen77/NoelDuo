
// A small instanced, camera-facing glass ornament with a photo inside.
// Positions and hit-testing share the same projected centres in the host.
struct Pendant {
    float2 center;
    float radius, alpha;
    float index, tilt, time, orbit;
};
struct CharmVarying {
    float4 position [[position]];
    float2 uv;
    float4 props;
    float radius;
};

vertex CharmVarying charmVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                                constant Frame &f [[buffer(1)]],
                                constant Pendant *items [[buffer(2)]]) {
    const float2 corners[] = { {-1,-1}, {-1,1}, {1,-1}, {1,-1}, {-1,1}, {1,1} };
    Pendant item = items[iid];
    float2 q = corners[vid]*1.64f;
    float2 pos = item.center + turn(q,item.tilt)*item.radius;
    CharmVarying out;
    out.position = float4((pos/f.viewport-.5f)*float2(2,-2),.05f,1);
    out.uv = q;
    out.props = float4(item.alpha,item.index,item.time,item.orbit);
    out.radius = item.radius;
    return out;
}

fragment half4 charmFragment(CharmVarying v [[stage_in]],
                            texture2d_array<half,access::sample> images [[texture(0)]]) {
    constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 q=v.uv;
    float r=length(q);
    float aa=max(.003f, .82f/max(1.f,v.radius));
    float fade=v.props.x, layer=v.props.y, t=v.props.z, orbit=v.props.w;
    float wave=.5f+.5f*sin(1.7f*t+1.92f*layer);
    float3 gold=float3(1.f,.71f,.32f);
    float3 pearl=float3(1.f,.978f,.818f);
    float3 base=float3(.24f,.075f,.026f);
    float3 color=gold;
    float alpha=.42f*max(0.f,exp(-max(0.f,r-1.f)*6.f)-.024f)*(.58f+.42f*wave);
    // The scalloped crown and fine hanging thread disappear in orbit.
    if (q.y<-.85f && abs(q.x)<.26f && orbit<.99f) {
        float filament = 1.f-smoothstep(.008f,.011f+aa,abs(q.x));
        float loop=abs(length(float2(q.x,q.y+1.215f))-.095f);
        float cap = (1.f-smoothstep(.178f,.18f+aa,abs(q.x))) * smoothstep(-1.15f-aa,-1.15f,q.y);
        float hardware=max(cap, max(1.f-smoothstep(.018f,.02f+aa,loop),
                               filament*smoothstep(-1.62f,-1.37f,q.y)*step(q.y,-1.30f)));
        color=mix(gold,pearl,.36f+.34f*sin(q.x*70.f));
        alpha=max(alpha,hardware*(1.f-orbit));
    }
    if (r<1.02f+aa) {
        float angle=atan2(q.y,q.x);
        float side=cos(angle+2.14f);
        float band=.5f+.5f*sin(angle*4.f+.47f);
        float3 metal=mix(float3(.57f,.255f,.046f),gold,band);
        metal=mix(metal,pearl,.32f+.31f*cos((r-.95f)*82.f));
        metal+=.22f*powr(abs(side),8.f);
        float outside=1.f-smoothstep(.99f-aa,1.f+aa,r);
        float rim=smoothstep(.85f-aa,.85f+aa,r);
        float2 uv=clamp(q*(.548f+.022f*r*r)+.5f,0.f,1.f);
        float3 photo=float3(images.sample(smp,uv,uint(layer+.5f)).rgb);
        float bevel=smoothstep(.66f,.9f,r);
        photo*=1.f-.33f*bevel;
        float ref=length((q-float2(-.29f,-.51f))*float2(1.8f,4.1f));
        photo+=.22f*exp(-ref*ref*2.f)*pearl;
        photo+=.46f*powr(saturate((-q.x-q.y)*.72f+.12f),9.f)*pearl;
        photo+=.21f*powr(saturate((q.y+.6f*q.x)*.89f+.15f),8.f)*float3(.6f,.83f,1.f);
        float ring = 1.f-smoothstep(.013f,.016f+aa,abs(r-.875f));
        metal=mix(metal,base,ring*.68f);
        color=mix(color,mix(photo,metal,rim),outside);
        alpha=mix(alpha,1.f,outside);
    }
    float2 glint=abs(q-float2(-.684f,-.643f));
    float amt=(.46f+.54f*wave)*exp(-length(glint)*6.2f)*exp(-min(glint.x,glint.y)*39.f);
    color=mix(color,pearl,saturate(amt*2.2f));
    alpha=max(alpha,amt);
    return half4(half3(color),half(fade*alpha));
}
