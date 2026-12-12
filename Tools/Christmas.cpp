// Original arrangement and sound synthesis for James Pierpont's 1857 "Jingle Bells".
// clang++ -std=c++17 -O3 Christmas.cpp -o carol
// ./carol carol.wav
// afconvert -f m4af -d aac -b 192000 -q 127 carol.wav ../Resources/Christmas.m4a
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <random>
#include <string>
#include <vector>
using namespace std;
constexpr int hz=44100, beat=22050, length=beat*128;
constexpr double tau=6.283185307179586;
using Stereo=array<float,2>;
static vector<Stereo> buf(length);
static mt19937 prng(1897);
static double bipolar() { return 2.0*prng()/prng.max()-1; }
// Every sound wraps on the bar line, including reverberation.
static void note(double start,double midi,double gain,double pan,double decay,double rise,
                 double hold,double release,initializer_list<array<double,3>> spectrum) {
    double freq=440*exp2((midi+2-69)/12.), l=gain*sqrt(.5-.5*pan), r=gain*sqrt(.5+.5*pan);
    int index=lround(start*beat)+length;
    int frames=min(int((hold+release*6)*hz),int(6*decay*hz));
    for(auto spec:spectrum) {
        auto [harmonic,amount,damp]=spec;
        if(freq*harmonic>15200)continue;
        double step=tau*freq*harmonic/hz;
        double a=2*cos(step),y1=0,y0=-sin(step);
        double b=exp(-damp/(hz*decay)),e=amount;
        double s=exp(-1./(hz*rise)),attack=1.0;
        double rolloff=exp(-1./(hz*release));
        int end=min(frames,int(6*decay*hz/damp));
        for(int i=0;i<end;i++) {
            double y=a*y1-y0;y0=y1;y1=y;
            double sample=y*e*(1-attack);
            Stereo &p=buf[(index+i)%length];
            p[0]+=l*sample;p[1]+=r*sample;
            attack*=s;e*=b;
            if(i>=hold*hz)e*=rolloff;
        }
    }
}
static void piano(double t,int pitch,double gain,double pan,double gate) {
    note(t,pitch,gain,pan,1.05,.005,gate,.14,
        {{1,.81,1},{1.0016,.28,1.13},{2.001,.38,1.5},{3.004,.21,2.2},
         {4.01,.08,3.8},{5.02,.12,7.7},{7.06,.052,17},{8.12,.025,21}});
}
static void box(double t,int pitch,double gain,double pan) {
    note(t,pitch,gain,pan,.58,.0035,1.28,.35,
        {{1,.86,1},{2.003,.15,1.75},{3.047,.049,4.7},{5.407,.088,9.8},{8.35,.03,27}});
    note(t+.009,pitch+12,gain*.25,-pan,.79,.0018,1.4,.4,
        {{1,.82,1},{1.004,.18,1.17},{2.76,.15,4},{4.96,.1,10}});
}
static void sleigh(double t,double gain,double pan) {
    for(int i=0;i<10;i++) {
        double p=86+12*bipolar();
        note(t-.056+i*.0105+.007*bipolar(),p,gain*(1+.32*bipolar()),pan,.052,.0008,.14,.05,
            {{1,.06,1.2},{1.46,.16,1.25},{2.21,.36,1},{2.55,.38,1.45},{3.04,.24,1.25},{4.07,.14,2.5}});
    }
}
struct Chord { int bass; array<int,4> notes; };
const Chord C{36,{52,55,60,64}},F{41,{53,57,60,65}},G{43,{50,55,59,65}},
      Am{45,{52,57,60,64}},Dm{38,{53,57,62,65}},Em{40,{52,55,59,64}},
      D7{38,{54,57,60,62}},Ce{40,{52,55,60,64}};
const array<Chord,64> score={
    C,C, C,C, F,Ce, D7,G,  C,C, C,C, F,Ce, G,C,
    C,C, C,F, F,G, G,C, C,C, C,F, Dm,G, G,C,
    Am,Am, Em,Em, F,F, C,C, Dm,Dm, Am,Am, Dm,Dm, G,G,
    C,C, C,C, F,Ce, D7,G,  C,C, C,C, F,Ce, G,C
};
static void backing(){
    for(int h=0;h<64;h++) {
        auto [root,ch]=score[h]; double t=h*2;
        bool quiet=(h>=32 && h<48), upper=(h>=48);
        double vol=quiet?.77:1.;
        int bass=(h%2 && score[h-1].bass==root)?(root==40||root==45?root-5:root+7):root;
        note(t+.005,bass,vol*.22,0,.43,.011,.78,.18,
            {{1,1,1},{2,.42,1.7},{3,.17,2.1},{4,.105,2.6},{6,.068,4},{7,.022,5}});
        piano(t+.014,ch[0],.055,-.24,.73);
        // Alternate between a plucked offbeat and a broken-chord accompaniment.
        for(int j=0;j<3;j++) {
            double at=quiet?(.53+j*.49):(1.+(j-1)*.016);
            piano(t+at+.007*bipolar(),ch[j+1],vol*(.07+.006*bipolar()),.34-j*.12,quiet?.72:.28);
        }
        if(upper||h<16) piano(t+.53,ch[1],.04,-.5,.33);
        if(!quiet) piano(t+1.535,ch[(h&1)?2:3],.038,-.42,.37);
        if(h>=8) {
            for(int j=1;j<4;j++) for(int side:{-1,1}) {
                note(t+.016*bipolar(),ch[j]+.055*side+.016*bipolar(),
                    upper?.027:.022,side*.63,3.1,.24,.78,.25,
                    {{1,.79,1},{2.001,.31,1.11},{3,.17,1.8},{4,.067,1.22},{5.003,.038,1.5}});
            }
        }
        if(!quiet) {
            sleigh(t+1.005,.019*vol,.32);
            sleigh(t+.53,.009*vol,-.48);
            if(upper || h>=16)sleigh(t+1.53,.010,-.4);
        }
    }
}
static int pitch(char key){
    static string keys="CDEFGABcdefgab";
    static int pitches[]={60,62,64,65,67,69,71,72,74,76,77,79,81,83};
    return pitches[keys.find(key)];
}
static void sing(double from,string part,double gain,bool harmony=false) {
    int step=0;
    for(char ch:part) {
        if(ch==' ')continue;
        int i=step++;
        if(ch=='-')continue;
        double t=from+i*.5+(i%2?.029:0)+.006*bipolar();
        int n=pitch(ch);
        double accent=(i%4==0?1.06:(i%2?.89:.96))+.037*bipolar();
        box(t,n,.246*gain*accent,-.12+.02*bipolar());
        piano(t+.006,n-12,.104*gain*accent,.12,.39);
        if(harmony) {
            int k=n>=76?n-12:n;
            auto voicing=score[int(from/2)+i/4].notes;
            int p=voicing[1];
            for(int x:voicing)if(x<=k-3)p=x;
            piano(t+.008,p,.07,.19,.44);
            if(i%4==0)box(t+.018,n+12,.047,.42);
        }
    }
}
static void compose(){
    backing();
    string chorus="ee e- ee e- eg cd e--- ffff feee edde d-g- "
                  "ee e- ee e- eg cd e--- ffff feee ggfd c---";
    sing(0,chorus,1.);
    sing(32,"G edc G--G GGed cA-- A fed B--g ggfd e--- "
            "G edc G--- G edc A--A A fed gggg agfd c---",1.01);
    sing(64,"a-e- c-ee g-e- B--- a-f- c-d- e-g- e--- "
            "f-d- A-c- e-c- A--- f-e- d-c- d--- G--d",.86);
    for(int h=32;h<48;h++) {
        auto ch=score[h].notes;
        for(int i=0;i<4;i++) box(h*2+i*.5+.03*(i%2),ch[(i+h)%4]+12,.046,.53);
    }
    sing(96,chorus,1.03,true);
    for(int h:{3,15,23,31,47,51,63}) {
        auto ch=score[h].notes;
        for(int i=0;i<4;i++)box(h*2+1.+i*.25,ch[i]+24,.072,.19+i*.15);
    }
}
static void room() {
    vector<Stereo> wet(length);
    // Filtered early reflections, plus a diffuse bank of decaying room modes.
    for(int side=0;side<2;side++) {
        for(auto effect:vector<array<double,3>>{{.042,.13,.22},{.081,.077,.35},{.148,.052,.32},{.377,.05,.27}}) {
            int offset=lround((effect[0]+side*.0064)*hz);
            for(int i=0;i<length;i++)wet[(i+offset)%length][side]+=effect[1]*(buf[i][1-side]+effect[2]*buf[i][side]);
        }
        for(double d:{.0513,.0617,.0791,.0847,.0913,.0977,.1061,.1153}) {
            int delay=lround((d+.0029*side)*hz);
            vector<double> ring(delay);
            double prev=0,fb=pow(.001,d/1.6);
            for(int i=-hz*3;i<length;i++) {
                auto p=buf[(i+length)%length];double &v=ring[(i+hz*3)%delay];
                prev+=.5*(v-prev);
                if(i>=0)wet[i][side]+=.048*prev;
                v=fb*prev+.7*p[side]+.3*p[1-side];
            }
        }
    }
    for(int i=0;i<length;i++)for(int j=0;j<2;j++)buf[i][j]+=wet[i][j];
}
int main(int argc,char **argv){
    if(argc!=2)return 1;
    compose();
    room();
    double peak=0,sum=0;
    for(auto a:buf)for(float v:a)sum+=v*v;
    double scale=.167/sqrt(sum/(length*2));
    FILE *fp=fopen(argv[1],"wb");if(!fp)return 2;
    auto put=[&](int32_t n,int bytes=4){fwrite(&n,1,bytes,fp);};
    fwrite("RIFF",1,4,fp);put(length*4+36);fwrite("WAVEfmt ",1,8,fp);
    put(16);put(1,2);put(2,2);put(hz);put(4*hz);put(4,2);put(16,2);fwrite("data",1,4,fp);put(length*4);
    sum=0;
    for(auto a:buf)for(float v:a) {
        double x=.889*tanh(scale*v/.889);
        peak=max(peak,abs(x));sum+=x*x;put(lround(32767*x),2);
    }
    fclose(fp);
    printf("Peak %.2f dBFS, RMS %.2f dBFS\n",20*log10(peak),10*log10(sum/(length*2.)));
}
