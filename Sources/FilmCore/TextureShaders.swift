extension Shaders {
    static let textureKernels = #"""

    kernel void filmExpose(device const half4* raw [[buffer(0)]],
                           device half4* out [[buffer(1)]],
                           device const float3* sensor [[buffer(2)]],
                           constant float4* p [[buffer(3)]],uint i [[thread_position_in_grid]]) {
        float3 exposed=sceneExposure(float3(raw[i].rgb)*p[0].x,p,sensor);
        out[i]=half4(half3(clamp(exposed,0.f,65504.f)),1.h);
    }
    kernel void filmDensity(device const half4* input [[buffer(0)]],
                            device half4* out [[buffer(1)]],
                            device const float3* curves [[buffer(2)]],
                            device const float3* sensor [[buffer(3)]],
                            constant float4* p [[buffer(4)]],uint i [[thread_position_in_grid]]) {
        float3 exposure=float3(input[i].rgb);
        if(p[12].y==0) exposure=sceneExposure(exposure*p[0].x,p,sensor);
        out[i]=half4(half3(formDyes(exposure,p,curves)),1.h);
    }
    inline int reflectedIndex(int x,int n) {
        int r=x%(2*n);
        if(r<0) r+=2*n;
        return min(r,2*n-1-r);
    }
    // RGB Gaussian convolution in exposure or dye density, never in PQ code.
    // Each channel has its own set of coefficients and reflected boundaries.
    kernel void blurAxis(device const half4* input [[buffer(0)]],
                         device half4* output [[buffer(1)]],
                         device const half4* original [[buffer(2)]],
                         device const float3* weights [[buffer(3)]],
                         constant uint4& d [[buffer(4)]],uint i [[thread_position_in_grid]]) {
        bool vertical=(d.w&1)!=0;
        int step=vertical ? int(d.x):1;
        int pos=vertical ? int(i/d.x):int(i%d.x);
        int n=vertical ? int(d.y):int(d.x);
        int radius=int(d.z);
        float3 result=float3(input[i].rgb)*weights[2];
        if(pos>=radius && pos+radius<n) {
            for(int j=1;j<=radius;j++) {
                float3 pair=float3(input[i-j*step].rgb)+float3(input[i+j*step].rgb);
                result+=weights[2+j]*pair;
            }
        } else {
            int origin=int(i)-pos*step;
            for(int j=1;j<=radius;j++) {
                int l=origin+reflectedIndex(pos-j,n)*step;
                int h=origin+reflectedIndex(pos+j,n)*step;
                result+=weights[2+j]*(float3(input[l].rgb)+float3(input[h].rgb));
            }
        }
        if(vertical) {
            result*=weights[0];
            if(any(weights[1]!=0.f)) result+=weights[1]*float3(original[i].rgb);
            if((d.w&2)!=0) result+=float3(output[i].rgb);
        }
        output[i]=half4(half3(result),1.h);
    }

    // Counter-based sampling makes results independent of thread scheduling.
    inline float uniformSample(uint index, uint stream) {
        uint x=index+0x9e3779b9u*(stream+1u);
        x=(x^(x>>16))*0x7feb352du;
        x=(x^(x>>15))*0x846ca68bu;
        x=x^(x>>16);
        return (float(x>>9)+.5f)/8388608.f;
    }
    inline float gaussianSample(uint i,uint stream) {
        return sqrt(-2.f*log(uniformSample(i,stream)))*cos(6.283185307f*uniformSample(i,stream+1));
    }
    // Independent fine crystals and larger clumps share a single
    // monochrome density field. Blur the fields before modulating density.
    kernel void silverNoise(device half4* noise [[buffer(0)]], uint i [[thread_position_in_grid]]) {
        noise[i]=half4(half(gaussianSample(i,24)),half(gaussianSample(i,26)),0.h,1.h);
    }
    kernel void silverGrain(device half4* noise [[buffer(0)]],
                            device const half4* density [[buffer(1)]],
                            constant float& strength [[buffer(2)]], uint i [[thread_position_in_grid]]) {
        float d=float(density[i].x);
        float z=dot(float2(noise[i].xy),float2(0.8f,0.6f));
        float amplitude=strength*smoothstep(0.f,0.48f,d)*(1.f-.8f*smoothstep(1.f,1.9f,d));
        // Correct the mean shift through the exponential density inversion.
        float silver=max(0.f,d+amplitude*(z-2.09326f*amplitude));
        noise[i]=half4(half3(silver),1.h);
    }
    inline float developedParticles(float mu,uint i,uint stream) {
        // Thinning a Poisson population with a binomial development step
        // gives Poisson(mu). Use inverse CDF for small counts, then the
        // reference fast-statistics approximation for high counts.
        if(mu>=30.f) return max(0.f,round(mu+sqrt(mu)*gaussianSample(i,stream)));
        float u=uniformSample(i,stream);
        float prob=exp(-mu), cdf=prob;
        uint k=0;
        while(cdf<u && k<96) {
            k++;
            prob*=mu/float(k);
            cdf+=prob;
        }
        return float(k);
    }
    kernel void sampleLayer(device const half4* dyes [[buffer(0)]],
                            device half4* output [[buffer(1)]],
                            device const float3* curves [[buffer(2)]],
                            constant float4* p [[buffer(3)]],uint i [[thread_position_in_grid]]) {
        uint layer=uint(p[0].w);
        float3 index=saturate(float3(dyes[i].rgb))*1023.f;
        float3 value;
        for(uint c=0;c<3;c++) {
            uint j=layer*1024+min(1022u,uint(index[c]));
            value[c]=mix(curves[j][c],curves[j+1][c],index[c]-float(j%1024));
        }
        float3 probability=clamp((value+p[0].xyz)/p[1].xyz,1e-6f,1.f-1e-6f);
        float3 remaining=1.f-probability*float3(.97f,.99f,.97f)*(1.f-1e-6f);
        float3 mu=p[2].xyz*probability/remaining;
        float3 developed;
        for(uint c=0;c<3;c++) developed[c]=developedParticles(mu[c],i,6*layer+2*c);
        output[i]=half4(half3(developed*remaining*p[3].xyz),1.h);
    }
    // Blur only the random component so that changing the format does
    // not soften scene detail a second time after emulsion scattering.
    kernel void grainResidual(device half4* sum [[buffer(0)]],
                              device const half4* clean [[buffer(1)]],
                              constant float4& fog [[buffer(2)]], uint i [[thread_position_in_grid]]) {
        float3 residual=float3(sum[i].rgb)-float3(clean[i].rgb)-fog.xyz;
        sum[i]=half4(half3(residual),1.h);
    }
    kernel void microStructure(device half4* clumps [[buffer(0)]],constant float& variance [[buffer(1)]],
                               uint i [[thread_position_in_grid]]) {
        float3 z=float3(gaussianSample(i,18),gaussianSample(i,20),gaussianSample(i,22));
        clumps[i]=half4(half3(exp(sqrt(variance)*z-.5f*variance)),1.h);
    }
    kernel void applyClumps(device half4* dyes [[buffer(0)]],device const half4* clumps [[buffer(1)]],
                            uint i [[thread_position_in_grid]]) {
        dyes[i]*=clumps[i];
    }
    """#
}
