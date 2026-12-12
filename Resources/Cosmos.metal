// Both the pine particles and the soft additive clouds travel on the same
// warped disk. Work in disk radii until projection so the two layers stay
// aligned at every aspect ratio and hinge angle.
float cosmosRadius(constant Frame &f) {
    float2 span = f.viewport * mix(float2(.51f,.47f),float2(.49f,.44f),f.folded);
    span *= mix(float2(cos(f.bend),1),float2(1,cos(f.bend)),f.horizontal);
    float room = mix(1.f,.828f,f.folded) / (1.f+.22f*abs(f.x));
    return min(span.x,span.y)*room/f.scale;
}

float3 cosmosPoint(float r, float arm, float lane, float h, constant Frame &f) {
    float time = f.seconds*f.motion;
    float a = arm*M_PI_F + lane + 7.32f*(1.f-sqrt(r+.014f)) +
              f.spin + .091f*time - .48f;
    // Slow breathing of the spiral, quicker close to the nucleus.
    a += .12f*sin(5.f*r-.35f*time) + .12f*f.party*sin(8.f*r-.7f*time);
    float3 q = float3(r*cos(a),r*sin(a),h + .05f*r*sin(a*2.f+4.f*r));
    q.yz = turn(q.yz,.94f+.06f*sin(.18f*time));
    q.xy = turn(q.xy,.36f+.045f*sin(.23f*time));
    if(f.expand>0) {
        float pulse=.5f+.5f*cos(15.f*r-3.4f*time);
        float e=f.expand;
        q.xy=turn(q.xy,e*(.35f*sin(6.f*r-time*.6f)+.17f*lane));
        q.xy*=1.f+e*(.39f+.19f*pulse)*(1.f-.69f*smoothstep(.38f,.99f,r));
        q.y*=1.f+.32f*e;
        q.z+=e*.12f*r*sin(a*3.f-time);
    }
    q.yz = turn(q.yz,-f.tilt);
    q *= cosmosRadius(f);
    q.y += 1.09f;
    return q;
}

// A cool star-forming edge, a red dust lane and a warm galactic bulge.
float3 cosmosTint(float r, float arm, float lane, float seed) {
    float t = .5f+.5f*sin(8.3f*r+2.9f*arm+3.f*lane);
    float3 tint = mix(float3(.20f,.35f,1.f),float3(.044f,.93f,1.f),t);
    float rosy = smoothstep(.18f,.43f,lane+.12f*sin(8.f*r+arm*4.f));
    tint = mix(tint, float3(1.f,.176f,.589f), rosy);
    tint = mix(tint,float3(.95f,.98f,1.f),.78f*smoothstep(.64f,1.f,seed));
    float3 heart = mix(float3(1.4f,1.33f,1.02f),float3(1.28f,.44f,.12f),smoothstep(0.f,.16f,r));
    return mix(heart,tint,smoothstep(.066f,.244f,r));
}

void christmasGalaxy(thread float3 &p, thread float3 &color,
                     thread float &size, thread float &opacity, Particle item,
                     float kind, float seed, float light, constant Frame &f) {
    float u = smoothstep(.14f*fract(seed*11.f),.85f+.15f*seed,f.flow);
    float r = item.orbit.x;
    float arm = step(.5f,fract(seed*23.37f));
    float band = fract(seed*97.291f);
    float lane = (fract(item.orbit.y*.47746483f-r*2.602183f+.5f)-.5f)*2.0944f;
    lane *= band<.38f ? 1.65f : .45f;
    if (band>.73f) lane += .395f+.10f*sin(r*10.f+arm*3.f);
    if (band<.14f) lane -= .51f;
    float h = item.orbit.z*(band<.38f ? .68f : .15f);
    if (band<.18f) {
        // Two narrow interleaved streams with a different winding rate.
        lane = (band<.09f ? -1.06f : .98f) + lane*.17f + .35f*sin(r*6.f+arm*2.f);
        h *= .23f;
    }
    float3 disk = cosmosPoint(r,arm,lane,h,f);
    float pulse = sin(M_PI_F*u)*f.motion;
    p.xz = turn(p.xz,pulse*(.31f+.42f*seed));
    p = mix(p,disk,u) + .22f*pulse*sin(seed*float3(19,113,31));
    float star = kind > 2.5f ? .012f+.059f*seed*seed*seed : .0022f+.0052f*seed*seed*seed;
    size = mix(size,star*cosmosRadius(f),u);
    color = mix(color,cosmosTint(r,arm,lane,seed),u);
    float fade = 1.f-.85f*smoothstep(.78f,1.f,r);
    opacity = mix(1.f,fade*(.37f+.52f*light),u);
}

float cosmosRandom(uint i) {
    i ^= i>>16;
    i *= 0x7feb352du;
    i ^= i>>15;
    i *= 0x846ca68bu;
    i ^= i>>16;
    return float(i>>8)*(1.f/16777216.f);
}

vertex Dot nebulaVertex(uint index [[vertex_id]], constant Frame &f [[buffer(1)]]) {
    float seed = cosmosRandom(index+3u), band = cosmosRandom(index+8311u);
    float r = cosmosRandom(index+16887u);
    float arm = float(index&1u);
    float lane = (cosmosRandom(index+25000u)+cosmosRandom(index+34000u)-1.f)*.45f;
    if (band>.66f) lane += .395f+.10f*sin(r*10.f+arm*3.f);
    float h = (cosmosRandom(index+45000u)-.5f)*.08f;
    float3 tint = cosmosTint(r,arm,lane,seed*.84f);
    float diameter = .055f+.112f*seed;
    float alpha = (.015f+.022f*band)*(1.f-smoothstep(.73f,1.f,r));
    alpha *= .21f+.79f*smoothstep(.025f,.27f,r);
    float kind = 0.f;
    if (index<63u) {
        // Sparse diffraction spikes on the nearer stars.
        r = .17f+.94f*r;
        h += .083f;
        lane += (band-.5f)*1.56f;
        kind = 1.f;
        float twinkle = .5f+.5f*sin(f.motion*f.seconds*(1.3f+band)+seed*111.f);
        diameter = (.038f+.119f*band)*(.84f+.39f*twinkle);
        alpha = .62f+.38f*twinkle;
        tint = mix(tint,float3(1),.64f);
    } else if (index<1700u) {
        // Clusters of hot young stars illuminate the thinner filaments.
        alpha *= 6.f;
        diameter *= .28f;
    }
    if (index==0u) {
        kind = 2.f;
        r = h = 0.f;
        tint = float3(1.f,.73f,.32f);
        alpha = 1.f;
        diameter = .87f;
    }
    alpha*=1.f-smoothstep(0.f,.42f,f.gather);
    Projection q = projectPlume(cosmosPoint(r,arm,lane,h,f),f);
    Dot out;
    out.position = q.clip;
    out.color = half4(half3(tint),half(alpha*smoothstep(.44f,.99f,f.flow)));
    out.kind = half(kind);
    out.light = half(seed);
    out.size = clamp(diameter*f.scale*cosmosRadius(f)*q.zoom,1.f,480.f);
    return out;
}

fragment half4 nebulaFragment(Dot pt [[stage_in]], float2 uv [[point_coord]]) {
    half2 xy = abs(half2(2.f*uv-1.f));
    half d2 = dot(xy,xy);
    half g = max(0.h,exp2(-7.h*d2)-.0078125h);
    half4 rgba = pt.color;
    if (pt.kind>.5h) {
        half span = max(xy.x,xy.y);
        half spike = exp2(-min(xy.x,xy.y)*32.h)*(1.h-span)*(1.h-span);
        if (pt.kind>1.5h) {
            g = .13h*g + .76h*exp2(-39.h*d2) + .93h*exp2(-95.h*xy.y-4.h*xy.x);
        } else {
            g = .23h*g+spike+exp2(-210.h*d2);
        }
    }
    rgba.a *= g;
    return rgba;
}
