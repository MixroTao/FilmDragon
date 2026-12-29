/// Compiled by the system's Metal runtime. Buffers are shared with Core Image and
/// Image I/O. All math is float32, with half precision only at image boundaries.
enum Shaders {
    static let source = #"""
    #include <metal_stdlib>
    using namespace metal;

    constant float white = 203.f;
    constant float upper = 10000.f / 203.f;
    constant float offset = 1.f / 1024.f;
    inline float mx(float3 x) { return max(max(x.r,x.g),x.b); }
    // Project extreme camera colors toward the neutral axis at constant Y.
    // A smooth knee leaves ordinary colors unchanged. Unlike per-channel
    // clamping it keeps the hue direction and a gradient beyond the boundary.
    inline float3 fitChroma(float3 rgb, float y, float knee) {
        if (y<=0.f) return 0.f;
        float distance=y+mx(-rgb);
        float start=knee*y;
        if (distance<=start) return rgb;
        float room=y-start;
        float excess=distance-start;
        float mapped=start+room*excess/(room+excess);
        return y+(rgb-y)*(mapped/distance);
    }
    // Narrow-band LEDs can give negative R and G after camera conversion.
    // Y may even cross zero while B is still rising. Estimate a lower bound
    // from B with a smooth join, before metering, film balance or fitChroma.
    inline float3 recoverBlue(float3 rgb) {
        float b=rgb.b;
        if (b<=.03f || b<=max(rgb.r,rgb.g)) return rgb;
        float y=dot(rgb,float3(.26270021f,.67799807f,.05930172f));
        float delta=.105f*b-y;
        float radius=.095f*b;
        if (delta<=-radius) return rgb;
        float shoulder=max(radius-abs(delta),0.f);
        float lift=max(delta,0.f)+shoulder*shoulder/(4.f*radius);
        return rgb+lift*smoothstep(.03f,.40f,b)*smoothstep(.0f,.5f,1.f-max(rgb.r,rgb.g)/b);
    }
    inline float3 cameraColor(float3 rgb) {
        float y=dot(rgb,float3(.26270021f,.67799807f,.05930172f));
        float3 c=fitChroma(rgb,y,.78f);
        // The lower gamut boundary alone puts no useful limit on B/Y.
        // Roll off only the excess chroma about the same neutral axis.
        float distance=c.b-y;
        float start=1.5f*y+.18f;
        if (y<=0.f || distance<=start) return c;
        float excess=distance-start;
        float room=1.2f*y+.18f;
        float scale=(start+room*excess/(room+excess))/distance;
        float blue=smoothstep(.0f,.5f,1.f-max(c.r,c.g)/c.b);
        return y+(c-y)*mix(1.f,scale,blue);
    }
    // ITU-R BT.2100-3 Table 4. Input is exposure-adjusted scene light,
    // output is linear display light relative to 203 nit. No PQ coding here.
    inline float3 referenceOOTF(float3 scene, float sceneWhite) {
        float3 e=saturate(cameraColor(scene)*sceneWhite);
        float3 v=select(267.84f*e,1.099f*pow(59.5208f*e,float3(.45f))-.099f,e>.0003024f);
        return (100.f/white)*pow(v,float3(2.4f));
    }
    inline float3 pq(float3 v) {
        float3 p = pow(saturate(v / upper),float3(2610.f/16384.f));
        return pow((0.8359375f+18.8515625f*p)/(1.f+18.6875f*p),float3(78.84375f));
    }
    inline float3 fromPQ(float3 v) {
        float3 p = pow(saturate(v),float3(1.f/78.84375f));
        return upper*pow(max(p-0.8359375f,0.f)/(18.8515625f-18.6875f*p),float3(16384.f/2610.f));
    }
    inline float3 cube(device const float3* lut, int n, float3 v) {
        float3 p = saturate(v) * float(n-1);
        int3 b = min(int3(p),int3(n-2));
        int i = b.x + n*(b.y+n*b.z);
        float3 f = p-float3(b);
        int3 s = int3(1,n,n*n);
        if (f.x<f.y) { f.xy=f.yx; s.xy=s.yx; }
        if (f.y<f.z) { f.yz=f.zy; s.yz=s.zy; }
        if (f.x<f.y) { f.xy=f.yx; s.xy=s.yx; }
        return lut[i]*(1-f.x)+lut[i+s.x]*(f.x-f.y)+lut[i+s.x+s.y]*(f.y-f.z)+lut[i+1+n+n*n]*f.z;
    }
    inline float3 inP3(float3 v, bool compress, float3 slope) {
        if (!compress) {
            return float3(dot(v,float3(1.34357825,-0.28217967,-0.06139858)),
                          dot(v,float3(-0.06529745,1.07578792,-0.01049046)),
                          dot(v,float3(0.00282179,-0.01959849,1.01677671)));
        }
        float3 a = float3(dot(v,float3(0.97489498,0.01959911,0.00550591)),
                          dot(v,float3(0.00217956,0.99553547,0.00228497)),
                          dot(v,float3(0.00479724,0.02453202,0.97067074)));
        float ac = mx(a);
        if (ac<=0.f) return 0.f;
        float3 d = max((ac-a)/ac - float3(0.815f,0.803f,0.880f),0.f);
        float3 factor = pow(1.f+pow(d/slope,float3(1.2f)),float3(1.f/1.2f));
        a += ac*(d-d/factor);
        float3 color=float3(dot(a,float3(1.37921413,-0.30886414,-0.07034998)),
                      dot(a,float3(-0.06933486,1.08229675,-0.01296189)),
                      dot(a,float3(-0.00215901,-0.04545932,1.04761833)));
        // Keep in sync with ColorMath.displayChroma for the 97³ table.
        float y=dot(color,float3(.22897456f,.69173852f,.07928691f));
        if (y<=0.f) return 0.f;
        color=fitChroma(color,y,.90f);
        float saturation=1.f+mx(-color)/mx(color);
        float weight=.46f*smoothstep(.35f,.90f,saturation)*y/(y+.5f);
        return mix(color,float3(y),weight);
    }
    inline float3 makeSDR(float3 hdr, float4 tm, float4 flags) {
        float high = mx(hdr);
        if (high<=0) return 0.f;
        float v = high * white / tm.x;
        float h = 10000.f / tm.x;
        float y = v*(1.f + v/(h*h))/(1.f+v);
        if (tm.w == 1) y = min(1.f,v);
        if (tm.w == 2) y = tm.y*v/(1.f+tm.z*high*(white/100.f));
        if (flags.w != 0) y = min(y,1.f);
        float3 s = saturate(hdr*(y/high));
        if (flags.z != 0) s = float3(dot(s,float3(0.2126,0.7152,0.0722)));
        return pow(s,float3(1.f/2.2f));
    }
    inline float4 mitchell(float t) {
        float4 x=abs(t-float4(-1.f,0.f,1.f,2.f));
        return select(((-7.f*x+36.f)*x-60.f)*x+32.f,(21.f*x-36.f)*x*x+16.f,x<1.f)/18.f;
    }
    inline int mirror(int i) { return i<0 ? -i : (i>191 ? 382-i:i); }
    inline float3 exposeFilm(device const float3* sensor, float3 xyz) {
        float b=xyz.x+xyz.y+xyz.z;
        if (b<=1e-10f) return float3(0.f);
        float2 xy=xyz.xy/b;
        float a=1.f-xy.x;
        float2 uv=191.f*saturate(float2(a*a,xy.y/max(a,1e-10f)));
        int2 cell=int2(uv);
        float4 wx=mitchell(fract(uv.x)), wy=mitchell(fract(uv.y));
        float3 raw=0.f;
        for(int x=0;x<4;x++) {
            float3 row=0.f;
            int start=mirror(cell.x+x-1)*192;
            for(int y=0;y<4;y++) row+=sensor[start+mirror(cell.y+y-1)]*wy[y];
            raw+=row*wx[x];
        }
        return raw*b;
    }
    inline float3 density(device const float3* curves,float3 index) {
        float3 k=clamp(index,0.f,255.f);
        int3 j=min(int3(k),int3(254));
        float3 d;
        for(int c=0;c<3;c++) d[c]=mix(curves[j[c]][c],curves[j[c]+1][c],k[c]-float(j[c]));
        return d;
    }
    constant float cidX[11]={-.19f,.01f,.028f,.054f,.095f,.145f,.22f,.3f,.4f,.5f,.6f};
    constant float logY[11]={-6.f,-2.721718645f,-2.521718645f,-2.321718645f,-2.121718645f,-1.921718645f,
                              -1.721718645f,-1.521718645f,-1.321718645f,-1.121718645f,-.926545677f};
    inline float exposureFromDensity(float d) {
        if(d>=0.6f) return .18f*pow(10.f,(d-.7f)/.55f);
        int j=1;
        while(j<10 && cidX[j]<d) j++;
        float f=(d-cidX[j-1])/(cidX[j]-cidX[j-1]);
        return pow(10.f,mix(logY[j-1],logY[j],f));
    }
    inline float3 unbuildADX(float3 apd,bool strict) {
        float3 code=apd*float3(1.f,.92f,.95f)*500.f+95.f;
        if(strict) code=clamp(floor(code+.5f),0.f,1023.f);
        float3 d=(code-95.f)/500.f;
        float3 e=float3(exposureFromDensity(dot(d,float3(.75573,.22197,.02230))),
                        exposureFromDensity(dot(d,float3(.05901,.96928,-.02829))),
                        exposureFromDensity(dot(d,float3(.16134,.07406,.76460))));
        return float3(dot(e,float3(.72286,.12630,.15084)),dot(e,float3(.11923,.76418,.11659)),
                      dot(e,float3(.01427,.08213,.90359)));
    }
    // Meter scene-linear BT.2020 after global EV. Interpolate the three
    // offsets in stops, with half-stop rounded ends at gray and ±5 EV.
    inline float3 adjustedScene(float3 raw, constant float4* p) {
        float3 scene=recoverBlue(raw*p[0].x);
        float4 tones=p[14];
        if(tones.w==0.f) return scene;
        float y=dot(scene,float3(.26270021f,.67799807f,.05930172f));
        float ev=log2(max(y,1e-10f)/.184f);
        float t=min(abs(ev),5.f);
        // Max slope 1/4.5 prevents reversals even at opposite ±2 EV limits.
        float weight=(t<.5f ? t*t : (t>4.5f ? 4.5f-(5.f-t)*(5.f-t) : t-.25f))/4.5f;
        float offset=mix(tones.y,ev<0.f ? tones.x:tones.z,weight);
        return scene*exp2(offset);
    }
    inline float3 sceneExposure(float3 rgb, constant float4* p, device const float3* sensor) {
        if (p[12].z!=0.f) {
            float y=dot(rgb,float3(.26270021f,.67799807f,.05930172f));
            return float3(max(0.f,y));
        }
        // Condition the camera signal before CAT16 and the spectral lookup.
        // This runs in the same place with or without halation and grain.
        rgb=cameraColor(rgb);
        // Deep in the film shoulder a clipped channel can produce a false
        // colored rim. Fade the chroma of extreme lights before upsampling.
        float y=dot(rgb,float3(.26270021f,.67799807f,.05930172f));
        float v=max(0.f,y-2.f);
        rgb=mix(rgb,float3(y),.8f*v*v/(v*v+36.f));
        float3 xyz=float3(dot(p[1].xyz,rgb),dot(p[2].xyz,rgb),dot(p[3].xyz,rgb));
        return exposeFilm(sensor,xyz);
    }
    inline float3 formDyes(float3 exposure, constant float4* p, device const float3* curves) {
        if (p[12].z!=0.f) {
            // Silver Push: one log exposure to printing-density response.
            // Smoothly join a steep straight section to the toe and shoulder.
            float d=.805f+.80f*log10(max(exposure.x,1e-10f)/.184f);
            if (d<.48f) d=.48f*exp((d-.48f)/.48f);
            if (d>1.05f) d=1.05f+1.2f*(1.f-exp((1.05f-d)/1.2f));
            return float3(d);
        }
        float3 idx=(log10(max(exposure,1e-10f))-p[0].z)*p[0].w;
        float3 first=density(curves,idx);
        float3 silver=p[10].x!=0 ? first:1.f-first;
        float3 inhibit=float3(dot(p[7].xyz,silver),dot(p[8].xyz,silver),dot(p[9].xyz,silver));
        return density(curves+256,idx-inhibit*p[0].w);
    }
    // Index the per-stock neutral ramp using the exposed scene. Grain and
    // colored halation must not drive the white balance of a pixel.
    inline float3 filmBalance(float3 scene, float3 range, device const float3* gains) {
        if (range.z==0.f) return float3(1.f);
        float y=dot(scene,float3(.26270021f,.67799807f,.05930172f));
        float t=clamp((log10(max(y,1e-10f)/.184f)-range.x)*range.y,0.f,range.z-1.f);
        int j=min(int(t),int(range.z)-2);
        return mix(gains[j],gains[j+1],t-float(j));
    }
    inline float4 cubicWeights(float t) {
        float t2=t*t, t3=t2*t;
        return float4(-.5f*t+t2-.5f*t3, 1.f-2.5f*t2+1.5f*t3,
                      .5f*t+2.f*t2-1.5f*t3, .5f*(t3-t2));
    }

    // One inverse warp in linear camera light. Restrict cubic overshoot
    // to the local range, preserving negative values and HDR headroom.
    inline float3 lensSample(device const half4* src, int2 size, float2 xy) {
        int2 origin=int2(floor(xy));
        float2 t=fract(xy);
        float4 wx=cubicWeights(t.x), wy=cubicWeights(t.y);
        float3 value=0.f, low=65504.f, high=-65504.f;
        for(int y=0;y<4;y++) {
            int j=clamp(origin.y+y-1,0,size.y-1)*size.x;
            float3 row=0.f;
            for(int x=0;x<4;x++) {
                int k=j+clamp(origin.x+x-1,0,size.x-1);
                float3 sample=float3(src[k].rgb);
                row+=wx[x]*sample;
                if((x==1 || x==2) && (y==1 || y==2)) {
                    low=min(low,sample);
                    high=max(high,sample);
                }
            }
            value+=wy[y]*row;
        }
        return clamp(value,low,high);
    }

    inline float4 lensLookup(constant float4* p, float radius) {
        float u=min(radius*p[3].x,1.f)*p[3].y;
        uint j=min(uint(u),uint(p[3].y)-1);
        return mix(p[4+j],p[5+j],u-float(j));
    }

    kernel void lensCorrection(device const half4* src [[buffer(0)]],
                               device half4* dst [[buffer(1)]],
                               constant float4* p [[buffer(2)]],
                               uint i [[thread_position_in_grid]]) {
        int2 size=int2(p[0].xy);
        float2 center=(p[0].xy-1.f)*.5f;
        float2 pos=float2(i%uint(size.x),i/uint(size.x))-center;
        float3 color;
        if(p[3].z>0.f) {
            pos*=lensLookup(p,length(pos)).x;
            color=lensSample(src,size,center+pos);
        } else if(p[0].w>0.f) {
            pos*=p[0].z;
            float r=length(pos)*p[0].w;
            float4 k=p[1];
            pos*=((k.x*r+k.y)*r+k.z)*r+k.w;
            color=lensSample(src,size,center+pos);
        } else color=float3(src[i].rgb);
        // Shading is a property of the ray at its source position.
        float4 v=p[2];
        float r2=dot(pos,pos)*v.w*v.w;
        float transmission=clamp(1.f+r2*(v.x+r2*(v.y+r2*v.z)),.25f,1.f);
        // Reduce only the measured excess in the native peripheral lift.
        // Keep its reciprocal for the pre-correction clipping test below.
        if(p[3].w>0.f) transmission=lensLookup(p,length(pos)).y;
        // The spare component of the opaque RAW holds inverse gain (normally 1).
        // Shading correction must not count as additional sensor exposure.
        dst[i]=half4(half3(clamp(color/transmission,-65504.f,65504.f)),half(transmission));
    }

    // Estimate support for a blown white core on a coarse grid. Work in
    // sensor-relative units, before preview matching or the user's EV gain.
    kernel void highlightSupport(device const half4* raw [[buffer(0)]],
                                 device float* grid [[buffer(1)]],
                                 constant uint4& d [[buffer(2)]],
                                 constant float& scale [[buffer(3)]],
                                 uint i [[thread_position_in_grid]]) {
        int2 center=int2(i%d.z,i/d.z)*int(d.w);
        float mass=0.f;
        for(int y=-16;y<=16;y++) {
            for(int x=-16;x<=16;x++) {
                int2 q=center+int2(x,y)*int(d.w/2);
                float r2=float(x*x+y*y)/256.f;
                if(r2>=1.f || any(q<0) || any(q>=int2(d.xy))) continue;
                float4 sample=float4(raw[q.y*d.x+q.x]);
                float3 c=sample.rgb*(scale*sample.w);
                float low=-mx(-c);
                if(low<=.85f) continue;
                float whiteCore=smoothstep(.85f,1.08f,low)*smoothstep(.6f,.85f,low/mx(c));
                mass+=whiteCore*(1.f-smoothstep(0.f,1.f,r2));
            }
        }
        grid[i]=mass;
    }
    inline float3 recoverLight(float3 rgb, uint i, float4 d, device const float* grid) {
        float mean=dot(rgb,float3(1.f/3.f));
        float relative=mean*d.w;
        if(relative<=.34f) return rgb;
        uint w=uint(d.x), stride=uint(d.y);
        float2 p=float2(i%w,i/w)/d.z;
        uint2 cell=uint2(p);
        uint j=cell.y*stride+cell.x;
        float2 f=fract(p);
        float nearCore=mix(mix(grid[j],grid[j+1],f.x),
                           mix(grid[j+stride],grid[j+stride+1],f.x),f.y);
        // A clipped channel can cause the raw decoder to reverse hue and
        // luminance. Fall back to the channel mean as color becomes unreliable.
        float lo=-mx(-rgb), hi=mx(rgb), middle=3.f*mean-hi-lo;
        float balance=smoothstep(.03f,.18f,lo/hi)*smoothstep(.25f,.60f,middle/hi);
        float y=dot(rgb,float3(.26270021f,.67799807f,.05930172f));
        if(y<=0.f) return rgb;
        float confidence=1.f-smoothstep(.19f,.32f,abs(mean-y)/y);
        float fade=smoothstep(4.f,22.f,nearCore)*smoothstep(.34f,1.10f,relative)*balance*confidence;
        // Do not increase the brightness of a blue or magenta light. Retain
        // some of the measured luma when a channel clips before the others.
        float neutral=mix(y,min(y,mean),.75f);
        return mix(rgb,float3(neutral),fade);
    }
    kernel void develop(device const half4* input [[buffer(0)]],
                        device half4* hdr [[buffer(1)]],
                        device uchar4* base [[buffer(2)]],
                        device const float3* curves [[buffer(3)]],
                        device const float3* scan [[buffer(4)]],
                        device const float3* gamut [[buffer(5)]],
                        device const float3* sdr [[buffer(6)]],
                        constant float4* p [[buffer(7)]],
                        device const float3* sensor [[buffer(8)]],
                        device const float3* odt [[buffer(9)]],
                        device const half4* dyes [[buffer(10)]],
                        device const float3* gains [[buffer(11)]],
                        device const float* highlights [[buffer(12)]], uint i [[thread_position_in_grid]]) {
        float3 raw=float3(input[i].rgb);
        if(p[13].w>0.f) {
            float4 support=p[13];
            support.w*=float(input[i].w);
            raw=recoverLight(raw,i,support,highlights);
        }
        float3 scene=adjustedScene(raw,p);
        bool outputPQ = p[0].y != 0 && p[10].x != 0 && p[10].z != 0;
        if (p[0].y != 0) {
            float3 d=p[12].x!=0 ? float3(dyes[i].rgb) : formDyes(sceneExposure(scene,p,sensor),p,curves);
            bool silver=p[12].z!=0.f;
            float3 measured=silver ? d:cube(scan,49,d);
            float3 balance=filmBalance(scene,p[11].xyz,gains);
            if(p[10].x!=0) {
                float3 ap0;
                if (silver) {
                    // Neutral-axis ADX10. No three-dye scan or channel offsets.
                    float code=measured.x*500.f+95.f;
                    if (p[10].y!=0.f) code=clamp(floor(code+.5f),0.f,1023.f);
                    ap0=float3(exposureFromDensity((code-95.f)/500.f));
                } else ap0=unbuildADX(measured,p[10].y!=0)*balance;
                if(p[10].z!=0) scene=cube(odt,65,log2(1.f+ap0*1024.f)/18.f);
                else scene=float3(dot(ap0,float3(1.49040952,-.26617092,-.22423860)),
                                  dot(ap0,float3(-.08016750,1.18216712,-.10199962)),
                                  dot(ap0,float3(.00322763,-.03477648,1.03154884)));
                if (silver) scene=scene.ggg;
            } else scene=measured*balance*p[10].w;
        } else if (p[11].w>0.f) scene=referenceOOTF(scene,p[11].w);
        float4 flags = p[5];
        float3 color, p3code;
        if (flags.x!=0) {
            // ACES 2 already produced Rec.2100 PQ. Use that signal directly
            // as the address of the BT.2020 -> P3 table.
            p3code = cube(gamut,97,outputPQ ? scene : pq(scene));
            color = fromPQ(p3code);
        } else {
            float3 v = outputPQ ? fromPQ(scene) : clamp(scene,0.f,upper);
            color = clamp(inP3(v,flags.y!=0,p[6].xyz),0.f,upper);
        }
        hdr[i] = half4(half3(color),1.h);
        if (p[6].w!=0) return; // Filter or resize the linear HDR master before branching.
        float3 encoded=flags.x!=0 ? cube(sdr,65,p3code) : makeSDR(color,p[4],flags);
        base[i] = uchar4(uchar3(saturate(encoded)*255.f+0.5f),255);
    }

    kernel void finishMaster(device half4* hdr [[buffer(0)]],
                             device uchar4* base [[buffer(1)]],
                             device const float3* sdr [[buffer(2)]],
                             constant float4& tm [[buffer(3)]],
                             constant float4& flags [[buffer(4)]],
                             uint i [[thread_position_in_grid]]) {
        // A Lanczos kernel can overshoot near edges. Only enforce the signal
        // bounds here. Values above SDR white remain in the HDR master.
        float3 color=clamp(float3(hdr[i].rgb),0.f,upper);
        hdr[i]=half4(half3(color),1.h);
        float3 encoded=flags.x!=0 ? cube(sdr,65,pq(color)) : makeSDR(color,tm,flags);
        base[i]=uchar4(uchar3(saturate(encoded)*255.f+0.5f),255);
    }

    // Average both intents in linear light before taking a logarithmic ratio.
    // Normalized tile bounds ensure the last row/column of odd-size files contributes.
    kernel void ratios(device const half4* hdr [[buffer(0)]],
                       device const uchar4* sdr [[buffer(1)]],
                       device half4* logs [[buffer(2)]],
                       constant uint4& dims [[buffer(3)]],
                       constant uint& mono [[buffer(4)]],
                       uint i [[thread_position_in_grid]]) {
        uint2 k = uint2(i%dims.z,i/dims.z);
        uint2 begin = (k*dims.xy)/dims.zw, end = ((k+1)*dims.xy)/dims.zw;
        float3 full=0.f, base=0.f;
        for(uint y=begin.y;y<end.y;y++) {
            for(uint x=begin.x;x<end.x;x++) {
                uint pos=y*dims.x+x;
                full+=float3(hdr[pos].rgb);
                base+=pow(float3(sdr[pos].rgb)/255.f,float3(2.2f));
            }
        }
        float n=float((end.x-begin.x)*(end.y-begin.y));
        full/=n; base/=n;
        if (mono!=0) {
            float3 yP3=float3(.22897456f,.69173852f,.07928691f);
            full=float3(dot(full,yP3)); base=float3(dot(base,yP3));
        }
        float3 logGain=clamp(log2((full+offset)/(base+offset)),-14.3f,15.6f);
        logs[i]=half4(half3(logGain),half(logGain.x));
    }

    kernel void extrema(device const half4* logs [[buffer(0)]],
                        device float2* result [[buffer(1)]],
                        constant uint& count [[buffer(2)]],uint k [[thread_position_in_grid]]) {
        float low=16.f, high=-16.f;
        for(uint i=0;i<256;i++) {
            uint index=k+i*((count+255)/256);
            if(index>=count) break;
            float3 v=float3(logs[index].rgb);
            low=min(low,-mx(-v)); high=max(high,mx(v));
        }
        result[k]=float2(low,high);
    }
    kernel void packMap(device const half4* logs [[buffer(0)]],
                        device uchar* dst [[buffer(1)]],
                        constant float4& p [[buffer(2)]], uint i [[thread_position_in_grid]]) {
        float3 norm=saturate((float3(logs[i].rgb)-p.x)/(p.y-p.x));
        uchar3 rgb=uchar3(255.f*pow(norm,float3(p.z))+0.5f);
        if (p.w==1) dst[i]=rgb.r;
        else ((device uchar4*)dst)[i]=uchar4(rgb,255);
    }
    """# + textureKernels
}
