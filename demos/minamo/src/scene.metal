#include <metal_stdlib>
using namespace metal;
#define O texture2d<float,access::write> o [[texture(0)]],constant float*u [[buffer(0)]],uint2 p [[thread_position_in_grid]]
#define D float2(o.get_width(),o.get_height())
#define A float2(.15,.24)
#define H(x) a.sample(sampler(filter::linear,address::clamp_to_edge),(x)/A*.5+.5)
// Displacement, two slopes and curvature. The raised edge is stationary.
kernel void w(O){
 float2 z=(float2(p)+.5)/D;
 float4 h=0;
 for(int j=0;j<24;j++){
  float c=cospi(z.y*j),s=sinpi(z.y*j),b=j*6.545;
  for(int i=0;i<16;i++){
   float l=i*10.472,x=cospi(z.x*i),v=x*c;
   h+=u[2+j*16+i]*float4(v,-l*sinpi(z.x*i)*c,-b*s*x,-(l*l+b*b)*v);
  }
 }
 float2 r=exp((abs(z-.5)-.5)*A*740);
 h.xyz+=float3(.001*(r.x+r.y),.37*r*sign(z-.5));
 o.write(h,p);
}
// An amber skylight surrounded by narrower blue-white reflectors.
#define B float3(1,.46,.13)
#define C float3(.15,.58,.8)
#define S smoothstep
kernel void k(O,texture2d<float> a [[texture(1)]]){
 // Integrate four displaced rays before tonemapping the specular response.
 float3 sum=0;
 for(int i=0;i<4;i++){
 float2 v=(float2(p)+float2(i%2,i/2)*.5+.25-.5*D)/D.y;
 float t=u[0],b=S(19.,29.,t)*(1-S(32.,40.,t)),g=S(1.,17.,t)*(1-S(21.,30.,t)),e=.28+1.29*b-.08*g,f=1.57*b-.57*g;
 float3 x=float3(cos(f),sin(f),0),d=float3(-x.yx*float2(1,-1)*cos(e),-sin(e)),j=float3(-.08*g,.04*g,0)-d*(.28-.19*g+.24*b);
 d=normalize(d+.84*(v.x*x-v.y*cross(x,d)));
 float3 z=j+d*((.007-j.z)/min(-.001,d.z));
 float2 m=abs(z.xy)-A;
 float h=max(m.x,m.y);
 float3 c=.004*C;
 if(h<.009){
  c=B*(.08+3*exp(-1500*abs(abs(h-.004)-.003)));
  if(h<0){
   float4 r;
   for(int i=0;i<6;i++){
    r=H(z.xy);
    z+=d*((r.x-z.z)/min(-.13,d.z-dot(d.xy,r.yz)));
   }
   float3 n=normalize(float3(-r.yz,1)),l=reflect(d,n),w1=refract(d,n,.75);
   float2 y=z.xy-w1.xy*(.04883+z.z)/w1.z;
   float a1=abs(l.x),s=l.z;
   float3 light=B*(21/(1+57000*a1*a1))+
    C*(.06+6*exp(-135*abs(s-.42))+2*pow(abs(cos(33*a1)),38.))*
    (.15+S(.01,.14,a1));
   // The ceiling sign is sampled only along the reflected ray.
   float a3=S(55.5,58.,t);
   float2 h1=l.xz*46+float2(17.5,-13),r1=fract(h1)-.5;
   int2 q=int2(floor(h1));
   int a2[]={289756881,235946254,291853521,289797198,289756881,239408206};
   light*=1.-.85*a3;
   if(all(uint2(q)<uint2(36,5))&&(a2[q.x/6]>>(q.x%6+6*q.y)&1))light+=B*44*a3*exp(-27*dot(r1,r1));
   float k1=max(.27,1.-.012*H(y+.012*H(y).yz).w);
   float3 bed=C*(.012+.005*sin(3200*length(y))+.23*exp(-110*dot(y,y)))/(k1*k1);
   if(any(abs(y)>A))bed=.048*B;
   c=mix(bed,light*S(0.,.09,s),.02+.98*pow(saturate(1.+dot(n,d)),5.));
   if(any(abs(z.xy)>A))c=.025*B;
  }
 }
 sum+=c*(1.-.59*dot(v,v));
 }

 o.write(float4(min(1.95*sum/(4.+sum),float3(u[1]))*(1-S(62.5,64.,u[0])),1),p);
}
