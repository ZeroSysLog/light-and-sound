#include <metal_stdlib>
using namespace metal;

vertex float4 v(uint i [[vertex_id]]){
    return float4(i==1?3.:-1.,i==2?3.:-1.,0,1);
}

// GLSL mod and MSL fmod differ for negative Z on the way back.
float M(float x,float y){return x-y*floor(x/y);}
float S(float b,float i,float j){return smoothstep(i,j,b);}
float2x2 R(float a){
    float2 q=cos(float2(a,a-1.5708));
    return float2x2(q,float2(-q.y,q.x));
}
float N(float2 p){return fract(52.982*fract(dot(p,float2(.06711,.00584))));}
// The two banks share a smooth S-curve, zero outside the slalom.
float H(float z){return 2.*(S(z,12.,18.)-S(z,18.,24.)-S(z,28.,34.)+S(z,34.,40.));}
fragment float4 f(float4 coord [[position]],constant float& t [[buffer(0)]]){
    // b counts bars, D is pitch and E is the beat envelope.
    float b=t*.625,a=3.1416*S(b,19.,31.),
        r=3.1416*(S(b,2.,3.5)+S(b,4.5,6.)-2.*S(b,12.75,14.75)+2.*S(b,19.,22.)+
           S(b,26.5,28.)-S(b,31.,32.5)-4.*S(b,34.,38.)+2.*S(b,42.,44.5))
           +.19*sin(b*2.)
           +1.32*(S(b,7.,8.)-S(b,8.,9.)-S(b,11.,12.)+S(b,12.,13.)),
        h=.19+.08*sin(b*2.)+20.*(S(b,16.,28.)-S(b,34.,40.))+1.25*(S(b,41.5,43.)-S(b,43.,44.5)),
        z=4.*(mix(b,50.-b,S(b,22.,28.))-4.)-20.*(S(b,25.,33.)-S(b,33.,41.)),
        D=.055+.38*(S(b,15.,18.)-S(b,20.,25.))-.5*S(b,26.,29.)
               -1.06*S(b,33.,35.)+1.56*S(b,38.,40.),
        E=exp(-6.*fract(t*2.5))*(1.-S(b,27.9,28.)+S(b,33.9,34.));
    float3 o=float3(.16*sin(b*2.)+6.*(1.-cos(a))*(1.-S(b,26.,32.))-H(z),h,z);
    float2 Q=(coord.xy-float2(640,360))/float2(720,-720);
    float3 d=normalize(float3(R(r)*Q,.72));
    d.zy=R(D)*d.zy;
    d.zx=R(a+.08*sin(b*2.)+(H(z-.5)-H(z+.5))*(1.-S(b,15.,16.)+S(b,39.,40.)))*d.zx;
    float3 A=float3(.1,1.,.91),B=float3(1.,.12,.75),F=float3(1.,.41,.08),L=float3(0),p;
    float l=.02,g,e,f,w,k,y,m,Y;
    // Disturb only the reflected half of the ray. Direction is constant along a ray.
    // I perturbs the image below the waterline, Y tracks the signed height.
    float2 W=o.xz+h/max(.001,-d.y)*d.xz;
    float I=.013*sin(W.y*97.+t*4.)*sin(W.x*26.+t);

    float2 q;
    // Distance to a glass city block, amber bridge and two sets of toroidal gates.
    for(int i=0;i<132;i++){
        p=o+l*d;
        Y=p.y;
        p.xz+=min(0.,Y)*float2(I,4.*I);
        p.y=abs(p.y);
        p.x+=H(p.z);

        q=float2(abs(p.x)-.55,p.z);
        float2 j=floor(max(q,float2(0.,-100.)));
        k=N(j+sign(p.x));
        q=abs(q-j-.5);
        y=p.y-.45-4.*k*k;
        w=max(q.x,q.y);
        f=min(max(w-.403,y),max(w-.19-.12*k,y-.17*k));
        // Limit the step when the next cell may hide a taller tower.
        // Roof .45 + 4*k*k + .17*k < 4.62. Tower and torus are separate.
        m=max(max(.64-abs(p.x),p.y-4.63),.59-w);
        float Z=min(abs(p.z),abs(p.z-12.));
        e=max(max(abs(p.y-.68)-.095,Z-.34),abs(p.x)-1.2);
        e=min(e,max(max(abs(abs(p.x)-.53)-.046,Z-.31),p.y-.68));
        float v=length(float2(length(p.xy-float2(0.,.46))-.46,M(p.z,5.)-2.5))-.018,
              n=length(float2(length(p.xz-float2(0.,26.))-1.82,M(p.y+1.5,3.)-1.5))-.055;
        g=min(v,max(n,abs(p.y-10.5)-7.8));
        float3 c=mix(A,B,step(0.,p.x));
        L+=(c*.0012/(.004+abs(g)*(.3+abs(g)))+F*.004/(.03+abs(e)*(.25+abs(e))))*(.65+.55*E)*exp(-.075*l);
        float s=min(min(f,m),min(g,e));
        if(s<.001+l*.0006||l>52.)break;
        // The canal can shear horizontally, so shorten the step through its bends.
        l+=s*.72;
    }

    float3 C=float3(.04,.03,.15)+mix(F,B,S(b,20.,28.))*exp(-4.*abs(d.y));
    if(l<52.&&min(f,min(g,e))<.003+l*.0007){
        float2 x=float2(min(q.x,q.y),p.y)*float2(12.,16.);
        float3 T=mix(A,B,k);
        C=T*(.12+step(.39,min(q.x,q.y))+.65*step(.95,fract(p.y*2.)));
        C+=step(.14,fract(x.x))*step(.21,fract(x.y))*step(.78,N(floor(x)+k))*mix(F,A,k);
        if(y>-.04) C=T*(.14+step(.37,w)+.45*step(w,.19));
        if(e<f) C=F*(.65+step(.75,fract(26.*p.z)));
        if(g<min(e,f)) C=mix(A,B,step(0.,p.x))*1.4+.22;
        C=mix(float3(.5,.24,.5),C,exp(-.051*l));
    }else{
        C+=step(.997,N(floor(d.xy*450.+floor(d.z*450.))))*.7;
        float U=length(d-normalize(float3(.56,.1,1.)));
        C+=F*(.04/(.03+U)+step(U,.03));
        float2 P=R(.24)*float2(dot(d.xz,float2(.43,.9)),d.y-.16);
        float j=length(P)-.21;
        if(d.x>0.){
            if(j<0.)C=float3(.12,.037,.22)+F*.4*exp(16.*j);
            C+=F*.012/(.009+abs(j));
            float v=length(P*float2(1.,6.));
            if(abs(v-.36)<.07&&(j>0.||P.y<0.)) C+=float3(.8,.6,.5)*(.65+.4*sin(v*280.));
        }
    }
    if(Y<0.) C=mix(float3(.035,.096,.17),C,.77/(1.+4.*abs(d.y)));
    return float4((C+L)*(1.-.44*dot(Q,Q))*(1.-S(b,49.5,50.)),1);
}
