#include <metal_stdlib>
using namespace metal;

struct Frame {
    float2 viewport, eye;
    float scale, foot, tilt, eyeDistance;
    float bend, horizontal, seam, depthOffset;
    float seconds, flow, x, y;
    float folded, lift, radius, rotation;
    float magic, party, spin, motion;
    float2 touch;
    float theme, sleigh;
    float gather, expand, palmX, palmY;
};
struct Particle {
    packed_float3 position, tint, attributes, orbit;
};
struct Projection {
    float4 clip;
    float zoom;
};

float2 turn(float2 p, float angle) {
    float c = cos(angle), s = sin(angle);
    return float2(p.x * c - p.y * s, p.x * s + p.y * c);
}

// Intersect the eye-to-particle ray with the actual pair of display planes.
// Their local coordinates agree along the hinge, keeping the scene continuous.
Projection projectWorld(float3 p, constant Frame &f) {
    float c = cos(f.bend), s = sin(f.bend);
    bool table = f.horizontal > .5f;
    const float D = f.eyeDistance;
    float transverse = table ? p.y : p.x;
    float eyeAcross = table ? f.eye.y : f.eye.x;
    float side = transverse*D >= eyeAcross*p.z ? 1.f : -1.f;
    float denominator = c*(D-p.z) + side*s*(transverse-eyeAcross);
    float t = (D*c-side*s*eyeAcross) / max(D * .05f, denominator);
    float2 hit = f.eye + t*(p.xy - f.eye);
    if (table) hit.y = f.seam + hit.y/c;
    else hit.x = f.seam + hit.x/c;
    return {float4(hit*2.f/f.viewport,.5f - .5f*p.z/D,1),t};
}

float3 floorCenter(constant Frame &f) {
    if (f.horizontal > .5f)
        return float3(0,-f.foot*cos(f.bend),f.foot*sin(f.bend));
    return float3(0,-f.foot,f.depthOffset);
}
float3 upAxis(constant Frame &f) {
    return f.horizontal > .5f ? float3(0,sin(f.bend),cos(f.bend)) : float3(0,1,0);
}
Projection project(float3 local, constant Frame &f) {
    float3 p = local * f.scale;
    p.yz = turn(p.yz, f.tilt);
    p += floorCenter(f) + upAxis(f)*f.lift;
    return projectWorld(p,f);
}

// Ease the outer edge of an expanding plume back toward the available
// field of view. Reproject in 3D so the two panels remain continuous.
Projection projectPlume(float3 p, constant Frame &f) {
    Projection hit=project(p,f);
    if(f.expand>0) {
        float excess=length(hit.clip.xy/float2(1.f,.80f))-.56f;
        if(excess>0) {
            float squeeze=.47f*f.expand*excess*excess/(.28f+excess);
            p=mix(p,float3(0,1.09f,0),squeeze/(1.f+squeeze));
            hit=project(p,f);
        }
    }
    return hit;
}

struct Dot {
    float4 position [[position]];
    float size [[point_size]];
    half4 color;
    half light, kind;
};

float random01(uint k);
// @cosmos
// Gestures act in the same local 3D space as the pine and both display panels.
float3 crystalCenter(constant Frame &f) {
    return float3((f.palmX-.5f)*.38f,1.09f+(.5f-f.palmY)*.30f,0);
}

float3 crystalIce(float x) {
    return mix(float3(.05f,.52f,.95f),float3(.37f,1,.90f),.5f+.5f*sin(x));
}

void handMotion(thread float3 &p, thread float3 &color, thread float &size,
                thread float &opacity, Particle item, float kind, float seed, constant Frame &f) {
    float time=f.seconds*f.motion;
    float3 base=float3(0,1.09f,0);
    if(f.expand>0 && f.flow<1) {
        // Open up the boughs. The delayed response at the tips sends a ripple up the tree.
        float e=f.expand*(1.f-smoothstep(0.f,.9f,f.flow));
        float pulse=.5f+.5f*cos(11.f*p.y-3.4f*time+length(p.xz)*4.f);
        float fly=smoothstep(.72f,1.f,seed);
        float3 v=p-base;
        v.xz=turn(v.xz,e*(.36f*sin(v.y*3.f-time)+.46f*fly));
        float room=clamp((.49f*f.viewport.x/f.scale-.70f)*1.14f,.20f,1.f);
        v.xz*=1.f+e*room*(.27f+.24f*pulse+.33f*fly);
        v.y*=1.f+e*(.047f+.066f*pulse+.13f*fly);
        v.y+=e*(seed-.5f)*(.15f+.22f*fly);
        p=v+base;
        color=mix(color,mix(float3(1,.35f,.15f),float3(1,.89f,.56f),pulse),e*fly*.80f);
        size*=1.f+e*(.14f+.22f*pulse);
    }
    if(f.gather<=0) return;
    float u=smoothstep(.17f*seed,.79f+.21f*seed,f.gather);
    float curl=sin(M_PI_F*u);
    float az=item.orbit.y*2.76f+time*.41f+f.spin;
    float y=2.f*fract(seed*19.389f)-1.f;
    float r=sqrt(max(0.f,1.f-y*y));
    float3 n=float3(r*cos(az),y,r*sin(az));
    float band=.5f+.5f*cos(3.f*az+y*9.7f-.91f*time);
    n.xy=turn(n.xy,.28f);
    n.yz=turn(n.yz,-f.tilt);
    float3 shell=crystalCenter(f)+n*(.54f+.009f*sin(4.f*az+time*1.9f));
    float3 v=p-base;
    v.xz=turn(v.xz,u*(2.85f+2.6f*v.y));
    v.xy=turn(v.xy,curl*.48f);
    p=mix(v+base,shell,u);
    // Braided filaments trace three helices on their way into the crystal.
    float lane=floor(3.f*seed);
    float phi=item.position.y*5.f+lane*2.0944f+time+f.gather*4.f;
    float radius=.57f+.21f*cos(item.position.y*2.6f)+.15f*item.orbit.x;
    float3 helix=float3(radius*cos(phi),item.position.y-1.02f,radius*sin(phi));
    helix.xy=turn(helix.xy,.18f*sin(time));
    float braid=sin(M_PI_F*f.gather);
    braid*=braid*(.75f+.25f*fract(seed*37.f));
    p=mix(p,base+helix,braid);
    float3 silk=lane<.5f ? float3(.13f,.87f,1) : lane>1.5f ? float3(1,.31f,.52f) : float3(1,.77f,.33f);
    color=mix(color,silk,braid);
    // Reflections in the ice, with a thin winding gold inlay.
    float3 eye=normalize(float3(f.eye/f.eyeDistance,1));
    eye.yz=turn(eye.yz,-f.tilt);
    float face=dot(n,eye);
    float edge=powr(1.f-abs(clamp(face,-1.f,1.f)),2.f);
    float sparkle=powr(.5f+.5f*sin(seed*442.f+time*2.77f),13.f);
    float3 ice=crystalIce(az*2.f-y*4.f)*(.24f+.90f*edge+.34f*sparkle);
    ice+=float3(.41f,.47f,.47f)*powr(saturate(dot(n,normalize(eye+float3(-.58f,.81f,0)))),31.f);
    float gilt=smoothstep(.94f,.997f,band);
    float3 tint=mix(ice,float3(1,.61f,.23f)*(.62f+.54f*sparkle),gilt);
    if (kind>2.5f) tint=mix(float3(.13f,.67f,1),float3(1,.59f,.12f),gilt);
    color=mix(color,tint,u*(1.f-braid));
    float compact=kind>2.5f ? .026f+.073f*sparkle : .0036f+.004f*sparkle;
    size=mix(size,compact,u);
    opacity=mix(opacity,(kind>2.5f ? .35f : .72f)*(.48f+.52f*smoothstep(-.55f,.06f,face)),u);
}

// 6144 additive points: orbiting ribbons, a sixfold snow crystal and comets.
vertex Dot vortexVertex(uint i [[vertex_id]], constant Frame &f [[buffer(1)]]) {
    float seed=random01(i+71u), noise=random01(i+6901u);
    float time=f.seconds*f.motion;
    float g=f.gather, e=f.expand, strength=max(g,e);
    float3 center=mix(float3(0,1.09f,0),crystalCenter(f),g);
    float3 ember=float3(1,.61f,.19f);
    float3 ice=float3(.20f,.79f,1);
    float3 tint;
    float3 v;
    float alpha,diameter,kind=0;
    float radius=mix(min(1.19f,.40f*f.viewport.x/f.scale),.64f,g)+e*.14f;
    float blink=.5f+.5f*sin(seed*287.f+time*3.f);
    if(i<3072u){
        uint ring=i/1024;
        float a=float(i%1024)*.00613592315f+time*(.49f+.17f*ring)+f.spin;
        float h=sin(a*3.f+time*.46f+ring*2.f);
        float rad=radius*(.99f+.09f*ring+.045f*h+.05f*(noise-.5f));
        v=float3(rad*cos(a),rad*sin(a),.024f*(seed-.5f));
        v.yz=turn(v.yz,.98f+.16f*ring+.13f*sin(time*.46f));
        v.xy=turn(v.xy,(ring-1.f)*(.64f+e*.37f)+.31f+.19f*sin(time*.44f));
        if(e>0) {
            v.z*=1.f-.56f*e;
            v.y*=1.f-.22f*e;
        }
        tint=ring==0?ice:ring==1?ember:float3(1,.27f,.46f);
        alpha=(.33f+.5f*blink)*(.18f+.82f*smoothstep(-.2f,.29f,v.z));
        diameter=.009f+.029f*seed*seed;
        if(i%103u==0){kind=1;diameter=.12f+.084f*blink;alpha*=1.37f;}
    } else if(i<5120u && g>0) {
        uint k=i-3072u;
        float angle=float(k%6u)*M_PI_F/3.f+.22f*time+f.spin;
        float2 ray=float2(.012f+.34f*seed,0);
        if((k/6u)%5u>2u){
            ray=float2(.178f+.076f*float((k/6u)%2u),0)+float2(.069f,k%7u<3u?.06f:-.06f)*seed;
        } else if((k/6u)%4u==0u) {
            ray=mix(float2(.118f,0),float2(.059f,.1022f),seed);
        }
        ray.y+=.009f*(noise-.5f);
        v=float3(turn(ray,angle),.036f*sin(angle));
        tint=mix(ember,float3(1,.96f,.73f),noise);
        alpha=(.27f+.20f*blink)*smoothstep(.48f,.94f,g);
        diameter=.013f+.011f*seed;
        if(k<6u){
            v=float3(.35f*cos(angle),.35f*sin(angle),0);
            kind=1;diameter=.16f;alpha*=1.9f;
        }
    } else {
        uint k=i-3072u;
        float tail=float(k%64u)/64.f;
        float phase=random01(k/64u+114u);
        float age=fract(time*(.37f+phase*.27f)+phase*19.f);
        float a=phase*42.f+time*.136f+f.spin;
        float d=mix(.64f,1.45f,age)-.215f*tail;
        if(g>0) d=1.46f-.85f*age+.23f*tail;
        float rad=radius*d;
        a+=g*(d*1.71f)+e*(.13f*sin(time+phase*38.f)-.046f*tail);
        v=float3(rad*cos(a),rad*sin(a),.36f*cos(phase*39.f));
        tint=phase>.53f?ice:ember;
        alpha=.43f*(1.f-tail)*sin(M_PI_F*age);
        diameter=.009f+.032f*(1.f-tail);
        if(k%64u==0u){kind=1;diameter=.16f;alpha*=1.8f;}
    }
    if(i==3139u && g>0){
        v=float3(0);tint=float3(1,.76f,.44f);alpha=smoothstep(.66f,.99f,g);
        diameter=.52f;kind=1;
    }
    v.yz=turn(v.yz,-f.tilt);
    Projection projected=project(center+v,f);
    // Let the tails travel freely off screen beyond the main silhouette.
    if(e>0) alpha*=1.f-smoothstep(.78f,1.02f,max(abs(projected.clip.x),abs(projected.clip.y)));
    Dot out;
    out.position=projected.clip;
    out.size=clamp(diameter*f.scale*projected.zoom,1.5f,220.f);
    out.kind=half(kind);
    out.light=half(blink);
    out.color=half4(half3(tint),half(alpha*strength));
    return out;
}

fragment half4 vortexFragment(Dot pt [[stage_in]],float2 uv [[point_coord]]) {
    half2 q=abs(half2(2.f*uv-1.f));
    half d=dot(q,q);
    half glow=max(0.h,exp2(-6.h*d)-.015625h);
    if(pt.kind>.5h){
        half ray=exp2(-min(q.x,q.y)*30.h)*saturate(1.h-max(q.x,q.y));
        glow=.27h*glow+exp2(-154.h*d)+ray;
    }
    return half4(pt.color.rgb,pt.color.a*glow);
}

vertex Dot pineVertex(uint index [[vertex_id]],
                      const device Particle *model [[buffer(0)]],
                      constant Frame &f [[buffer(1)]]) {
    Particle item = model[index];
    float3 p = item.position, color = item.tint;
    float seed = item.attributes.z, size = item.attributes.x, kind = item.attributes.y;
    float light = .78f + .22f * sin(f.seconds * (1.2f+1.6f*fract(seed*79.f)) + seed*93.f);
    float opacity = 1;
    p.xz = turn(p.xz,f.rotation);
    if (f.flow > 0) christmasGalaxy(p,color,size,opacity,item,kind,seed,light,f);
    float tree = 1.f - smoothstep(0.f,.8f,f.flow);
    if (tree > 0.f) {
        // A travelling chaser along the spiral and snow collecting on the outer boughs.
        float ang = atan2(p.z,p.x);
        float chase = powr(.5f+.5f*cos(ang+13.f*p.y-2.25f*f.seconds*f.motion),5.f);
        float3 accent = f.theme < .5f ? float3(1,.68f,.24f) :
                       f.theme < 1.5f ? float3(1,.12f,.085f) :
                       f.theme < 2.5f ? float3(.10f,1,.90f) : float3(1,.35f,.65f);
        float rim = smoothstep(.235f,.385f,length(p.xz)/max(.15f,2.25f-p.y));
        if (kind < .5f) {
            float frost = smoothstep(.78f,.976f,fract(seed*11.3f)) * rim;
            color *= mix(float3(1),float3(1.06f,1.31f,1.18f)+.2f*chase,tree);
            color = mix(color,float3(.65f,.86f,1),frost*tree*.87f);
            size *= 1.f + tree*(.135f+frost*.69f);
        } else if (kind > 2.5f || kind < 1.5f) {
            if(f.theme>.5f) color = mix(color,accent,tree*(.43f+.49f*step(.4f,seed)));
            color *= 1.f+tree*(.32f+.5f*chase);
            light += tree*chase*.34f;
            size *= 1.f+tree*(.18f+.18f*chase);
        } else if (kind>=1.5f) {
            size*=1.f+.18f*tree;
            color=mix(color,accent,.33f*tree*step(.5f,f.theme)*step(.26f,seed));
        }
    }
    if (f.gather>0 || f.expand>0) handMotion(p,color,size,opacity,item,kind,seed,f);
    float facing = p.z + p.x*f.eye.x/f.eyeDistance;
    color *= 1.f + .16f*f.folded;
    if (kind < 1.5f) {
        color *= mix(.53f+.65f*smoothstep(-.28f,.75f,facing),.97f,f.flow);
        if (kind > .5f) color *= .85f+.28f*light;
        else opacity *= .95f-.33f*f.flow;
    } else if (kind > 2.5f) {
        opacity *= mix(smoothstep(-.19f,.19f,facing),.7f,f.flow);
    }
    Projection projected = projectPlume(p, f);
    if (f.magic<1.25f) {
        float2 delta = ((projected.clip.xy*float2(.5f,-.5f)+.5f)-f.touch)*f.viewport;
        float d = length(delta)/min(f.viewport.x,f.viewport.y);
        float wave = exp(-17.f*abs(d-f.magic*.68f))*(1.f-smoothstep(.38f,1.24f,f.magic));
        projected.clip.xy += f.motion*wave*.031f*delta/max(length(delta),1.f)*float2(1,-1);
        color += float3(1,.64f,.20f)*wave*(.28f+.43f*seed);
        size *= 1.f+wave*.52f;
    }
    if (f.party>0.f) {
        float twinkle=powr(.5f+.5f*sin(f.seconds*6.f+19.f*p.y+seed*51.f),6.f);
        color+=f.party*twinkle*float3(.36f,.22f,.11f);
        size*=1.f+f.party*twinkle*.36f;
    }
    Dot out;
    out.position = projected.clip;
    out.size = clamp(size*f.scale*projected.zoom, 1.15f, 460.f);
    out.color = half4(half3(color), half(opacity));
    out.light = half(light);
    out.kind = half(kind);
    return out;
}

fragment half4 pineFragment(Dot point [[stage_in]], float2 uv [[point_coord]]) {
    half2 q = half2(2.f*uv - 1.f);
    half r = length(q);
    if (r > .985h) discard_fragment();
    half4 rgba = point.color;
    if (point.kind < 1.5h) {
        rgba.a *= 1.h-smoothstep(.53h,1.h,r);
    } else if (point.kind < 2.5h) {
        half3 n = half3(q.x,-q.y,sqrt(1.h-r*r));
        half diffuse = saturate(dot(n,half3(-.42h,.68h,.6h)));
        half specular = powr(saturate(dot(n,normalize(half3(-.36h,.46h,.82h)))),45.h);
        rgba.rgb = rgba.rgb*(.34h+.78h*diffuse) + half3(1,.96h,.83h)*specular +
            half3(.49h,.65h,.78h)*powr(1.h-n.z,3.h)*.75h +
            half3(.29h,.16h,.06h)*smoothstep(.44h,1.h,-n.y);
        rgba.a *= 1.h - smoothstep(.90h,1.h,r);
    } else {
        half core = 1.h-smoothstep(0.h,.17h,r);
        half halo = max(0.h,exp(-r*4.8h)-.008h);
        half intensity = .95h*core+.62h*halo;
        if (point.kind > 3.5h) {
            half ray = powr(saturate(1.h-min(abs(q.x),abs(q.y))*30.h),3.h);
            intensity += ray*(1.h-r)*(1.h-r);
        }
        rgba.a *= intensity * point.light;
        rgba.rgb = mix(rgba.rgb,half3(1,.99h,.9h),core);
    }
    return rgba;
}

struct Facet {
    float4 position [[position]];
    half4 color;
};
constant half3 gold[10] = {
    half3(1,.97,.79),half3(.89,.57,.20),half3(1,.88,.53),half3(.95,.68,.25),half3(1,.95,.67),
    half3(.82,.54,.16),half3(1,1,.85),half3(.93,.62,.17),half3(1,.81,.39),half3(1,.95,.75)
};
vertex Facet starVertex(uint index [[vertex_id]], constant Frame &f [[buffer(1)]]) {
    uint facet = index/3, vertexInFacet = index%3;
    float3 p = float3(0,2.155f,.038f);
    if (vertexInFacet > 0) {
        uint corner = facet + vertexInFacet - 1;
        float angle = M_PI_F*(.5f-.2f*corner);
        float r = (corner%2 ? .052f : .12f)*(1.f+.22f*f.party);
        p = float3(r*cos(angle),2.155f+r*sin(angle),0);
    }
    p.xz = turn(p.xz,.24f*sin(f.rotation));
    Facet result;
    result.position = project(p,f).clip;
    result.color = half4(gold[facet], half((1.f-smoothstep(0.f,.5f,f.flow))*(1.f-smoothstep(0.f,.4f,max(f.gather,f.expand)))));
    return result;
}
fragment half4 starFragment(Facet in [[stage_in]]) { return in.color; }

float random01(uint k) {
    k ^= k >> 16;
    k *= 0x7feb352du;
    k ^= k >> 15;
    k *= 0x846ca68bu;
    k ^= k >> 16;
    return float(k) * 2.3283064e-10f;
}
vertex Dot airVertex(uint i [[vertex_id]], constant Frame &f [[buffer(1)]]) {
    Dot out;
    out.kind = half(i);
    out.light = 1;
    if (i < 3) {
        float y = i == 0 ? 2.155f : (i == 1 ? 0.f : 1.09f);
        out.position = i == 1 ? projectWorld(floorCenter(f),f).clip : project(float3(0,y,0),f).clip;
        out.size = min(490.f, f.scale*(i == 0 ? .68f : i == 1 ? 1.72f : 1.f));
        float intensity = i == 0 ? (.63f+.09f*sin(f.seconds*2.f))*(1.f-f.flow)
                        : i == 1 ? .26f*(1.f-f.flow)*(1.f-f.folded) : .78f*f.flow;
        out.color = half4(1,.72h,.34h,half(intensity*(1.f-smoothstep(0.f,.42f,max(f.gather,f.expand)))));
    } else {
        float depth = random01(i*4+1);
        float seed = random01(i*4+2);
        float u = random01(i*4) + .011f*sin(f.seconds*.53f + seed*32.f) - f.x*.041f*depth;
        float v = random01(i*4+3) - f.seconds*(.015f+.053f*depth*depth) + f.y*.018f*depth;
        float glint = powr(.5f+.5f*sin(f.seconds*(1.5f+seed)+depth*54.f), 12.f);
        if (i < 21) {
            // Out-of-focus lights drift slowly across the edges of the scene.
            u = (i % 2 ? 1.f : -1.f) * (.60f + .42f*random01(i*4)) +
                .035f*sin(f.seconds*.37f+i) - .079f*f.x*depth;
            v = .50f-fract(random01(i*4+3) - f.seconds*.028f);
            out.position = float4(u, 1.95f*v, 0, 1);
            out.size = min(f.viewport.x, f.viewport.y)*(.024f + .057f*depth);
            half3 tint = i%3 ? half3(1,.69h,.29h) : half3(.23h,.95h,.92h);
            out.color = half4(tint,half((.055f+.058f*glint)*(1.f-4.f*v*v)));
        } else {
            out.position = float4((fract(float2(u,v))-.5f)*2.06f,0,1);
            out.size = clamp(f.viewport.y/760.f * (1.4f+depth*depth*5.f),1.5f,18.f);
            out.color = half4(.85h,.93h,1,half(.30f+.46f*seed));
            out.light = half(glint);
            if (i%6 == 0) out.size *= 2.35f;
        }
    }
    return out;
}
fragment half4 airFragment(Dot point [[stage_in]], float2 uv [[point_coord]]) {
    half2 q = half2(uv*2.f-1.f);
    if (point.kind == 1.h) q.y *= 6.h;
    if (point.kind == 2.h) q.y *= 1.5h;
    half r = length(q);
    half brightness;
    if (point.kind < 3.h) {
        brightness = max(0.h,exp(-r*4.h)-.018h);
    } else if (point.kind < 21.h) {
        brightness = .7h*(1.h-smoothstep(.44h,1.h,r)) + .25h*exp(-16.h*abs(r-.69h));
    } else if (uint(point.kind)%6 == 0) {
        half ray = max(0.h,1.h-12.h*min(abs(q.x),abs(q.y)));
        brightness = (1.h-smoothstep(.04h,.38h,r)) + ray*point.light*saturate(1.h-r);
    } else {
        brightness = 1.h-smoothstep(.12h,.95h,r);
    }
    return half4(point.color.rgb,point.color.a*brightness);
}

// The transparent pass adds drifting sky light over the mountain photograph.
// Accumulate layers premultiplied, then undo the premultiplication once for
// the source-alpha blend state shared by the other render passes.
void layer(thread float4 &dst, float3 rgb, float opacity) {
    float a = saturate(opacity);
    dst = mix(dst,float4(rgb,1),a);
}

void skyLights(thread float4 &out, float2 uv, constant Frame &f) {
    float fade = 1.f-smoothstep(.38f,.62f,uv.y);
    if (fade <= 0.f) return;
    float t = f.seconds;
    float x = uv.x - f.x*.012f;
    float y = uv.y + f.y*.008f;
    // The lower lip of the aurora is crisper than the tall faint curtains.
    float broad = sin(x*6.4f + t*.106f);
    float sweep = sin(x*14.f + broad*.67f - t*.123f);
    float band = .272f + broad*.074f + sweep*.025f - y;
    float fringe = x + .074f*y + sin(x*17.f + t*.26f)*.014f;
    float fibers = .75f + .16f*sin(fringe*101.f - t*.46f)
                  + .09f*sin(fringe*277.f + t*.18f);
    float veil = smoothstep(-.047f,.012f,band)*exp(-7.f*max(0.f,band));
    float edge = exp(-55.f*abs(band));
    float alpha = (.21f*veil*fibers + .073f*edge) * (.83f+.17f*sweep);
    float3 color = mix(float3(.08f,.94f,.77f),float3(.40f,.44f,1),smoothstep(.02f,.22f,band));
    layer(out,color,alpha*fade);

    float pixels = min(f.viewport.x,f.viewport.y);
    float2 sky = float2(x,y)*f.viewport/pixels;
    float2 cell = floor(sky*12.f);
    uint id = uint(int(cell.x) + int(cell.y)*131 + 1409);
    float phase = random01(id);
    if (phase > .66f) {
        float2 center = .18f + .64f * float2(random01(id+319),random01(id+825));
        float2 q = (fract(sky*12.f)-center)*7.5f;
        float twinkle = powr(.5f+.5f*sin(t*(1.1f+phase)+phase*83.f),4.f);
        float radius = length(q);
        float rays = saturate(1.f-14.f*min(abs(q.x),abs(q.y))) * saturate(1.f-radius);
        float spark = exp(-radius*12.f) + rays*twinkle;
        layer(out,float3(.84f,.95f,1),fade*(.25f+.75f*twinkle)*spark);
    }

    float tick = (t+6.2f)/9.4f;
    float age = fract(tick)*9.4f;
    if (age < 1.24f) {
        // The tail has a fixed physical width, even on a very wide display.
        float where = random01(uint(floor(tick))+123u);
        float2 start = float2((.59f+.33f*where)*f.viewport.x/pixels,.044f+.095f*where);
        float2 trail = turn(sky-start,.50f);
        float behind = trail.x+.38f*age;
        float streak = exp(-abs(trail.y)*1220.f) * saturate(1.f-behind/.164f)
                      * smoothstep(-.002f,0.f,behind);
        float tip = exp(-length(float2(behind,trail.y))*370.f);
        float life = smoothstep(0.f,.12f,age)*(1.f-smoothstep(.73f,1.24f,age));
        layer(out,float3(.88f,.96f,1),life*fade*(.66f*streak+tip));
    }
}

struct Sky {
    float4 position [[position]];
};
vertex Sky spaceVertex(uint id [[vertex_id]]) {
    float2 p = float2(id==1 ? 3.f : -1.f, id==2 ? 3.f : -1.f);
    return Sky{float4(p,.99f,1)};
}
fragment half4 spaceFragment(Sky v [[stage_in]], constant Frame &f [[buffer(1)]]) {
    float2 pixel = v.position.xy;
    float4 out = 0;
    skyLights(out,pixel/f.viewport,f);
    if (f.folded <= .001f)
        return half4(half3(out.rgb/max(out.a,.0001f)), half(out.a));
    // Intersect a ray through each physical pixel with the floating stage.
    float2 q = float2(pixel.x - f.viewport.x*.5f, f.viewport.y*.5f - pixel.y);
    float3 hit = float3(q,0);
    float c=cos(f.bend),s=sin(f.bend);
    if (f.horizontal > .5f) {
        float t=q.y-f.seam;
        hit.yz=float2(t*c,abs(t)*s);
    } else {
        float t=q.x-f.seam;
        hit.xz=float2(t*c,abs(t)*s);
    }
    float3 eye=float3(f.eye,f.eyeDistance);
    float3 ray=hit-eye;
    float3 center=floorCenter(f);
    float3 n=upAxis(f);
    float3 forward=float3(0,-n.z,n.y);
    float d=dot(center-eye,n)/min(-.001f,dot(ray,n));
    float3 p=(eye+ray*d-center)/max(1.f,f.radius);
    float2 uv=float2(p.x,dot(p,forward));
    float r=length(uv);
    float floorFade = (1.f-smoothstep(1.35f,2.9f,r))*f.folded;
    if (r<3.f) {
        float theta=atan2(uv.y,uv.x);
        float halo = exp(-3.9f*abs(r-.9f));
        float pulse = .87f+.13f*cos(theta*3.f-f.seconds*1.16f);
        float width = max(.003f, .68f/f.radius);
        float filigree=exp(-abs(r-1.f)/width) + .54f*exp(-abs(r-.932f)/(width*.86f));
        float arc = powr(.5f+.5f*cos(2.f*theta-f.seconds*.7f),6.f);
        filigree += .57f*arc*exp(-abs(r-1.095f)/width);
        float shade = .56f*exp(-r*r*1.8f) + .17f*exp(-r*r*.52f);
        layer(out, float3(.008f,.024f,.063f), shade*floorFade);
        layer(out, float3(.12f,.60f,.72f), .13f*exp(-9.f*abs(r-.776f))*floorFade);
        float glimmer = (filigree*.86f + .23f*halo + arc*halo*.24f)*pulse;
        layer(out,float3(1.f,.76f,.38f),floorFade*glimmer);
    }
    return half4(half3(out.rgb/max(out.a,.0001f)), half(out.a));
}

vertex Dot motesVertex(uint i [[vertex_id]], constant Frame &f [[buffer(1)]]) {
    float u=random01(5*i), v=random01(5*i+1), w=random01(5*i+2);
    float seed=random01(5*i+3);
    float a=u*2.f*M_PI_F+f.seconds*(.06f+.017f*v);
    float r=v*.6f+.69f;
    float height=0.f;
    float opacity=.23f+.7f*w;
    if (i<520) {
        float h=fract(w+f.seconds*(.071f+.043f*v));
        height=h*2.75f;
        r=(.82f+.55f*v)*(1.f-.22f*h);
        a+=h*1.48f;
        opacity*=sin(M_PI_F*h)*.84f;
    } else if (i<1160) {
        r=.99f+(v-.5f)*.13f;
    } else {
        r=.1f+v*1.6f;
        opacity*=.48f;
    }
    float3 n=upAxis(f);
    float3 forward=float3(0,-n.z,n.y);
    float3 pos=floorCenter(f) + f.radius*(float3(cos(a)*r,0,0) + forward*sin(a)*r + n*height);
    Projection result=projectWorld(pos,f);
    Dot dot;
    dot.position=result.clip;
    dot.size=max(1.25f,(.009f+powr(seed,6.f)*.029f)*f.radius*result.zoom);
    float twinkle=.75f+.25f*sin(w*22.f+f.seconds*(1.4f+seed*2.3f));
    dot.color=half4(mix(half3(1,.61h,.21h),half3(1,.99h,.8h),half(w)), half(opacity*twinkle*f.folded));
    dot.light=1; dot.kind=1;
    return dot;
}
fragment half4 motesFragment(Dot pt [[stage_in]], float2 uv [[point_coord]]) {
    half r=length(half2(uv*2.f-1.f));
    return half4(pt.color.rgb,pt.color.a*(1.h-smoothstep(.1h,1.h,r)));
}

