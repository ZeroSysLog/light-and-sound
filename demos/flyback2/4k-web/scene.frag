#version 300 es
precision highp float;
out vec4 O;
uniform float t;
float b;
float S(float i,float j){return smoothstep(i,j,b);}
mat2 R(float a){
    vec2 q=cos(vec2(a,a-1.5708));
    return mat2(q, -q.y,q.x);
}
float hash(vec2 p){return fract(52.982*fract(dot(p,vec2(.06711,.00584))));}
// Bank the view along a pair of meanders. The return retraces the same canal.
float bend(float z){
    return 2.4*(smoothstep(12.,18.,z)-smoothstep(18.,24.,z)
               -smoothstep(28.,34.,z)+smoothstep(34.,40.,z));
}
void main(){
    b=t*.625;
    float u=S(19.,31.), a=3.14159*u,
        r=3.14159*(S(2.,3.5)+S(4.5,6.)-2.*S(12.75,14.75)+2.*S(19.,22.)+
           S(26.5,28.)-S(31.,32.5)-4.*S(34.,38.)+2.*S(42.,44.5))
           +.19*sin(b*2.)*(1.-S(2.,3.5)+S(4.5,6.)-S(32.,34.)+S(38.,40.))
           +1.32*(S(7.,8.)-S(8.,9.)-S(11.,12.)+S(12.,13.)),
        h=.19+.08*sin(b*2.)+20.*(S(16.,28.)-S(34.,40.))+1.25*(S(41.5,43.)-S(43.,44.5)),
        z=4.*(mix(b,50.-b,S(22.,28.))-4.)-20.*(S(25.,33.)-S(33.,41.)),
        pitch=.055+.38*(S(15.,18.)-S(20.,25.))-.5*S(26.,29.)
               -1.06*S(33.,35.)+1.56*S(38.,40.)+.25*(S(41.,42.)-2.*S(42.,43.5)+S(43.5,45.)),
        pulse=exp(-6.*fract(t*2.5))*(1.-S(27.9,28.)+S(33.99,34.));
    vec3 o=vec3(.16*sin(b*2.)+6.*(1.-cos(a))*(1.-S(26.,32.))-bend(z),h,z);
    vec2 uv=gl_FragCoord.xy/720.-vec2(.88889,.5);
    vec3 d=normalize(vec3(R(r)*uv,.72));
    d.zy=R(pitch)*d.zy;
    d.zx=R(a+.08*sin(2.*b)+atan(bend(z-.5)-bend(z+.5),1.)*(1.-S(15.,16.)+S(39.,40.)))*d.zx;
    vec3 A=vec3(.1,1.,.91),B=vec3(1.,.12,.75),F=vec3(1.,.41,.08),L=vec3(0),p;
    float l=.02,g,e,f,w,k,y,m,J,U,V,water;
    // Disturb only the reflected half of the ray. Direction is constant along a ray.
    float depth=h/max(.001,-d.y);
    vec2 W=o.xz+depth*d.xz;
    float ripple=.013*sin(W.y*97.+t*4.)*sin(W.x*26.+t)+.006*sin(W.y*159.-t*3.);

    vec2 q;
    // Distance to a glass city block, amber bridge and two sets of toroidal gates.
    for(int i=0;i<132;i++){
        p=o+l*d;
        water=p.y;
        p.xz+=min(0.,water)*vec2(ripple,4.*ripple);
        p.y=abs(p.y);
        p.x+=bend(p.z);
        q=vec2(abs(p.x)-.55,p.z);
        vec2 j=floor(max(q,vec2(0.,-100.)));
        k=hash(j+sign(p.x));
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
        // Spindle on the outer bank, narrowing to a needle.
        vec2 X=p.xz-vec2(4.,69.);
        U=length(X);
        J=min(max(U-1.85+.075*p.y,p.y-14.),max(U-.14,p.y-16.));
        float v=length(vec2(length(p.xy-vec2(0.,.46))-.46,mod(p.z,5.)-2.5))-.018,
              n=length(vec2(length(p.xz-vec2(0.,26.))-1.82,mod(p.y+1.5,3.)-1.5))-.055;
        g=min(v,max(n,abs(p.y-10.5)-7.8));
        V=length(vec2(U-2.7,p.y-11.))-.045;
        g=min(g,V);
        vec3 c=mix(A,B,step(0.,p.x));
        L+=(c*.0012/(.004+abs(g)*(.3+abs(g)))+F*.004/(.03+abs(e)*(.25+abs(e))))*(.65+.55*pulse)*exp(-.075*l);
        float s=min(min(f,m),min(J,min(g,e)));
        if(s<.001+l*.0006||l>52.)break;
        // The canal can shear horizontally, so shorten the step through its bends.
        l+=s*(p.z+s>12.&&p.z-s<40.?.68:.94);
    }

    vec3 C=vec3(.04,.032,.15)+mix(vec3(.97,.44,.54),vec3(.63,.43,.97),S(20.,28.))*exp(-4.*abs(d.y));
    if(l<52.&&min(J,min(f,min(g,e)))<.003+l*.0007){
        vec2 x=vec2(min(q.x,q.y),p.y)*vec2(12.,16.);
        if(J<f) x=vec2(atan(p.z-69.,p.x-4.)*16.,p.y*8.);
        vec3 T=mix(A,B,k);
        float lamp=hash(floor(x)+k);
        C=vec3(.032,.046,.107)+.065*T+.04*sign(q.x-q.y);
        C+=step(.14,fract(x.x))*step(.21,fract(x.y))
            *(.09*T+step(.78,lamp)*mix(F,A,k)*lamp*.84);
        if(J<f) C+=A*(step(.86,fract(x.x*.25))+step(.85,fract(p.y*2.)));
        else {
            if(y>-.04) C=vec3(.06,.07,.15)+T*(step(.37,w)+.22*step(w,.22)
                  +.55*step(.16,w)*step(w,.18)+.8*step(w,.045));
            else C+=T*(step(.39,min(q.x,q.y))+.65*step(.95,fract(p.y*2.)));
            C+=mix(B,A,step(0.,p.x))*(.002/(.005+abs(p.y-.12))+.004/(.006+abs(p.y-.25)));
        }
        if(e<min(f,J)) C=F*(.65+step(.75,fract(26.*p.z)))+pulse*.22;
        if(g<min(J,min(e,f))) {
            float arc=atan(p.x,p.y>1.?p.z-26.:p.y-.46);
            C=mix(A,B,smoothstep(-.15,.15,cos(arc+.5*t)))*(1.3+step(.75,fract(arc*13.)))+.22;
        }
        C=mix(C,vec3(.45,.22,.5)+F*.38*exp(-h*.3),1.-exp(-.051*l));
        C+=.06*A*exp(-p.y*.8);
        C+=F*.04*exp(-abs(p.y-.6)*4.);
    }else{
        C+=step(.997,hash(floor(d.xy*450.+floor(d.z*450.))))*.7;
        float sun=length(d-normalize(vec3(.56,.1,1.)));
        C+=F*(.038/(.025+sun)+step(sun,.031));
        vec3 D=normalize(vec3(1.,.18,-.48));
        vec2 P=vec2(dot(d,normalize(cross(D,vec3(0,1,0)))),d.y-D.y);
        float j=length(P)-.21;
        if(dot(d,D)>0.){
            if(j<0.)C=vec3(.12,.037,.22)+vec3(.35,.11,.06)*exp(16.*j)*(1.+.24*sin(96.*(P.y+.2*P.x)));
            C+=vec3(1.,.52,.27)*.012/(.009+abs(j));
            P=R(.24)*P;
            float v=length(P*vec2(1.,6.));
            if(abs(v-.36)<.07&&(j>0.||P.y<0.)) C+=vec3(.8,.6,.5)*(.65+.4*sin(v*280.));
        }
    }
    if(water<0.) C=mix(vec3(.035,.096,.17),C,.77/(1.+4.*abs(d.y)));
    O=vec4((C+L)*(1.-.44*dot(uv,uv))*(1.-S(49.5,50.)),1);
}
