// Original illustration for the celebration sprites. From the project root:
// xcrun clang Tools/Sleigh.m -framework CoreGraphics -framework CoreFoundation -framework ImageIO -o /tmp/sleigh
// /tmp/sleigh Resources/sleigh.rgba /tmp/sleigh.png
// The optional PNG shows the exact two tiles uploaded by the Metal renderer.
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static CGContextRef ctx;
static CGColorSpaceRef rgb;
static const int ink=0x592334, gold=0xfec563, shine=0xfff1aa, cream=0xfff7dc;

static CGFloat channel(int hex,int shift){return ((hex>>shift)&255)/255.;}
static void fill(int c){
    CGContextSetRGBFillColor(ctx,channel(c,16),channel(c,8),channel(c,0),1);
}
static void stroke(int c,double w){
    CGContextSetLineWidth(ctx,w);
    CGContextSetRGBStrokeColor(ctx,channel(c,16),channel(c,8),channel(c,0),1);
}
static void oval(double x,double y,double rx,double ry,int c){
    fill(c);
    CGContextFillEllipseInRect(ctx,CGRectMake(x-rx,y-ry,rx*2,ry*2));
}
static void dot(double x,double y,double r,int c){oval(x,y,r,r,c);}
static void begin(double x,double y,double angle){
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx,x,y);
    CGContextRotateCTM(ctx,angle);
}
static void end(void){CGContextRestoreGState(ctx);}

// A small path vocabulary keeps the hand-drawn curves in artboard coordinates.
static void path(const char *p){
    CGContextBeginPath(ctx);
    while (*p){
        char op=*p++;
        if (op==' ')continue;
        if (op=='Z'){CGContextClosePath(ctx);continue;}
        int n=op=='C'?6:op=='Q'?4:2;
        double a[6];
        for(int i=0;i<n;i++){
            char *next;
            a[i]=strtod(p,&next);
            if(next==p)abort();
            p=next;
        }
        switch(op){
            case 'M':CGContextMoveToPoint(ctx,a[0],a[1]);break;
            case 'L':CGContextAddLineToPoint(ctx,a[0],a[1]);break;
            case 'Q':CGContextAddQuadCurveToPoint(ctx,a[0],a[1],a[2],a[3]);break;
            case 'C':CGContextAddCurveToPoint(ctx,a[0],a[1],a[2],a[3],a[4],a[5]);break;
            default:abort();
        }
    }
}
static void shape(const char *p,int c){path(p);fill(c);CGContextFillPath(ctx);}
static void line(const char *p,int c,double w){path(p);stroke(c,w);CGContextStrokePath(ctx);}
static void wash(const char *p,int top,int bottom,int edge,double width){
    path(p);
    CGRect b=CGContextGetPathBoundingBox(ctx);
    CGFloat colors[]={channel(top,16),channel(top,8),channel(top,0),1,
                      channel(bottom,16),channel(bottom,8),channel(bottom,0),1};
    CGGradientRef g=CGGradientCreateWithColorComponents(rgb,colors,NULL,2);
    CGContextSaveGState(ctx);
    CGContextClip(ctx);
    CGContextDrawLinearGradient(ctx,g,b.origin,CGPointMake(b.origin.x,CGRectGetMaxY(b)),0);
    end();
    CGGradientRelease(g);
    if(width>0)line(p,edge,width);
}
static void sparkle(double x,double y,double s){
    begin(x,y,0);
    CGContextScaleCTM(ctx,s,s);
    shape("M0 -1Q.06 -.09 .83 0Q.06 .08 0 1Q-.06 .08 -.83 0Q-.06 -.09 0 -1",cream);
    end();
}
static void bell(double x,double y,double size){
    begin(x,y,0);
    CGContextScaleCTM(ctx,size,size);
    dot(0,0,1,0x9d4715);
    oval(0,-.14,.94,.87,0xffad23);
    oval(-.13,-.34,.74,.6,0xffdf57);
    oval(-.34,-.56,.34,.23,0xffffca);
    line("M-.96 .09Q-.04 -.22 .93 -.01",0xffec98,.18);
    line("M.14 .3L.21 .95",ink,.13);
    dot(.14,.31,.2,ink);
    end();
}
static void parcel(double x,double y,double a,int light,int dark,int ribbon){
    begin(x,y,a);
    wash("M-21 -12L21 -12L21 32L-21 32Z",light,dark,ink,1.5);
    shape("M-21 -12L21 -12L21 -3L-21 -3Z",dark);
    line("M-23 -10L23 -10",light,9);
    line("M-23 -14L23 -14",cream,1);
    line("M-1 -12L-1 30",ribbon,9);
    line("M-4 -12L-4 30",cream,1);
    const char *bow="M0 -13C-33 -14 -13 -44 0 -13C19 -46 30 -16 0 -13";
    line(bow,dark,6);
    line(bow,ribbon,4);
    line(bow,shine,1);
    dot(0,-14,4,ribbon);
    for(int i=0;i<3;i++){dot(12,i*9+2,1.2,cream);dot(-14,i*9+2,1.2,cream);}
    end();
}
static void santa(void){
    // Raised mitten and rolled cuff.
    wash("M141 109Q183 96 193 72L217 83Q202 137 153 139Z",0xff4638,0x8e102c,ink,2);
    wash("M196 75C185 68 187 58 195 59L201 63C204 39 216 39 222 45Q235 53 214 82Z",
         0x2c977d,0x08404b,ink,2);
    line("M205 55Q211 38 220 49",0x96deaa,2.4);
    wash("M190 78C181 70 191 62 199 66Q223 72 220 84Q216 92 207 87Z",cream,0xeebcb0,ink,1.4);
    line("M161 110Q181 103 191 88",0xff9a63,2.6);
    // Velvet coat.
    wash("M105 90Q138 81 162 96Q184 109 192 164L84 173Q80 104 105 90Z",0xff5632,0x9a0632,ink,2.6);
    line("M165 109Q174 126 177 151",cream,10);
    line("M110 149Q154 156 187 142",0x392034,11);
    line("M167 144L183 140L185 151L169 155Z",gold,3);
    // Flowing white hair, skin, rosy cheeks and cap.
    wash("M112 48Q130 28 155 55L166 87L130 119C115 130 98 122 101 112C80 118 78 94 94 91C83 77 96 68 106 69Z",0xfffde6,0xe1b2a0,ink,1.8);
    oval(144,73,33,30,0xf39b74);
    oval(150,70,26,25,0xffca91);
    dot(139,82,10,0xfa805d);
    dot(139,79,6,0xff9b7f);
    wash("M116 59C100 24 89 45 66 52Q88 8 132 17Q157 19 170 48Z",0xff503e,0xa90127,ink,2);
    shape("M69 49Q98 26 116 46L124 29Q110 50 112 57Z",0x980929);
    line("M88 30Q118 10 145 27",0xff9775,3);
    wash("M105 59C96 50 112 39 125 41Q148 34 165 42C179 41 183 57 172 61Q149 54 129 62Q111 71 105 59Z",
         0xfffef0,0xf3d1b5,ink,1.5);
    line("M113 52Q136 41 166 48",0xffffff,6);
    dot(65,52,13,0xe6b9ac);dot(65,49,11.7,cream);dot(61,46,6,0xffffff);
    dot(114,77,11,cream);dot(119,83,8,0xf6a06c);dot(120,84,4,0xca5e52);
    // Beard, smiling mouth and eyebrows.
    wash("M126 78Q141 97 168 85Q190 92 180 109Q182 130 154 133Q124 145 105 113Q119 117 115 108C97 96 111 87 118 91Q121 88 126 78Z",
         0xfffdf0,0xf4c7ad,ink,1.2);
    shape("M112 99C112 92 120 97 125 86Q132 99 174 93C182 109 167 128 155 120Q145 135 127 122Q139 126 140 115Q121 116 112 99",cream);
    oval(159,99,11,10,0x742132);
    oval(159,104,6,3.8,0xff675d);
    line("M139 74Q143 66 149 72M166 70Q169 64 173 70",ink,2.8);
    line("M135 68Q140 62 148 64M164 62Q171 59 174 64",cream,4.2);
    line("M133 78Q143 89 153 77L164 76Q172 83 177 76",0x914a24,1.3);
    line("M135 79Q145 88 152 77M165 76Q172 82 176 76",shine,1.4);
    wash("M159 84C146 81 143 101 131 91Q136 108 158 96Q173 103 184 88Q171 94 159 84Z",0xfffef4,0xffebd0,0xe5b092,1);
    oval(160,82,10.4,7.8,0xc85444);oval(160,80,10,7.3,0xff8560);oval(157,77,4,2.2,0xffd5a7);
    // Foreground arm holds a loop of gold reins.
    const char *rein="M187 122C222 124 217 95 245 103M193 125Q223 132 245 112";
    line(rein,ink,4);line(rein,gold,2);
    wash("M164 127C167 116 186 110 193 115Q196 118 192 121Q201 127 193 135Q186 141 168 140Z",0x218574,0x063348,ink,1.8);
    line("M186 121L191 120",0x073a42,2.5);
    wash("M109 104C133 102 124 130 158 121L169 144C132 159 89 146 97 119Q99 111 109 104",0xff5233,0xa2002d,ink,1.9);
    line("M107 111Q117 105 127 121",0xff9971,3);
    wash("M153 127C148 117 161 111 167 116Q175 126 177 139C175 147 162 152 158 142Z",cream,0xe6c0ad,ink,1.3);
    bell(135,135,4.4);
}
static void sleigh(void){
    // Polished runners, rear upholstery, parcels.
    const char *runners="M27 213L190 213Q214 212 228 191M17 222Q24 229 43 229L187 229C233 229 254 189 237 181Q224 174 221 187Q220 196 228 193M75 192Q72 216 51 227M94 195Q95 224 122 228M153 193Q153 214 140 226M169 193Q169 219 193 227";
    line(runners,ink,9);line(runners,0xe7932c,6.8);line(runners,shine,2.4);
    wash("M16 105C54 80 89 94 90 111Q132 147 223 124L178 181L38 163Z",0xbf1532,0x520e28,gold,3);
    parcel(43,92,-.27,0x38b48c,0x06565d,0xffc333);
    parcel(79,91,.22,0xff8251,0xb0193b,0xffd664);
    parcel(82,116,-.1,0x47bad1,0x26457e,0xffc76d);
    santa();
    const char *side="M17 109C42 107 76 116 110 140C149 167 193 150 214 131C227 119 240 130 228 143Q218 149 211 174Q206 194 175 198L75 198Q39 198 34 167Q32 122 17 109Z";
    wash(side,0xf9383d,0x710828,ink,7);line(side,gold,4.3);
    shape("M42 133Q112 142 132 185Q70 184 53 172Q43 164 42 133",0xbf1633);
    line("M25 112C69 112 106 149 135 155Q178 166 217 132",shine,2.5);
    line("M43 136Q44 177 61 182Q77 191 162 188Q194 188 203 166",0xea892e,2);
    const char *rail="M20 113C14 121 5 108 14 102Q22 96 31 107C66 102 102 141 132 149Q177 162 215 129C239 111 245 146 226 144Q217 144 222 136";
    line(rail,ink,8);line(rail,0xe99b29,6);line(rail,shine,2);
    line("M111 164C132 164 127 187 153 179C169 171 153 165 148 172Q145 177 151 177M158 177C178 178 185 157 194 166Q198 171 192 171",gold,2.5);
    for(int i=0;i<6;i++){
        begin(84,160,M_PI*i/3.);
        line("M0 0L0 -21M-6 -17L0 -10L6 -17",shine,2.6);
        end();
    }
    bell(84,160,5);bell(212,154,6);
    sparkle(225,128,9);sparkle(40,111,5);sparkle(154,193,8);sparkle(201,225,6);
}

static void deer(void){
    const int dark=0x511f27, caramel=0xdc7636;
    // Distant pair of legs fold under the body, with dark hooves.
    wash("M64 147L91 155Q88 180 69 193L91 215L81 226Q51 201 49 192L58 164Z",0x913821,0x733025,dark,2.5);
    shape("M78 209L92 213L100 223Q96 231 83 229L75 221Z",dark);
    line("M76 220L86 210",gold,4);
    wash("M122 144L148 139Q160 168 186 169Q205 178 207 201L192 204Q186 184 174 185Q127 176 122 144Z",0x974224,0x803022,dark,2.4);
    shape("M190 197L206 193L218 208Q210 216 202 215Z",dark);
    line("M193 198L206 195",gold,4);

    // Tail, hindquarters and back leg stretched in flight.
    wash("M55 138Q28 141 18 105Q28 111 43 111Q63 113 67 134Z",cream,0xf09747,dark,2);
    shape("M56 133Q39 129 31 117Q53 114 61 129Z",caramel);
    const char *body="M21 182Q38 172 40 144Q43 121 67 121C101 115 126 127 147 101Q158 89 163 66L192 85Q187 113 173 126Q168 161 136 164Q99 162 80 173Q60 189 17 197Z";
    wash(body,0xffc675,0xa34624,dark,2.5);
    shape("M78 162Q100 155 115 151Q149 145 156 103L168 81L190 88Q179 118 181 124L173 122Q177 144 166 149L165 143Q157 170 124 161Q92 161 76 174Z",0xffcf89);
    shape("M151 150Q163 128 160 119Q173 102 174 90L189 89L182 116L178 113Q179 123 171 136L171 129Q165 146 151 150",cream);
    wash("M28 180Q49 162 55 141C62 119 109 137 86 160Q63 186 22 195Z",0xe6893b,0x9c3d22,0,0);
    line("M29 176Q48 163 49 141Q53 124 73 124Q97 121 111 120",0xffcd73,3.3);
    shape("M22 178L35 194L16 203Q7 200 8 188Z",dark);
    line("M23 178L31 193",shine,4);
    shape("M14 187L20 183L23 191Z",0xad5a45);
    // Foreleg.
    wash("M134 148C139 134 169 133 181 130Q215 115 227 137L240 152L228 162Q219 145 206 144Q184 155 149 161Z",0xf69446,0xb44824,dark,2.4);
    line("M164 138Q178 137 196 130Q212 125 221 134",0xffca70,3.5);
    shape("M225 153L239 144L250 162Q246 171 234 170Z",dark);
    line("M228 154L239 146",shine,4);
    line("M242 154L246 161",0xae6447,2);
    // Saddle belt, spots and the collar.
    for(int i=0;i<7;i++){
        oval(61+i*6,131+(i%2)*6+sin(i*2)*2,2.8,2,0xffe093);
    }
    const char *strap="M126 114Q105 132 110 163";
    line(strap,dark,15);line(strap,0xcb172d,11);line(strap,gold,2);
    bell(112,143,8);
    line("M155 87Q165 109 185 110",dark,20);
    line("M155 87Q165 109 185 110",0xe9222a,16);
    line("M150 93Q162 114 183 117",shine,3);
    line("M159 82Q166 101 187 103",gold,3);
    bell(155,110,7.2);bell(177,123,10);
    // Each tine curls out from a tapered golden branch.
    const char *rack="M182 69Q140 63 122 40Q115 31 117 16M137 53Q105 55 97 36M116 47Q102 35 101 24M147 55Q131 34 139 13M135 25Q126 19 126 11M169 62Q151 47 154 26M157 42Q169 31 166 17M188 62Q215 45 218 22M207 46Q234 42 235 27M196 53Q185 26 198 11M193 35Q181 29 182 17";
    line(rack,dark,8.2);line(rack,0xd98432,6);line(rack,shine,2.6);
    // Ears and head.
    wash("M188 62Q201 44 232 49Q216 73 199 71Z",0xffc677,0xb95627,dark,2);
    wash("M170 75Q146 86 125 60Q149 51 174 62Z",0xffc16b,0xb85c2b,dark,2);
    shape("M164 69Q151 79 135 63Q154 60 164 69",0x8b3428);
    line("M144 65Q152 65 157 69",0xf58268,3.3);
    wash("M162 79C156 54 186 40 206 54Q217 61 223 69Q240 72 239 85Q236 100 213 104Q167 112 162 79Z",0xfda14d,0xac4828,dark,2.6);
    shape("M171 64Q158 55 166 42L172 49Q173 38 181 35Q179 44 189 49L195 45L194 55Z",caramel);
    line("M172 58Q167 53 168 50M180 53Q176 47 178 43",0xffcf73,3);
    shape("M205 82Q208 70 221 68Q239 71 238 86Q234 101 209 103Q180 108 172 86Q196 100 205 82",cream);
    line("M203 89Q210 99 222 89",dark,2.3);
    oval(190,74,10,12,cream);oval(192,74,8.6,11,dark);oval(193,73,6.9,9.2,0x30162a);
    dot(195,69,3.5,0xffffff);dot(189,77,1.8,0xffd69a);
    line("M178 61Q182 55 189 58",dark,2.2);
    oval(178,85,7.5,4.8,0xff8262);
    dot(173,84,1.2,cream);dot(178,86,1.2,cream);dot(182,84,1.2,cream);
    dot(235,73,14,0x841030);dot(235,71,12.6,0xf4092e);
    oval(235,68,10.5,8.2,0xff382b);oval(239,65,5.2,3,0xffdacb);
    sparkle(237,66,8);sparkle(171,117,6);sparkle(137,29,6);sparkle(110,140,4);
}

int main(int argc,char**argv){
    if(argc<2||argc>3)return 1;
    rgb=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGBitmapInfo format=kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big;
    const int w=512,h=256,aa=3;
    ctx=CGBitmapContextCreate(NULL,w*aa,h*aa,8,w*aa*4,rgb,format);
    if(!ctx)return 2;
    CGContextTranslateCTM(ctx,0,h*aa);
    CGContextScaleCTM(ctx,aa,-(double)aa);
    CGContextSetLineCap(ctx,kCGLineCapRound);
    CGContextSetLineJoin(ctx,kCGLineJoinRound);
    sleigh();
    CGContextTranslateCTM(ctx,256,0);
    deer();
    CGImageRef high=CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    ctx=CGBitmapContextCreate(NULL,w,h,8,w*4,rgb,format);
    CGContextSetInterpolationQuality(ctx,kCGInterpolationHigh);
    CGContextDrawImage(ctx,CGRectMake(0,0,w,h),high);
    CGImageRelease(high);
    const uint8_t *bytes=CGBitmapContextGetData(ctx);
    for(int y=0;y<h;y++)for(int x=0;x<w;x++){
        if((x%256<5 || x%256>=251 || y<5 || y>=251) && bytes[4*(x+w*y)+3]){
            fprintf(stderr,"Sprite exceeds padding at %d,%d\n",x,y);
            return 3;
        }
    }
    FILE *file=fopen(argv[1],"wb");
    if(!file||fwrite(bytes,w*4,h,file)!=(size_t)h||fclose(file)!=0)return 4;
    if(argc==3){
        CFURLRef url=CFURLCreateFromFileSystemRepresentation(NULL,(const UInt8 *)argv[2],strlen(argv[2]),false);
        CGImageDestinationRef dst=CGImageDestinationCreateWithURL(url,CFSTR("public.png"),1,NULL);
        if(!dst)return 5;
        CGImageRef image=CGBitmapContextCreateImage(ctx);
        CGImageDestinationAddImage(dst,image,NULL);
        if(!CGImageDestinationFinalize(dst))return 6;
        CGImageRelease(image); CFRelease(dst); CFRelease(url);
    }
    CGContextRelease(ctx);
    CGColorSpaceRelease(rgb);
    return 0;
}
