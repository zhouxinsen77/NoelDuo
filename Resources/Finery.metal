// Four scalloped strands. Each knot suspends one ornament. The first 448
// instances are individual seed pearls, the last 32 the larger decorations.
struct FineryVertex {
    float4 position [[position]];
    float2 uv;
    float4 surface; // opacity, edge AA, highlight, sheen
    uint kind [[flat]];
};

vertex FineryVertex fineryVertex(uint vertexID [[vertex_id]],uint instance [[instance_id]],
                                  constant Frame &f [[buffer(1)]]) {
    const float2 corners[] = { {-1,-1},{-1,1},{1,-1}, {1,-1},{-1,1},{1,1} };
    const bool pearl=instance<448;
    uint id=pearl ? instance/14 : instance-448;
    uint tier=id<5 ? 0 : id<12 ? 1 : id<21 ? 2 : 3;
    const float4 levels=float4(1.643f,1.253f,.834f,.386f);
    const float4 radii=float4(.211f,.359f,.531f,.685f);
    const float4 phases=float4(.61f,-.03f,.332f,-.043f);
    float u=pearl ? (float(instance%14)+.5f)/14.f : 0.f;
    float theta=(float(id-tier*(tier+4))+u)*2.f*M_PI_F/(5.f+2.f*float(tier))
                 +phases[tier]-f.rotation+.12f;
    float2 radial=float2(sin(theta),cos(theta));
    float seed=random01(id*1949u+101u);
    float sag=4.f*u*(1.f-u);
    float t=f.seconds*f.motion;
    float pulse=exp(-3.8f*abs(f.magic-.14f*float(3-tier)))*f.motion;
    float festive=f.party*f.motion;
    const uint ornaments[32]={
        0,1,3,0,2,
        1,2,0,1,2,1,0,
        2,1,0,2,0,1,2,3,0,
        0,3,1,2,0,1,2,1,0,2,1
    };
    uint kind=pearl ? 4u : ornaments[id]; // bow, candy cane, bell, crystal, pearl
    float scale=1.f+.065f*float(tier);
    float fall=smoothstep(.03f+.12f*seed,.47f+.115f*seed,f.flow);
    float y=levels[tier] + (pearl ? (.085f-.083f*sag)*scale : 0.f);
    float radius=radii[tier]+.027f*sag-.019f*float(pearl);
    float3 p=float3(radial.x*radius,y,radial.y*radius);
    float collapse=smoothstep(.02f,.56f,f.gather);
    float3 center=float3((f.palmX-.5f)*.38f,1.09f+(.5f-f.palmY)*.30f,0);
    p=mix(p,center,collapse*.79f);
    p.xz=turn(p.xz,f.gather*1.55f);
    p.xz*=1.f+.5f*f.expand;
    p.y+=(p.y-1.09f)*.17f*f.expand;
    fall=max(fall,max(collapse,smoothstep(.05f,.94f,f.expand)));
    float direction=normalize(float2(f.eye.x,f.eyeDistance)).x;
    float edge=dot(radial,normalize(float2(f.eye.x,f.eyeDistance)));
    // Opaque in front, softened when the branch turns under the needles.
    float opacity=smoothstep(-.04f,.43f,edge)*(1.f-fall);
    float size=kind==0?.101f:kind==1?.099f:kind==2?.092f:.079f;
    if(pearl) size=(instance%2==0?.009f:.0065f)*(1.f+.24f*festive);
    float4 screen=float4(2.f,2.f,0.f,1.f);
    float extent=1.f;
    if(opacity>.004f) {
        Projection anchor=project(p,f);
        extent=max(pearl?1.32f:7.5f,f.scale*size*scale*anchor.zoom);
        extent*=(1.f+.115f*pulse)*(1.f-.72f*fall);
        screen=anchor.clip;
    }
    float tilt=(seed-.5f)*.51f + (kind==1 ? (id%2==0?.27f:-.29f):0.f);
    tilt+=.055f*sin(t*1.74f+18.f*seed)+.18f*pulse*sin(f.magic*15.f)+.06f*direction;
    float2 q=corners[vertexID]*(pearl ? 1.65f:1.23f);
    float2 az=turn(q,tilt);
    az.x*=pearl?1.f:mix(.84f,1.f,saturate(edge));
    screen.xy+=az*float2(2,-2)*extent/f.viewport;
    float glint=powr(.5f+.5f*sin(theta*1.9f+1.65f*t+seed*16.3f),8.f);
    float shimmer=glint+.65f*pulse+.38f*festive;
    float view=radial.x*.245f-.2f*direction;
    FineryVertex out;
    out.position=screen;
    out.uv=q;
    out.kind=kind;
    out.surface=float4(opacity,.69f/extent,shimmer,view);
    return out;
}

float trimCoverage(float sdf,float aa) {
    return 1.f-smoothstep(-aa,aa,sdf);
}
float trimGlint(float2 p,float radius) {
    float r=length(p)/radius;
    float ray=min(abs(p.x),abs(p.y))/radius;
    return saturate(1.f-r)*exp(-ray*22.f)+exp(-r*10.f);
}
float3 gilt(float u) {
    float wave=.5f+.5f*cos(9.1f*u+2.16f);
    float3 hue=mix(float3(.58f,.239f,.043f),float3(1.f,.76f,.255f),wave);
    return mix(hue,float3(1,.982f,.8f),powr(wave,4.f));
}

void redBow(thread float4 &rgba,float2 p,float aa,float shimmer,float view) {
    float2 q=float2(abs(p.x),p.y);
    float h=q.y;
    float side=p.x>0.f?1.f:-1.f;
    const float3 carmine=float3(.52f,.008f,.045f);
    const float3 satin=float3(1.f,.092f,.126f);
    // Fishtail ribbons hanging behind the knot.
    float along=h+.14f;
    float across=q.x-(.115f+along*.386f+.043f*sin(7.3f*along));
    float width=.12f+.036f*along;
    float tail=max(max(abs(across)-width,-along),h-.563f-.96f*abs(across)+.057f*side);
    float gloss=.5f+.5f*sin(7.f*along+across*11.f+side*.31f);
    float3 ribbon=mix(carmine,satin,gloss);
    ribbon=mix(ribbon,gilt(along),.86f*smoothstep(width-.045f,width-.005f,abs(across)));
    layer(rgba,ribbon,trimCoverage(tail,aa));
    // Flared loops. The central pleat and broad shoulders catch opposite highlights.
    float x=q.x, y=q.y+.172f+.164f*x;
    float span=.086f+.43f*x;
    float inside=max(abs(y)-span, x-.895f+.575f*y*y);
    float v=y/span;
    float bulge=.54f+.45f*cos(6.46f*x-2.6f+side*.25f+view);
    float fold=exp(-11.f*abs(v-.19f*x))*(1.f-x);
    float3 red=mix(carmine,satin,bulge*.76f+.22f);
    red*=.91f+.12f*cos(v*5.f+1.f)-fold*.71f;
    red+=float3(.25f,.16f,.11f)*exp(-17.f*abs(v+.54f))*bulge;
    red=mix(red,gilt(v+.2f*x+view),.95f*trimCoverage(-inside-.033f,aa*.65f));
    layer(rgba,red,trimCoverage(inside,aa));
    // Rounded knot and a centred gold gem.
    float knot=length(float2(p.x,p.y+.145f)*float2(.93f,1.f))-.177f;
    layer(rgba,gilt(p.x*3.f+view),trimCoverage(knot,aa));
    layer(rgba,float3(.95f,.044f,.083f),trimCoverage(knot+.061f,aa));
    layer(rgba,float3(1,.98f,.84f),.88f*trimGlint(p-float2(-.065f,-.205f),.155f));
    layer(rgba,float3(1,.88f,.58f),shimmer*trimGlint(p-float2(.764f,-.699f),.385f));
}

void peppermint(thread float4 &rgba,float2 q,float aa,float shimmer,float view) {
    const float r=.341f;
    const float thickness=.144f;
    float2 p=q-float2(.073f,-.462f);
    // Arc-length parameter makes the peppermint spiral continuous through the hook.
    float arc=clamp(atan2(-min(p.y,-.0001f),-p.x),0.f,M_PI_F);
    float2 normal=float2(-cos(arc),-sin(arc));
    float2 centre=r*normal;
    float path=arc*r;
    if(p.y>0.f) {
        centre.y=min(p.y,p.x>0.f?.113f:1.215f);
        path+=centre.y*(p.x>0.f?1.f:-1.f);
    }
    float2 d=p-centre;
    float edge=length(d)-thickness;
    float u=clamp(dot(normal,d)/thickness,-1.f,1.f);
    float stripe=fract(path*3.51f+asin(u)*.301f+.12f);
    float band=trimCoverage(abs(stripe-.32f)-.202f,aa*3.75f);
    float fine=trimCoverage(abs(stripe-.68f)-.049f,aa*3.3f);
    float3 color=mix(float3(1,.988f,.89f),float3(.988f,.029f,.087f),max(band,.9f*fine));
    float3 n=float3(d/thickness,sqrt(saturate(1.f-dot(d,d)/(thickness*thickness))));
    float3 light=normalize(float3(-.38f+view,-.6f,.68f));
    color*=.53f+.49f*saturate(dot(n,light));
    color+=float3(.46f,.39f,.31f)*powr(saturate(dot(n,normalize(float3(-.37f+view,-.27f,.94f)))),22.f);
    layer(rgba,color,trimCoverage(edge,aa));
    layer(rgba,float3(1,.96f,.8f),shimmer*trimGlint(p-float2(-.21f,-.379f),.365f));
}

void brassBell(thread float4 &rgba,float2 p,float aa,float shimmer,float view) {
    float2 q=float2(abs(p.x),p.y);
    float loop=abs(length(p-float2(0,-.667f))-.137f)-.044f;
    layer(rgba,gilt(p.x*4.f),trimCoverage(loop,aa));
    float bead=length(p-float2(.012f,.615f))-.162f;
    layer(rgba,gilt(p.x*4.f+.36f)*.86f,trimCoverage(bead,aa));
    float ellipse=length(float2(p.x,p.y-.482f)*float2(1,3.95f))-.699f;
    layer(rgba,float3(.327f,.112f,.016f),trimCoverage(ellipse,aa*1.75f));
    float shape=saturate((p.y+.2f)/.69f);
    float width=.452f+.222f*shape*shape*shape;
    float crown=length(float2(p.x,min(0.f,p.y+.134f)))-width;
    float bottom=p.y-.513f+.13f*q.x*q.x;
    float bell=max(crown,bottom);
    float x=p.x/width;
    float3 color=gilt(.654f*x+view+.123f*(.41f-p.y));
    color*=.84f+.23f*cos(4.f*p.y-.21f);
    color+=float3(.37f,.33f,.25f)*exp(-12.f*length(float2(x+.37f-view,p.y+.363f)));
    color=mix(color,float3(.812f,.026f,.053f),.95f*trimCoverage(abs(bottom+.232f)-.055f,aa));
    color=mix(color,float3(.52f,.197f,.044f),.91f*trimCoverage(abs(bottom+.126f)-.025f,aa));
    layer(rgba,color,trimCoverage(bell,aa));
    float lip=abs(bottom+.013f)-.069f;
    layer(rgba,gilt(x*.79f-.03f+view)*(.97f-.17f*sin(24.f*bottom)),
          trimCoverage(max(lip,q.x-.69f+4.f*bottom*bottom),aa));
    layer(rgba,float3(1,1,.92f),(.65f+.7f*shimmer)*trimGlint(p-float2(-.192f,-.393f),.36f));
}

void iceShard(thread float4 &rgba,float2 p,float aa,float shimmer) {
    float a=fract(atan2(p.x,p.y)*.95492965855f+.5f)-.5f;
    float2 q=abs(turn(float2(0,length(p)),a*1.04719755f));
    float stem=max(q.x-.046f,q.y-.845f);
    float tips=max(abs(q.x-q.y+.425f)-.065f,q.x-.241f);
    float prism=min(stem,min(max(tips,.397f-q.y),abs(q.y-.235f+q.x*.577f)-.052f));
    float3 ice=mix(float3(.53f,.833f,1.f),float3(.999f,1.f,1.f),saturate(shimmer+q.y));
    layer(rgba,ice,trimCoverage(prism,aa));
    layer(rgba,float3(1,.86f,.46f),trimCoverage(length(p)-.156f,aa));
    layer(rgba,float3(1,1,1),shimmer*trimGlint(p,.61f));
}

fragment half4 fineryFragment(FineryVertex input [[stage_in]]) {
    float2 p=input.uv;
    float4 light=input.surface;
    float aa=light.y,shimmer=light.z,view=light.w;
    float4 rgba=0;
    if(input.kind==4u) {
        float r=length(p);
        float3 color=mix(float3(.78f,.453f,.126f),float3(1,.967f,.774f),
                         smoothstep(-.6f,.5f,-p.y-.5f*p.x+.4f));
        color+=.1f*shimmer;
        return half4(half3(color),half(light.x*(.89f*trimCoverage(r-1.f,aa)+.11f*exp(-r*r))));
    }
    float dist=length(p);
    layer(rgba,float3(.067f,.013f,.013f),.44f*saturate(1.f-dist*.88f));
    if(input.kind==0u) redBow(rgba,p,aa,shimmer,view);
    else if(input.kind==1u) peppermint(rgba,p,aa,shimmer,view);
    else if(input.kind==2u) brassBell(rgba,p,aa,shimmer,view);
    else iceShard(rgba,p,aa,shimmer);
    return half4(half3(rgba.rgb/max(.0001f,rgba.a)),half(rgba.a*light.x));
}
