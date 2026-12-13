#include <metal_stdlib>
using namespace metal;
vertex float4 v(uint i [[vertex_id]]){
    return float4(i==1?3.:-1.,i==2?3.:-1.,0,1);
}
// Floor-based remainder for the periodic gates for negative Z on the way back.
float M(float x,float y){return y*fract(x/y);}
float S(float b,float i,float j){return smoothstep(i,j,b);}
float2x2 R(float a){
    float2 q=cos(float2(a,a-1.5708));
    return float2x2(q,float2(-q.y,q.x));
}
float I(float2 p){return fract(52.982*fract(dot(p,float2(.06711,.00584))));}
// Bank the view along a pair of meanders. The return retraces the same road.
float H(float z){
    return 2.4*(S(z,12.,18.)-S(z,18.,24.)-S(z,28.,34.)+S(z,34.,40.));
}
fragment float4 f(float4 Q [[position]],constant float& t [[buffer(0)]]){
    float b=t*.625,a=3.1416*S(b,19.,31.),
        r=3.1416*(S(b,2.,3.5)+S(b,4.5,6.)-2.*S(b,12.75,14.75)+2.*S(b,19.,22.)+
           S(b,26.5,28.)-S(b,31.,32.5)-4.*S(b,34.,38.)+2.*S(b,42.,44.5))
           +.19*sin(b*2.)*(1.-S(b,2.,3.5)+S(b,4.5,6.)-S(b,32.,34.)+S(b,38.,40.))
           +1.32*(S(b,7.,8.)-S(b,8.,9.)-S(b,11.,12.)+S(b,12.,13.)),
        h=.19+.08*sin(b*2.)+20.*(S(b,16.,28.)-S(b,34.,40.))+1.25*(S(b,41.5,43.)-S(b,43.,44.5)),
        z=4.*(mix(b,50.-b,S(b,22.,28.))-4.)-20.*(S(b,25.,33.)-S(b,33.,41.)),
        P=.055+.38*(S(b,15.,18.)-S(b,20.,25.))-.5*S(b,26.,29.)
               -1.06*S(b,33.,35.)+1.56*S(b,38.,40.)+.25*(S(b,41.,42.)-2.*S(b,42.,43.5)+S(b,43.5,45.)),
        E=exp(-6.*fract(t*2.5))*(1.-S(b,27.9,28.)+S(b,33.9,34.));
    float3 o=float3(.16*sin(b*2.)+6.*(1.-cos(a))*(1.-S(b,26.,32.))-H(z),h,z);
    float2 uv=(Q.xy-float2(960,540))/float2(1080,-1080);
    float3 d=normalize(float3(R(r)*uv,.72));
    d.zy=R(P)*d.zy;
    d.zx=R(a+.08*sin(b*2.)+atan2(H(z-.5)-H(z+.5),1.)*(1.-S(b,15.,16.)+S(b,39.,40.)))*d.zx;
    float3 A=float3(.1,1.,.9),B=float3(1.,.12,.75),F=float3(1.,.41,.08),L=float3(0),p;
    float l=.02,g,e,f,w,k,y,m,J,U,G;
    // Road markings share the path of the camera and the buildings.
    float2 W=o.xz+h/max(.001,-d.y)*d.xz;
    float X=W.x+H(W.y),D=abs(X),N=I(floor(W*640.));
    float2 q;
    // Distance to a glass city block, amber bridge and two sets of toroidal gates.
    for(int i=0;i<132;i++){
        p=o+l*d;
        G=p.y;
        p.y=abs(p.y);
        p.x+=H(p.z);
        q=float2(abs(p.x)-.55,p.z);
        float2 j=floor(float2(max(0.,q.x),q.y));
        k=I(j+sign(p.x));
        q=abs(q-j-.5);
        y=p.y-.45-4.*k*k;
        w=max(q.x,q.y);
        f=min(max(w-.403,y),max(w-.19-.12*k,y-.17*k));
        // Limit the step when the next cell may hide a taller tower.
        // Roof .45 + 4*k*k + .17*k < 4.62. Tower and torus are separate.
        m=max(max(.64-abs(p.x),p.y-4.63),.59-w);
        float Z=min(abs(p.z),abs(p.z-12.));
        e=max(max(abs(p.y-.68)-.095,Z-.34),abs(p.x)-1.2);
        e=min(e,max(max(abs(abs(p.x)-.53)-.045,Z-.31),p.y-.68));
        // Spindle next to the outer curve, narrowing to a needle.
        U=length(p.xz-float2(4.,69.));
        J=min(max(U-1.85+.075*p.y,p.y-14.),max(U-.14,p.y-16.));
        float v=length(float2(length(p.xy-float2(0,.46))-.46,M(p.z,5.)-2.5))-.018,
              n=length(float2(length(p.xz-float2(0.,26.))-1.82,M(p.y+1.5,3.)-1.5))-.055;
        g=min(v,max(n,abs(p.y-10.5)-7.8));
        g=min(g,length(float2(U-2.7,p.y-11.))-.045);
        float3 c=mix(A,B,step(0.,p.x));
        L+=(c*.0012/(.004+abs(g)*(.3+abs(g)))+F*.004/(.03+abs(e)*(.25+abs(e))))*(.65+.55*E)*exp(-.075*l);
        float s=min(min(f,m),min(J,min(g,e)));
        if(s<.001+l*.0006||l>52.)break;
        // The road can shear horizontally, so shorten the step through its bends.
        l+=s*(p.z+s>12.&&p.z-s<40.?.68:.94);
    }
    float3 C=float3(.04,.03,.15)+mix(float3(1.,.44,.54),float3(.63,.44,1.),S(b,20.,28.))*exp(-abs(d.y)*4.);
    if(l<52.&&min(J,min(f,min(g,e)))<.003+l*.0007){
        float2 x=float2(min(q.x,q.y),p.y)*float2(12.,16.);
        if(J<f) x=float2(atan2(p.z-69.,p.x-4.)*16.,p.y*8.);
        float3 T=mix(A,B,k);
        float a=I(floor(x)+k);
        C=float3(.04,.03,.11)+.065*T+.04*sign(q.x-q.y);
        C+=step(.14,fract(x.x))*step(.21,fract(x.y))
            *(.09*T+step(.78,a)*mix(F,A,k)*a*.84);
        if(J<f) C+=A*(step(.86,fract(x.x*.25))+step(.85,fract(p.y*2.)));
        else {
            if(y>-.04) C=float3(.04,.03,.15)+T*(step(.37,w)+.6*step(w,.21)-.4*step(w,.18)+.8*step(w,.04));
            else C+=T*(step(.39,min(q.x,q.y))+.65*step(.95,fract(p.y*2.)));
            C+=mix(B,A,step(0.,p.x))*(.003/(.006+abs(p.y-.12))+.004/(.006+abs(p.y-.25)));
        }
        if(e<min(f,J)) C=F*(.65+step(.75,fract(26.*p.z)))+E*.22;
        if(g<min(J,min(e,f))) {
            float v=atan2(p.x,p.y>1.?p.z-26.:p.y-.46);
            C=mix(A,B,S(cos(v+.5*t),-.15,.15))*(1.3+step(.75,fract(13.*v)))+.22;
        }
        C=mix(C,float3(.45,.22,.5)+F*.38*exp(-h*.3),1.-exp(-.05*l));
    }else{
        C+=.7*step(.997,I(floor(d.xy*450.+floor(d.z*450.))));
        float U=length(d-normalize(float3(.56,.1,1.)));
        C+=F*(.04/(.025+U)+step(U,.03));
        float2 P=R(.24)*float2(dot(d.xz,float2(.43,.9)),d.y-.16);
        float j=length(P)-.21;
        if(d.x>0.){
            if(j<0.)C=float3(.12,.04,.22)+F*.36*exp(16.*j)*(1.+.24*sin(96.*P.y));
            C+=F*.012/(.009+abs(j));
            float v=length(P*float2(1.,6.));
            if(abs(v-.36)<.07&&(j>0.||P.y<0.)) C+=float3(.8,.6,.5)*(.65+.4*sin(v*280.));
        }
    }
    C+=L;
    if(G<0.){
        // Grazing reflection, lane paint, incandescent inset edge and kerb studs.
        float u=abs(D-.46);
        C=C*(.14+.6*exp(4.*d.y)+.08*N)+N*.05;
        if(D<.014&&fract(W.y)>.52)C+=.75;
        if(abs(D-.42)<.004)C+=F*.48;
        C+=mix(A,B,step(0.,X))*(.006/(.006+u)+step(u,.01));
        if(abs(D-.53)<.03)C+=F*step(.5,fract(W.y*5.));
    }
    // Angled chrome title. One 30-bit mask per glyph.
    if(t<3.2){
        int T[]={34651199,101745697,1057998368,1058602287,1059046368,1041270752,597156897,1042268703};
        float Z=1.-S(t,2.5,3.2),Y=(.32-uv.y)*32.;
        float K=(uv.x-.24*uv.y)*38.+24.;
        int x=floor(K);
        if(x>7)x+=3;
        C*=1.-Z*.9*exp(-.03*(Y-3.)*(Y-3.));
        if(x/6==2)Y--;
        if(x>=0&&x<48&&x%6<5&&Y>=0.&&Y<6.&&(T[x/6]>>(int(Y)*5+x%6)&1))
            C=mix(C,(x>41?F:mix(A,B,step(3.,Y)))+.76*fract(Y/3.)+.8/(1.+abs(K-25.*t+6.)),Z);
    }
    return float4(C*(1.-.45*dot(uv,uv))*(1.-S(b,49.5,50.)),1);
}
