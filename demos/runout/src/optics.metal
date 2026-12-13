#include <metal_stdlib>
#include <metal_tensor>
#include <MetalPerformancePrimitives/MetalPerformancePrimitives.h>
using namespace metal;
using namespace mpp::tensor_ops;

// For each wavelength store two 64x32 factors: real and imaginary. Each
// pair of columns contains the sin/cos coefficients of one reflecting ridge.
kernel void aperture(device half *left [[buffer(0)]], constant float4 &p [[buffer(1)]],
                     uint3 at [[thread_position_in_grid]]) {
    int slit = at.x, y = at.y, band = at.z;
    float s = float(slit) - 7.5f, v = (float(y) - 31.5f) / 32.0f;
    float transverse = 0.073f*s*s + 0.26f*sin(1.7f*s);
    float pressure = p.y*0.018f*s + p.z*0.0037f*s*s + p.w*0.075f*sin(0.76f*s);
    constexpr float lambda[3] = {625.f, 535.f, 460.f};
    float phase = (6.2831853f*535.f/lambda[band])*(transverse*v + p.x*s + pressure);
    float weight = exp(-0.020f*s*s);
    float cc = weight*cos(phase), ss = weight*sin(phase);
    int real = band*2*64*32 + y*32 + slit*2, imag = real + 64*32;
    left[real] = half(cc); left[real+1] = half(-ss);
    left[imag] = half(ss); left[imag+1] = half(cc);
}

// Six complex component planes. Each 32x32 tile uses all four SIMD groups
// cooperatively. Row-major typed buffers are tensor_inline views, so regular
// MTL command buffers can bind them without an MTL4 argument table.
kernel void propagate(device half *left [[buffer(0)]], device half *right [[buffer(1)]],
                      device float *amplitudes [[buffer(2)]],
                      uint3 tile [[threadgroup_position_in_grid]]) {
    int x = int(tile.x)*32, y = int(tile.y)*32, plane = int(tile.z);
    auto a = tensor(left + plane*64*32 + y*32, dextents<int,2>{32,32}, array<int,2>{1,32});
    auto b = tensor(right + (plane/2)*32*64 + x, dextents<int,2>{32,32}, array<int,2>{1,64});
    auto c = tensor(amplitudes + plane*64*64 + y*64 + x, dextents<int,2>{32,32}, array<int,2>{1,64});
    constexpr auto shape = matmul2d_descriptor(32,32,32);
    matmul2d<shape, execution_simdgroups<4>> integrate;
    integrate.run(a,b,c);
}

// Squared magnitude of the complex field gives reflected radiant intensity.
kernel void irradiance(device const float *amplitudes [[buffer(0)]],
                       texture2d<half,access::write> atlas [[texture(0)]],
                       uint2 at [[thread_position_in_grid]]) {
    int i = int(at.y*64 + at.x);
    float3 energy;
    for (int b=0; b<3; ++b) {
        float real = amplitudes[i + (b*2)*4096];
        float imag = amplitudes[i + (b*2+1)*4096];
        energy[b] = 1.0f - exp(-0.034f*(real*real + imag*imag));
    }
    atlas.write(half4(half3(energy),half(1)),at);
}
