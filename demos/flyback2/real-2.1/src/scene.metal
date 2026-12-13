#include <metal_stdlib>
using namespace metal;

// X and Z are measured in city blocks. One positive Y is one block up.
float rnd(float2 p) {
    float3 v=fract(float3(p.x,p.y,p.x)*float3(.1031,.11369,.13787));
    v+=dot(v,v.yzx+19.19);
    return fract((v.x+v.y)*v.z);
}
float square(float a) { return a*a; }
float gate(float x,float w,float px) {return 1.-smoothstep(w,w+px,abs(x));}
float repeatLine(float x,float w,float px) {
    float blur=clamp(px,.002,.499);
    float t=abs(fract(x+.5)-.5);
    float s=clamp((w+.5*blur-t)/blur,0.,min(1.,2.*w/blur));
    return mix(s,2.*w,smoothstep(.45,1.,px));
}
float noise2(float2 p){
    float2 c=floor(p), f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(rnd(c),rnd(c+float2(1,0)),f.x),
               mix(rnd(c+float2(0,1)),rnd(c+1.),f.x),f.y);
}
struct Hit { float d; float3 n,c,e; float kind; };
void box(float3 ro,float3 inv,float3 center,float3 extent,float kind,thread Hit &h) {
    float3 t=(center-ro)*inv;
    float3 r=abs(inv)*extent;
    float3 a=t-r;
    float d=max(a.x,max(a.y,a.z));
    if(d<.00005||d>=h.d)return;
    float3 b=t+r;
    if(d>min(b.x,min(b.y,b.z)))return;
    // The opaque portion of a balustrade or a crown stays inside its
    // capture box. Use the same openings for daylight, mirrors and the eye.
    if(kind==13.) {
        // Clip the thin longitudinal plane into the two fans of stay cables.
        float3 p=ro+d/inv;
        float x=min(abs(p.x-15.5),abs(p.x-20.5));
        float gap=1.-(p.y-.428)/1.284;
        if(gap<=0.||x>gap*2.46||abs(fract(x/(.347*gap)+.5)-.5)>.024/gap)return;
    }
    if(kind==12.) {
        float3 x=d/inv+ro-center;
        float u=extent.x>.3?x.x:x.z;
        if(abs(x.y)<.007&&abs(fract(22.*u+.5)-.5)>.021&&
           abs(fract(111.*u+.5)-.5)>.055)return;
    }
    if(kind==11.) {
        float3 eye=(ro-center)/extent;
        float3 dir=1./(inv*extent);
        float axis=dot(dir,dir);
        float closest=-dot(eye,dir)/axis;
        float3 tangent=eye+dir*closest;
        float b2=dot(tangent,tangent);
        if(b2>1.)return;
        float3 front=tangent-dir*sqrt((1.-b2)/axis);
        float3 u=front+center;
        float large=noise2((u.xy+.35*u.zz)*3.)+noise2((u.zy-.58*u.xx)*4.);
        float tuft=noise2(u.yz*11.)+noise2(u.xy*15.);
        float tips=noise2(u.xy*46.)+noise2(u.zy*34.);
        float radius=.04+.30*large+.22*tuft+.155*tips;
        if(b2>radius||tips<.30||tuft<.28)return;
        float3 normal=tangent-dir*sqrt((min(1.,radius)-b2)/axis);
        float dst=closest-sqrt((min(1.,radius)-b2)/axis);
        if(dst>=h.d||dst<.00005)return;
        h.d=dst; h.c=center; h.e=extent; h.kind=kind;
        h.n=normalize(normal/extent); return;
    }
    h.d=d; h.c=center; h.e=extent; h.kind=kind;
    h.n=a.x>=max(a.y,a.z)?float3(-sign(inv.x),0,0):
        (a.y>=a.z?float3(0,-sign(inv.y),0):float3(0,0,-sign(inv.z)));
}
bool within(float3 d,float3 inv,float3 radius,float limit) {
    float3 a=d*inv, b=radius*abs(inv);
    float3 lo=a-b, hi=a+b;
    return max(0.,max(lo.x,max(lo.y,lo.z)))<=min(limit,min(hi.x,min(hi.y,hi.z)));
}

bool nearQuay(float3 d,float3 inv,float3 radius,float limit) {
    float3 a=d*inv, b=radius*abs(inv);
    float3 lo=a-b, hi=a+b;
    return max(0.,max(lo.x,max(lo.y,lo.z)))<=min(limit,min(hi.x,min(hi.y,hi.z)));
}

// A square harbour block is roughly 65 m across. Two basins open into the bay.
float shore(float2 c) {
    float x=c.x,z=c.y;
    float bay=z+15.+4.*sin(x*.21)+.31*abs(x);
    float estuary=x+31.+5.*sin(z*.134)+.12*abs(z-34.);
    float inlet=abs(x-14.-4.*sin(z*.11))-3.6;
    return min(bay,min(estuary,inlet));
}
void landmark(float3 ro,float3 inv,thread Hit &h) {
    // Offsets and cut corners break the silhouette on the climbing turn.
    if(within(float3(-9,9,47)-ro,inv,float3(2.01,9.01,2.01),h.d)) {
        for(int i=0;i<5;i++) {
            float k=float(i), ht=7.2+2.24*k, r=1.94-.34*k;
            float3 o=float3(-9.,.5*ht,47.);
            box(ro,inv,o,float3(r,.5*ht,.67*r),5.,h);
            box(ro,inv,o,float3(.67*r,.5*ht,r),5.,h);
            box(ro,inv,o,float3(.883*r,.5*ht,.883*r),5.,h);
        }
        box(ro,inv,float3(-9.,16.36,47.),float3(.27,.36,.27),2.,h);
        box(ro,inv,float3(-9.,16.80,47.),float3(.118,.19,.118),5.,h);
        box(ro,inv,float3(-9.,17.12,47.),float3(.039,.26,.039),6.,h);
        box(ro,inv,float3(-9.,17.56,47.),float3(.012,.34,.012),6.,h);
    }
    // Three separated weathering steel spans, with a deck and bearing seats.
    if(within(float3(0,.27,0)-ro,inv,float3(.985,.28,.354),h.d)) {
        for(int i=-1;i<=1;i++){
            float z=.235*float(i);
            box(ro,inv,float3(0,.47,z),float3(.967,.019,.096),3.,h);
            for(int j=-1;j<=1;j+=2){
                float s=float(j);
                box(ro,inv,float3(0,.424,z+s*.066),float3(.86,.027,.009),7.,h);
                box(ro,inv,float3(0,.399,z+s*.066),float3(.86,.003,.019),7.,h);
                box(ro,inv,float3(0,.501,z+s*.092),float3(.96,.012,.004),8.,h);
                box(ro,inv,float3(s*.571,.366,z),float3(.113,.03,.086),3.,h);
                box(ro,inv,float3(s*.571,.17,z),float3(.052,.171,.065),8.,h);
            }
        }
    }
}
void district(float2 cell,float3 ro,float3 inv,thread Hit &h) {
    float2 c=cell+.5;
    float x=c.x,z=c.y;
    float bank=shore(c);
    bool north=abs(x)<1.||abs(x+18.)<1.;
    bool east=abs(z-20.)<1.&&x> -19.&&x<1.;
    bool corner=abs(z-20.)<2.&&min(abs(x),abs(x+18.))<2.;
    // Long-span crossing at the mouth of the eastern branch of the harbour.
    if(z==17.5&&abs(x-18.)<5.) {
        box(ro,inv,float3(x,.396,z),float3(.5,.032,.147),3.,h);
        box(ro,inv,float3(x,.368,z),float3(.5,.021,.113),7.,h);
        for(int j=-1;j<=1;j+=2) {
            box(ro,inv,float3(x,1.07,z+.117*float(j)),float3(.5,.642,.004),13.,h);
            if(abs(x-18.)==2.5) {
                box(ro,inv,float3(x,.872,z+.117*float(j)),float3(.041,.872,.026),8.,h);
                box(ro,inv,float3(x,.162,z+.117*float(j)),float3(.078,.162,.052),8.,h);
            }
        }
        if(abs(x-18.)==2.5)box(ro,inv,float3(x,1.6,z),float3(.04,.032,.113),3.,h);
    }
    if(bank<0.&&x>6.&&abs(z-17.)>2.&&bank< -1.25&&rnd(cell+32.51)>.974) {
        box(ro,inv,float3(x,.025,z),float3(.089,.025,.35),9.,h);
        box(ro,inv,float3(x,.062,z+.241),float3(.084,.044,.084),8.,h);
        box(ro,inv,float3(x,.059,z-.091),float3(.078,.026,.235),7.,h);
    }
    if(bank<0.||(abs(x+9.)<2.&&abs(z-47.)<2.))return;
    if((north||east)&&!corner&&nearQuay(float3(x,.115,z)-ro,inv,float3(.5,.118,.5),h.d)){
        bool dir=north;
        float lane=dir?(abs(x)<1.?x:x+18.):z-20.;
        float side=sign(lane);
        float3 axis=dir?float3(1,0,0):float3(0,0,1);
        float3 base=float3(x,.016,z);
        // Embankment, sandstone coping, and fenders below the promenade.
        box(ro,inv,base-axis*(side*.143),dir?float3(.084,.016,.5):float3(.5,.016,.084),8.,h);
        box(ro,inv,base-axis*(side*.143)+float3(0,.018,0),dir?float3(.089,.003,.5):float3(.5,.003,.089),3.,h);
        box(ro,inv,base-axis*(side*.217)+float3(0.,.031,0.),dir?float3(.0009,.010,.5):float3(.5,.010,.0009),12.,h);
        box(ro,inv,base-axis*(side*.225),dir?float3(.012,.022,.014):float3(.014,.022,.012),9.,h);
        float3 line=dir?float3(0,0,1):float3(1,0,0);
        float grove=rnd(cell-18.);
        if(abs(z)>1.&&grove>.21) {
            for(int j=-1;j<=1;j+=2){
                float t=float(j);
                float3 root=base-side*.139*axis+line*(.264*t+.09*grove);
                float g=.57+.445*rnd(cell+t*6.73);
                box(ro,inv,root+float3(0,.052,0),float3(.0027,.052,.0027),9.,h);
                box(ro,inv,root+float3(0,.108*g+.043,0),float3(.055,.067,.052)*g,11.,h);
                box(ro,inv,root+line*.042+float3(0,.087*g+.035,0),float3(.045,.048,.049)*g,11.,h);
                box(ro,inv,root-line*.045+float3(0,.108*g+.027,0),float3(.047,.048,.046)*g,11.,h);
                box(ro,inv,root+axis*.038+float3(0,.086*g+.041,0),float3(.042,.042,.046)*g,11.,h);
                box(ro,inv,root-axis*.035+float3(0,.122*g+.04,0),float3(.038,.04,.044)*g,11.,h);
            }
        }
        if(abs(z)>.9 && rnd(cell+9.)>.14){
            float3 foot=base-side*.194*axis;
            box(ro,inv,foot+float3(0,.057,0),float3(.00145,.057,.00145),9.,h);
            box(ro,inv,foot+float3(0,.117,0),float3(.004,.006,.004),10.,h);
        }
    }
    if(!north&&abs(x)<4.&&abs(z)>2.&&fmod(cell.y+96.,6.)==0.){
        float deck=.49+.34*rnd(float2(4,cell.y));
        box(ro,inv,float3(x,deck,z),float3(.5,.025,.11),3.,h);
        box(ro,inv,float3(x,deck-.043,z),float3(.5,.018,.081),7.,h);
        box(ro,inv,float3(x,.5*(deck-.06),z),float3(.026,.5*(deck-.06),.053),8.,h);
    }
    if(corner&&north){
        float pos=x-sign(abs(x)<1.?x:x+18.)*.17;
        float dz=east?.16:0.;
        box(ro,inv,float3(pos,.014,z+sign(z-20.)*dz),float3(.053,.014,.5-dz),8.,h);
    }
    if(!corner) {
        float a=rnd(cell), b=rnd(cell+13.73), r=rnd(cell+2.14);
        float2 e=float2(.161+.235*b,.142+.242*r);
        if(!east&&!north) {
            // A looser grouping of apartment slabs, low infill and courtyards.
            if(b<.13&&a<.84)return;
            c+=(.414-e)*(.92*float2(2.*a-1.,2.*b-1.));
        }
        c+=(r-.5)*float2(.13,-.13);
        if(north){
            c.x=x+sign(abs(x)<1.?x:x+18.)*.198;
            e.x=.215+.044*b;
            if(abs(z)<1.&&abs(x)<1.){c.x=sign(x)*.878;e.x=.116;}
        }
        if(east){c.y=z+sign(z-20.)*.195;e.y=.236;}
        if(abs(x+18.)<1.&&z>43.&&z<50.)return;
        float zone=.5+.5*sin(.29*x+.15*z)*cos(.125*z-.1*x);
        float y=.19+(.22*b+3.89*a*a*a)*(.38+.74*zone);
        if(north||east)y=.29+.52*b+2.5*a*a*a;
        if(abs(x)<1.&&z< -7.)y*=.43;
        if(abs(x)<1.&&abs(z-29.)<1.)y=4.83;
        if(!north&&!east) {
            float2 lo=cell+.073;

            float2 gap=c-e-lo;
            float l=.08+.42*r;
            if(gap.x>.153&&b>.12)
                box(ro,inv,float3(lo.x+.44*gap.x,l*.5,z-.083),float3(.43*gap.x,l*.5,.24+.084*b),1.,h);
            if(gap.y>.14&&a>.27)
                box(ro,inv,float3(c.x,l*.36,lo.y+.48*gap.y),float3(e.x,.36*l,.47*gap.y),1.,h);
            y*=.53+.47*smoothstep(.3,.95,zone);
        }
        if(a>.62){
            float ht=min(y*.48,.16+.45*r);
            box(ro,inv,float3(c.x,.5*ht,c.y),float3(e.x,.5*ht,e.y),1.,h);
            e*=float2(.72+.24*r,.61+.32*b);
        }
        box(ro,inv,float3(c.x,.5*y,c.y),float3(e.x,.5*y,e.y),1.,h);
        if(r>.16) {
            float cap=.023+.095*b;
            float2 top=c+e*float2(r-.5,b-.37)*.89;
            box(ro,inv,float3(top.x,y+cap,top.y),float3(e.x*(.28+.22*r),cap,e.y*(.17+.24*a)),2.,h);
            if(r>.74)box(ro,inv,float3(top.x,y+cap*2.+.084,top.y),float3(.006,.084,.006),6.,h);
            if(r<.64)box(ro,inv,float3(c.x,y+.021,c.y-e.y*.66),float3(e.x*.65,.021,.038),2.,h);
        }
    }
    if((abs(x)<1.&&abs(z)>2.&&fmod(cell.y+96.,6.)==0.)||
       (abs(x+18.)<1.&&z<39.&&fmod(cell.y,5.)==1.)){
        float deck=.49+.34*rnd(float2(4,cell.y));
        float post=x-sign(abs(x)<1.?x:x+18.)*.106;
        box(ro,inv,float3(post,.5*(deck-.06),z),float3(.019,.5*(deck-.06),.047),8.,h);
        box(ro,inv,float3(x,deck,z),float3(.5,.025,.11),3.,h);
        box(ro,inv,float3(x,deck-.043,z),float3(.5,.018,.081),7.,h);
        box(ro,inv,float3(x,deck+.036,z-.104),float3(.5,.012,.005),8.,h);
        box(ro,inv,float3(x,deck+.036,z+.104),float3(.5,.012,.005),8.,h);
    }
    if(east&&x< -5.&&x> -6.) {
        box(ro,inv,float3(x,.25,z-sign(z-20.)*.106),float3(.057,.25,.021),8.,h);
        box(ro,inv,float3(x,.57,z),float3(.124,.03,.5),3.,h);
        box(ro,inv,float3(x,.52,z),float3(.086,.02,.5),7.,h);
    }
}
Hit castRay(float3 ro,float3 rd,int steps) {
    float3 inv=1./select(min(rd,float3(-.000001)),max(rd,float3(.000001)),rd>=float3(0));
    Hit h;
    h.d=rd.y<0.?min(100.,-ro.y*inv.y):100.;
    h.kind=0.; h.c=h.e=h.n=float3(0);
    landmark(ro,inv,h);
    float enter=0.;
    if(ro.y>5.5) {
        if(rd.y>=0.)return h;
        enter=(5.5-ro.y)*inv.y;
    }
    float2 cell=floor(ro.xz+enter*rd.xz);
    float2 way=sign(inv.xz);
    float2 span=abs(inv.xz);
    float2 edge=(cell-ro.xz+.5+.5*way)*inv.xz;
    for(int i=0;i<steps;i++) {
        if(enter>h.d||ro.y+rd.y*enter>5.51)break;
        district(cell,ro,inv,h);
        if(edge.x<edge.y){enter=edge.x;edge.x+=span.x;cell.x+=way.x;}
        else {enter=edge.y;edge.y+=span.y;cell.y+=way.y;}
    }
    return h;
}

// All three paths (eye, glass and water) use the same daylight and skyline.
float3 toSun(){return normalize(float3(.118,.203,-1.));}

// Coordinates invariant along the sunlight vector. Film plane spans 42 blocks
// across and 26 up in this sheared projection. Every pixel stores a world z,
// the first opaque intercept seen FROM the sun. The atlas is built only once.
using DayMap=texture2d<float,access::read>;
float depthAt(float2 pixel){
    float2 xy=pixel*float2(42./4096.,26./2048.)-float2(25.,6.);
    float3 o=float3(xy+float2(.118,.203)*36.,-36.);
    Hit h=castRay(o,-toSun(),144);
    return h.kind==0.?124.:o.z-toSun().z*h.d;
}
float sunVisible(DayMap field,float3 p) {
    float2 q=(p.xy+float2(.118,.203)*p.z+float2(25.,6.))*float2(4096./42.,2048./26.);
    if(q.x<0.||q.x>=4096.||q.y<0.||q.y>=2048.)return 1.;
    float z=field.read(uint2(q)).x;
    return smoothstep(-.032,.012,z-p.z);
}
float3 beam(){return float3(5.02,2.86,1.31);}
float sat(float x){return clamp(x,0.,1.);}
float fifth(float x){return x*x*x*x*x;}
float2 turn(float2 p){return float2(1.68*p.x-1.24*p.y,1.24*p.x+1.68*p.y)+9.21;}
float cloudShape(float2 p){
    float a=.52*noise2(p);p=turn(p);a+=.25*noise2(p);
    p=turn(p);a+=.135*noise2(p);p=turn(p);a+=.066*noise2(p);
    return a+.034*noise2(turn(p));
}
float3 airLight(float3 d) {
    float mu=dot(d,toSun());
    float scatter=.0021/pow(max(.024,1.024-mu),1.45);
    return float3(.49,.639,.88)*(.61+.15*mu*mu)
         +float3(.987,.534,.215)*(.115+.72*square(.5+.5*mu)+scatter*1.22);
}
float3 sky(float3 eye,float3 d,float time,bool detailed){
    float a=max(0.,d.y);
    float mu=dot(toSun(),d);
    float across=.5+.5*mu;
    float dist=length(d-toSun());
    float3 blue=float3(.067,.159,.347)*(.81+.48*mu*mu);
    float3 horizon=airLight(d);
    float3 c=mix(blue,horizon,exp(-a*4.4));
    c+=float3(1.,.573,.219)*(.013/(.005+square(dist))+.094*exp(-12.*a));
    if(a>.002 && detailed){
        // Sheared cirrus and a lower broken layer. Projection is in world space.
        float2 p=(eye.xz+d.xz*((66.-eye.y)/(a+.24)))*float2(.042,.064);
        float bend=cloudShape(p*.77);
        p+=float2(.19,.245)*(bend-.5);
        p+=float2(.0032,-.001)*time;
        float val=.824*cloudShape(p)+.176*cloudShape(p*4.13);
        float coverage=smoothstep(.49,.722,val+.023*(noise2(68.*p)-.5));
        float edge=sat((val-cloudShape(p+toSun().xz*.18)) * 3.7);
        float3 shade=mix(float3(.227,.318,.453),float3(.571,.476,.418),across);
        float3 top=float3(2.08,1.63,1.24)*(.46+.44*across)
            *(1.+.09/(.028+square(dist)));
        float silver=sat(.86-coverage*.87+edge*.44);
        float3 cloud=mix(shade,top,silver);
        float wisp=smoothstep(.43,.78,cloudShape(p*float2(1.05,5.1)+24.));
        c=mix(c,float3(1.52,1.32,1.16),wisp*.34*smoothstep(.04,.54,a));
        c=mix(c,cloud,coverage*.86*smoothstep(.027,.24,a));
    }
    c+=float3(1.,.665,.291)*(38.*(1.-smoothstep(.0038,.0064,dist))+
         .45*exp(-dist*8.)+.0012/(.000046+dist*dist));
    if(d.y<.135){
        float2 dir=d.xz/max(.01,length(d.xz));
        for(int i=0;i<3;i++){
            float k=float(i);
            float2 q=dir*(4.+k*1.7)+k*11.36;
            float ridge=noise2(q)*.072+noise2(q*4.)*.023+noise2(q*17.)*.008+noise2(q*72.)*.0023;
            float slope=ridge*(1.25-.23*k)-.011*k-eye.y/(280.-k*80.);
            float3 land=mix(horizon,float3(.069,.128,.193),.113+.21*k);
            land+=horizon*(.073+.062*across)*(1.-smoothstep(.0,.041,slope-d.y))*noise2(q*22.+float2(21.,64.)*(slope-d.y));
            land=mix(land,horizon,.42*smoothstep(.001,.054,slope-d.y));
            c=mix(c,land,1.-smoothstep(slope-.0008,slope+.0008,d.y));
        }
    }
    return c;
}
// Closed form of the slant optical depth for a layer of exponential density.
float layer(float y0,float y1,float height){
    float diff=(y1-y0)/height;
    if(abs(diff)<.005)return exp(-.5*(y0+y1)/height);
    return (exp(-y0/height)-exp(-y1/height))/diff;
}
float3 mist(float3 c,float3 o,float3 d,float distance) {
    float y1=max(0.,o.y+d.y*distance);
    float column=distance*(.0031+.017*layer(o.y,y1,3.6)+.026*layer(o.y,y1,.85));
    float elevated=smoothstep(1.,9.,o.y);
    if(elevated>.0){
        // Broken shallow ground mist draped over the port.
        float2 fog=(o.xz+d.xz*min(distance,abs(o.y-1.7)/max(.03,abs(d.y))))*.168;
        float bank=smoothstep(.46,.815,.57*noise2(fog)+.43*cloudShape(fog*3.8));
        column+=elevated*bank*.224*smoothstep(6.,22.,distance)*(1.-smoothstep(.0,4.,y1));
    }
    float3 trans=exp(-column*float3(.835,1.,1.19));
    return mix(airLight(d),c,trans);
}
float3 ambient(float3 n,float y){
    float up=.52+.48*n.y;
    float courtyard=.23+.77*smoothstep(.09,2.8,y);
    return float3(.248,.378,.541)*(.16+1.08*up)*mix(courtyard,1.,.44*max(n.y,0.))
        +float3(.177,.106,.06)*(.135+.78*max(0.,-n.y)+.32*courtyard);
}
float visibility(float3 p,float3 n){
    if(dot(n,toSun())<=0.)return 0.;
    Hit occluder=castRay(p+.00028*n,toSun(),32);
    return occluder.kind>0.?0.:1.;
}
float AA(float x,float halfWidth,float w){
    return sat((halfWidth-abs(x))/max(w,.00004)+.5)*min(1.,2.*halfWidth/max(w,.00004));
}
float grid(float a,float b,float px,float py,float wx,float wy){
    float row=repeatLine(a,wx,px), col=repeatLine(b,wy,py);
    return row+col-row*col;
}
// Cheap secondary shading keeps the geometry in the reflected image registered
// without growing an unbounded chain of glass-to-glass paths.
float3 reflected(float3 p,float3 dir,float w,float time,int steps,DayMap field) {
    Hit a=castRay(p,dir,steps);
    if(a.kind==0.&&a.d>=100.)return sky(p,dir,time,false);
    float3 u=p+dir*a.d;
    float3 c=float3(.033,.065,.084);
    if(a.kind>0.) {
        float seed=rnd(a.c.xz);
        float3 n=a.n;
        float x=abs(n.x)>.5?u.z:u.x;
        float fill=.26+.42*smoothstep(.1,2.9,u.y);
        float direct=max(0.,dot(n,toSun()))*sunVisible(field,u+n*.012);
        float mullion=grid(x*21.,u.y*16.,w*22.,w*16.,.065,.112);
        float3 base=mix(float3(.125,.179,.213),float3(.56,.515,.426),seed);
        if(a.kind==7.)base=float3(.29,.093,.048);
        if(a.kind==9.||a.kind==12.)base=float3(.058,.045,.034);
        if(a.kind==11.)base=float3(.113,.151,.037)*(.31+noise2(u.xy*126.));
        if(a.kind==10.)base=beam()*2.5;
        c=base*(ambient(n,u.y)+beam()*direct*.55);
        if(a.kind==1.||a.kind==5.) {
            float shine=smoothstep(.02,.79,dir.y)*.47;
            float3 pane=base*.052+float3(.44,.57,.74)*shine*fill;
            float lamp=rnd(floor(float2(x*18.,u.y*16.))+a.c.xz);
            pane+=float3(.8,.49,.22)*smoothstep(.88,.995,lamp)*(1.-smoothstep(.02,.073,w));
            c=mix(c,pane,(1.-mullion)*.84);
        }
    }
    return mist(c,p,dir,min(a.d,45.));
}
float3 concrete(float2 st,float scale){
    float broad=noise2(st*2.3), wear=noise2(st*12.2);
    float pores=(noise2(st*144.)-.5)*(1.-smoothstep(.001,.009,scale));
    return float3(.373,.356,.335)*(.49+.48*broad+.32*wear+.442*pores);
}
float3 roof(float3 p,Hit h,float w,float3 rd,float sun) {
    float2 offset=p.xz-h.c.xz;
    float2 toEdge=h.e.xz-abs(offset);
    float lip=min(toEdge.x,toEdge.y);
    float2 st=p.xz*float2(12.,9.);
    float joints=grid(st.x,st.y,w*12.,w*9.,.018,.018);
    float chips=noise2(p.xz*28.);
    float age=rnd(h.c.xz);
    float3 base=mix(float3(.109,.135,.154),float3(.46,.446,.394),age);
    base*=.73+.19*noise2(st*.32)+.15*chips-.23*joints;
    float rim=AA(lip-.008,.005,w);
    float3 light=ambient(h.n,p.y)+beam()*toSun().y*sun;
    float shade=.71+.29*smoothstep(.012,.08,lip);
    float3 top=base*light*shade;
    if(h.kind==2.){
        float2 u=fract(offset*11.+.5)-.5;
        float louver=AA(u.x,.39,w*11.)*AA(u.y,.34,w*11.);
        top*=1.-louver*(.51+.26*repeatLine(st.x*6.,.136,w*72.));
    }else{
        float2 q=(p.xz-h.c.xz+.07)*float2(11.,13.);
        float2 u=fract(q)-.5;
        float strip=AA(u.x,.347,w*11.)*AA(u.y,.39,w*13.)*sat((lip-.048)*40.);
        float ducts=step(.64,rnd(floor(q)+h.c.xz))*strip*(1.-smoothstep(.018,.062,w));
        top=mix(top,light*float3(.18,.195,.216)*(.73+.74*step(.16,length(u))),ducts);
    }
    top=mix(top,float3(.61,.58,.53)*light,rim);
    float glint=pow(max(0.,dot(toSun(),reflect(rd,h.n))),25.);
    return top+beam()*sun*(.037+.12*age)*glint;
}

float3 bridge(float3 p,float3 rd,Hit h,float w,float sun) {
    float3 n=h.n,q=p-h.c;
    float along=h.e.z>h.e.x?p.z:p.x;
    float side=h.e.z>h.e.x?q.x:q.z;
    float2 st=float2(along,abs(n.y)>.5?side:q.y);
    float3 l=ambient(n,p.y)+beam()*sun*max(0.,dot(n,toSun()));
    if(h.kind==13.)return (.39+l)*float3(.93,.931,.92);
    if(h.kind==12.)return float3(.091,.084,.063)*l;
    if(h.kind==11.){
        float3 st=113.*p;
        float m=.52*noise2(st.xy)+.48*noise2(st.zy*1.3);
        float foliage=.5*noise2(st.xy*3.67)+.5*noise2(st.zy*4.7);
        float crown=.39+.61*smoothstep(-.045,.045,q.y);
        float3 leaf=mix(float3(.022,.047,.021),float3(.127,.166,.056),m);
        float forward=pow(sat(dot(rd,toSun())),8.);
        float tips=pow(sat(1.+dot(rd,n)),2.);
        float3 tint=float3(.107,.179,.042);
        float3 scatter=tint*forward*(.026+.43*tips)*(.5+.5*sun)*beam();
        return (leaf*(.13+.81*l)+scatter)*crown*pow(.12+1.56*foliage,2.9);
    }
    if(h.kind==10.)return mix(float3(.062),float3(2.4,1.17,.37),AA(q.y,.005,w));
    if(h.kind==9.)return float3(.07,.073,.065)*l;
    if(h.kind==6.)return float3(.3,.33,.36)*l+float3(2.1,.096,.018)*AA(q.y-h.e.y+.009,.006,w);
    if(h.kind==7.){
        float rust=noise2(st*float2(62.,8.));
        float3 plate=mix(float3(.162,.049,.024),float3(.423,.136,.041),rust);
        float bolts=repeatLine(along*62.,.1,w*62.)*AA(abs(q.y)-.017,.0018,w);
        float rib=repeatLine(along*9.,.036,w*9.);
        float flange=AA(abs(q.y)-h.e.y,.004,w);
        return plate*l*(.67+.26*rib+.49*flange+.37*bolts+.14*noise2(st*179.));
    }
    float3 stone=concrete(st,w);
    float seam=grid(st.x*4.,st.y*16.,w*4.,w*16.,.006,.021);
    float rust=noise2(st*float2(82.,4.));
    stone*=.92-.35*seam-.18*rust;
    if(p.y<.06){
        stone*=.42+.54*smoothstep(.007,.018,p.y+.009*rust);
        stone*=.48+.55*noise2(st*float2(223.,45.));
        stone*=1.-.38*grid(st.x*24.,p.y*87.,w*24.,w*87.,.021,.044);
    }
    if(n.y<-.5) {
        float girder=repeatLine(side*51.,.14,w*51.);
        stone*=.57+.33*girder-.28*repeatLine(along*9.,.061,w*9.);
    }
    if(n.y>.5&&h.kind==3.&&h.e.y>.01){
        float stripe=AA(abs(side)-.069,.0019,w)+AA(side,.0017,w)*repeatLine(along*6.,.24,w*6.);
        stone=stone*.32+.43*stripe;
    }
    return l*stone;
}
float3 architecture(float3 p,float3 rd,Hit h,float px,float time,DayMap field) {
    float3 n=h.n,q=p-h.c;
    float cosine=max(.015,-dot(rd,n));
    float w=px*h.d/max(.16,cosine);
    float sun=visibility(p,n);
    if(h.kind>=6.||h.kind==3.)return bridge(p,rd,h,w,sun);
    if(n.y>.5)return roof(p,h,w,rd,sun);
    float x=abs(n.x)>.5?p.z:p.x, offset=abs(n.x)>.5?q.z:q.x;
    float extent=abs(n.x)>.5?h.e.z:h.e.x;
    float seed=rnd(h.c.xz);
    float3 l=ambient(n,p.y)+beam()*sun*max(0.,dot(n,toSun()));
    if(h.kind==2.) {
        float slat=repeatLine(p.y*120.,.23,w*120.);
        return concrete(float2(x,p.y),w)*l*(.5+.24*slat+.34*repeatLine(x*14.,.093,w*14.));
    }
    bool tower=h.kind==5.;
    bool loft=seed<.28&&!tower, stone=seed>.74&&!tower;
    float floors=tower?14.5:15.+floor(seed*4.);
    float bays=tower?24.:floor(2.*extent*(loft?14.:18.+18.*seed))/(2.*extent);
    float2 st=float2((offset+extent)*bays,p.y*floors);
    float2 block=floor(st),uv=fract(st);
    float row=rnd(float2(block.y,h.c.x+seed));
    float id=rnd(block+h.c.xz*3.);
    float fx=w*bays,fy=w*floors;
    float horizontal=repeatLine(st.y,loft?.202:stone?.159:.078,fy);
    float vertical=repeatLine(st.x,loft?.148:stone?.084:.029,fx);
    float fillet=repeatLine(st.x*.25,.023,fx*.25);
    float course=repeatLine(st.y*.25,.021,fy*.25);
    float distanceToCorner=extent-abs(offset);
    float glass=(1.-vertical)*(1.-horizontal);
    float rib=tower?repeatLine(st.x*.25,.073,fx*.25):fillet;
    if(tower||stone)glass*=1.-rib;
    glass*=1.-AA(distanceToCorner,.009,w);
    float3 facade=concrete(float2(x,p.y),w);
    if(loft) {
        float brick=grid(x*142.+.5*floor(p.y*284.),p.y*284.,w*142.,w*284.,.029,.064);
        facade*=mix(float3(.68,.33,.20),float3(1.1,.71,.46),seed*3.)*(1.-brick*.34);
    }else if(!stone) {
        facade=mix(float3(.113,.143,.152),float3(.46,.47,.46),tower?.8:seed);
    }
    float ledge=AA(q.y-h.e.y+.016,.012,w);
    float seam=repeatLine(st.y-.142,.023,fy);
    float relief=repeatLine(st.x-.057,.038,fx);
    facade*=.805+.15*row+.126*id-.38*seam-.29*relief+.48*ledge+.27*course;
    if(tower)facade*=.8+.32*rib+.17*fillet;
    float stains=noise2(float2(x*54.,p.y*4.));
    float ageing=mix(.79+.365*stains,1.,smoothstep(.007,.035,w));
    float3 base=l*facade*ageing;
    // Parallax of partitions behind the pane: the mullion and the lit room
    // do not slide together when viewed obliquely.
    float2 look=float2(abs(n.x)>.5?rd.z:rd.x,rd.y);
    float2 room=uv+look*(.46/max(.19,cosine));
    float blinds=repeatLine(st.y*9.+id,.189,fy*9.)*step(.67,row);
    float blind=smoothstep(.28,.33,uv.y+.37*id);
    float off=step(.51,abs(room.x-.5));
    float furniture=AA(room.x-.41,.16,.06)*step(room.y,.43);
    float lamp=step(.91-.132*row,id)*step(.25,row);
    float inside=1.-smoothstep(.81,.987,abs(room.x-.5));
    float ceiling=smoothstep(.67,.82,room.y);
    float tubes=AA(room.y-.832,.032,fy)*AA(room.x-.5,.358,fx);
    float shades=repeatLine(st.x*6.+id,.185,fx*6.)*step(.73,id);
    float interior=(.072+.18*inside+.107*blind+.16*ceiling+1.7*tubes);
    interior*=.99-.44*blinds-.27*off-.215*furniture-.25*shades;
    float3 bulbs=mix(float3(.89,.72,.52),float3(1.33,.656,.238),row);
    float3 roomLight=bulbs*lamp*interior*.72;
    roomLight=mix(roomLight,bulbs*.018,smoothstep(.38,1.15,max(fx,fy)));
    float3 tint=mix(float3(.36,.58,.70),float3(.787,.79,.76),seed);
    float3 pane=.010*tint+.006*l+roomLight*(.55+.34*row);
    float blindsDown=1.-smoothstep(.39,.43,uv.y-(id-.58)*1.9);
    pane+=(.93-.49*blinds)*blindsDown*float3(.05,.047,.034)*(.21+l)*(.34+.73*row);
    float fresnel=.189+.61*fifth(1.-cosine);
    float range=1.-smoothstep(4.,12.,h.d);
    float3 r=reflect(rd,n);
    float3 env=mix(float3(.066,.12,.173),float3(.79,.82,.86),smoothstep(-.28,.42,r.y));
    if(range>.001 && glass>.008){
        float wobble=.012*(1.-smoothstep(.13,.75,fx));
        float3 dir=normalize(r+wobble*(float3(id-.5,row-.5,.3)+float3(uv.x,uv.y,uv.x)-.5));
        env=mix(env,reflected(p+n*.00027,dir,w,time,13,field),range);
    }
    float spec=pow(max(0.,dot(r,toSun())),690.)*sun;
    float3 reflection=tint*(env+beam()*spec*5.);
    pane=mix(pane,reflection,fresnel+.13*(tower?1.:seed));
    pane*=.63+.46*mix(id,.48,smoothstep(.21,.79,fx));
    pane*=1.-.66*repeatLine(st.x*2.,.028,fx*2.);
    float seal=max(repeatLine(st.y-.121,.021,fy),repeatLine(st.x-.069,.017,fx));
    float inset=1.-.44*seal-.24*AA(uv.y-.81,.067,fy);
    pane*=mix(inset,.907,smoothstep(.36,.87,max(fx,fy)));
    if(!loft){
        float fin=repeatLine(st.x*.125,.032,fx*.125)*step(.4,seed);
        float spandrel=repeatLine(st.y*.333333,.069,fy*.333333);
        glass*=1.-fin;
        pane=mix(pane,.046*tint+l*.020,spandrel*.62);
    }
    float3 color=mix(base,pane,glass);
    float frame=repeatLine(st.x-.957,.016,fx)*(.3+.7*step(.31,seed));
    float mullion=repeatLine(st.x-.974,.021,fx);
    float3 gilding=float3(.435,.373,.265);
    color*=1.-.38*mullion;
    color+=gilding*l*.43*frame;
    if(tower) {
        float strips=repeatLine(st.x*.125,.031,fx*.125);
        float wallLight=pow(sat(dot(toSun(),r)),21.);
        float3 glint=mix(float3(.65,.72,.81),gilding,sun);
        color=mix(color,glint*(l*.74+.58*wallLight*sun*beam()),strips);
        color*=1.-.58*repeatLine(st.y*.125,.031,fy*.125);
    }
    color+=l*.22*AA(q.y-h.e.y+.014,.002,w);
    color*=.57+.43*smoothstep(.018,.18,p.y);
    if(p.y<.19) {
        float plinth=AA(p.y-.048,.022,w);
        float storefront=AA(p.y-.119,.045,w);
        float col=repeatLine(x*10.,.1,w*10.);
        color=mix(color,facade*l*.72,max(plinth,storefront*col));
        float warm=smoothstep(.44,.68,rnd(float2(floor(x*5.),seed)));
        float ceiling=AA(p.y-.152,.002,w)*(1.-repeatLine(x*21.,.32,w*21.));
        float bars=repeatLine(x*26.,.034,w*26.);
        color*=1.-.75*storefront*bars;
        color+=float3(1.,.58,.24)*warm*(.062*storefront+1.28*ceiling)*(1.-col);
        color=mix(color,l*float3(.11,.07,.047),AA(p.y-.167,.01,w));
    }
    return color;
}

float3 ground(float3 p,float3 rd,float distance,float time,float px,DayMap field){
    float w=px*distance/max(.1,-rd.y);
    float2 c=floor(p.xz)+.5;
    float lane=min(abs(p.x),abs(p.x+18.));
    if(p.x> -18.&&p.x<0.)lane=min(lane,abs(p.z-20.));
    bool water=lane<.316||shore(c)<0.;
    float3 up=float3(0,1,0);
    float sun=visibility(p,up);
    if(!water){
        float2 s=abs(fract(p.xz+.5)-.5);
        float d=min(s.x,s.y),along=s.x<s.y?p.z:p.x;
        float path=smoothstep(.071,.086,d);
        float stripes=AA(d-.063,.002,w)+AA(d-.005,.0016,w)*repeatLine(along*7.,.27,w*7.);
        float3 albedo=concrete(p.xz,w)*(.155+.34*path)+.34*stripes;
        float park=smoothstep(.51,.68,noise2(p.xz*1.57));
        albedo=mix(albedo,float3(.049,.086,.023),park*path);
        return albedo*(ambient(up,.01)*.47+beam()*sun*toSun().y);
    }
    // Long canal swell plus capillary ripples. Normal bandwidth narrows
    // continuously toward grazing footprints to limit pinpoint shimmer.
    float2 q=p.xz;
    float2 s=float2(.0);
    float2 wind=float2(.61,.79);
    float wave=44.;
    float weight=.017;
    for(int j=0;j<6;j++){
        float a=dot(q,wind)*wave+time*sqrt(.151*wave);
        float b=sin(a);
        s+=cos(a)*wind*(weight/(1.+square(w*wave*.28)));
        q+=.34*b*wind/wave;
        wind=float2(-.62*wind.x-.785*wind.y,.785*wind.x-.62*wind.y);
        wave*=1.98;
        weight*=.98;
    }
    float ripple=(noise2(p.xz*float2(51.,149.)+time*.74)-.5)/(1.+w*63.);
    s+=ripple*float2(.042,.088);
    float3 n=normalize(float3(s.x,1.,s.y));
    float3 r=reflect(rd,n);
    r.y=max(.004,r.y);
    r=normalize(r);
    float cosine=sat(-dot(n,rd));
    float F=.021+.979*fifth(1.-cosine);
    float3 env=reflected(p+up*.00031,r,w*.55,time,26,field);
    float spec=pow(sat(dot(r,toSun())),1420.)*sun;
    float3 body=float3(.010,.027,.03)*(.52+.68*sun+.21*noise2(q*4.));
    float3 color=mix(body,env,F)+beam()*spec*(.41+F);
    float lit=noise2(p.xz*float2(7.,23.)+time*.35);
    color+=float3(.01,.021,.027)*lit*sun;
    color+=float3(.96,.71,.43)*pow(sat(dot(r,toSun())),61.)*.056*sun;
    if(lane>.36)color+=float3(.019,.054,.063)*(.45+.42*noise2(p.xz*.5));
    return color*(.76+.24*smoothstep(.0,.055,abs(lane-.27)));
}
float strokeDist(float2 p,float2 a,float2 b){
    float2 d=b-a;
    return length(p-a-d*clamp(dot(p-a,d)/dot(d,d),0.,1.));
}
// Italic, single-stroke outlines. Units are cap heights.
float letters(float2 p,float aa){
    p.x-=.24*p.y;
    int k=int(floor(p.x));
    if(k<0||k>6||abs(p.y-.5)>.7)return 0.;
    p.x=fract(p.x)-.12;
    float x=p.x,y=p.y;
    float a=strokeDist(p,float2(0,0),float2(0,1));
    float b=strokeDist(p,float2(0,1),float2(.68,1));
    float c=strokeDist(p,float2(0,0),float2(.68,0));
    float m=strokeDist(p,float2(0,.51),float2(.53,.51));
    float d=1.;
    if(k==0)d=min(a,min(b,m));
    if(k==1)d=min(a,c);
    if(k==2)d=min(strokeDist(p,float2(.35,.47),float2(.35,0)),strokeDist(float2(abs(x-.35),y),float2(0,.47),float2(.35,1)));
    if(k==3){
        float r=length(float2(max(0.,x-.434),abs(y-.5)-.25));
        d=min(a,abs(r-.25));
    }
    if(k==4)d=min(strokeDist(float2(abs(x-.35),y),float2(.35,0),float2(0,1)),
                 strokeDist(p,float2(.116,.31),float2(.584,.31)));
    if(k==5)d=min(a,min(b,c));
    if(k==6)d=min(a,strokeDist(float2(x,abs(y-.5)),float2(.10,0),float2(.66,.5)));
    return gate(d,.078,aa);
}
float3 wordmark(float3 col,float2 uv,float t,float px) {
    float alpha=smoothstep(.12,.48,t)*(1.-smoothstep(2.8,3.24,t));
    if(alpha<=0.)return col;
    float2 p=(uv-float2(-1.678,-.752))/.129;
    float aa=px/.129;
    float logo=letters(p,aa);
    p.x-=.24*p.y;
    float two=gate(abs(p.x-7.53)-.175,.105,aa)*gate(p.y-.5,.5,aa);
    col=mix(col,float3(1.,.86,.63),alpha*two);
    p.x+=.94;
    float stripes=gate(p.x-.4,.33,aa)*gate(p.y-.5,.5,aa)*repeatLine((p.x-.16)*4.,.31,aa);
    col=mix(col,float3(.98,.976,.944),alpha*logo);
    return mix(col,float3(.92,.59,.31),alpha*stripes);
}

// Integrate low aerosols up to the nearest surface. Stratification is fixed
// to film coordinates to prevent a new noise pattern on each playback frame.
// The exponential air column already includes ambient light. This is the
// directional correction for particles in shadow or struck by direct sun.
float3 shafts(float3 eye,float3 rd,float limit,float2 pixel,DayMap field) {
    if(eye.y>5.3 || limit<.04)return float3(0.);
    float span=min(limit,10.);
    float mu=dot(rd,toSun());
    float forward=.24+.011/pow(max(.033,1.038-mu),1.39);
    float offset=fract(52.982*fract(dot(pixel,float2(.06711056,.00583715))));
    float total=0.;
    for(int i=0;i<16;i++) {
        float t=(float(i)+offset)*span/16.;
        float3 p=eye+rd*t;
        float f=sunVisible(field,p);
        total+=(f-.36)*exp(-.177*t-.91*p.y);
    }
    float gain=(1.-smoothstep(2.1,5.3,eye.y))*smoothstep(.04,.33,limit);
    return float3(1.,.606,.29)*gain*span*forward*total*.068/16.;
}
// Film shoulder, then display encoding. Headroom=1 is also used by the
// sub-frame integrator, which accumulates in linear display light.
float3 picture(float2 pixel,constant float4 *f,DayMap field) {
    float2 size=f[0].xy;
    float high=min(size.y,size.x/2.12);
    float2 uv=(pixel-size*.5)*float2(2.,-2.)/high;
    if(abs(uv.y)>1.)return float3(0);
    float3 eye=f[1].xyz;
    float3 rd=normalize(f[2].xyz+f[1].w*(uv.x*f[3].xyz+uv.y*f[4].xyz));
    float px=f[1].w*2./high;
    float time=f[0].z;
    Hit h=castRay(eye,rd,72);
    float3 p=eye+h.d*rd;
    float3 col;
    if(h.kind==0.&&h.d>=100.)col=sky(eye,rd,time,true);
    else{
        col=h.kind==0.?ground(p,rd,h.d,time,px,field):architecture(p,rd,h,px,time,field);
        col=mist(col,eye,rd,h.d);
        if(h.d>46.)col=mix(col,sky(eye,rd,time,true),smoothstep(46.,93.,h.d));
    }
    col+=shafts(eye,rd,h.d,pixel,field);
    float exposure=mix(1.14,.813,smoothstep(.45,6.2,eye.y));
    float vignette=1.-.054*dot(uv,uv);
    float3 scene=max(col*vignette*exposure,0.);
    float3 c=scene;
    // Broad forward diffusion around the sun through humid air. The foreground
    // cuts the path off, so the darkest details under deck girders survive.
    float spread=dot(rd,toSun());
    float scatter=smoothstep(.766,.999,spread);
    float veil=.047*scatter*(1.-exp(-.63*h.d));
    c+=float3(1.,.61,.3)*veil;
    c=(c*(2.35*c+.035))/(c*(2.25*c+.64)+.185);
    c=pow(clamp(c,0.,1.),float3(.4545));
    float luma=dot(c,float3(.23,.69,.08));
    c=mix(float3(luma),c,.90);
    c=(c-.18)*1.055+.166;
    c+=float3(.004,.016,.023)*square(1.-sat(c.y));
    c*=float3(1.015,1.,.984);
    float grain=rnd(pixel+floor(time*24.)*float2(3.11,7.73))-.5;
    c+=grain*.012;
    if(time<3.25)c=wordmark(c,uv,time,2./high);
    float3 sdr=clamp(c*f[5].w,0.,1.);
    if(f[0].w<=0.)return sdr;
    float3 linear=select(pow((sdr+.055)/1.055,float3(2.4)),sdr/12.92,sdr<=float3(.04045));
    float peak=max(scene.x,max(scene.y,scene.z));
    float extra=(f[0].w-1.)*(1.-exp(-max(peak-.87,0.)*.58))*f[5].w;
    return linear+extra*scene/max(peak,.001);
}
struct ScreenVertex { float4 position [[position]]; };
vertex ScreenVertex vmain(uint index [[vertex_id]]) {
    float2 corner=float2(float((index<<1)&2u),float(index&2u));
    ScreenVertex v; v.position=float4(corner*2.-1.,0,1); return v;
}
fragment float sunDepth(ScreenVertex v [[stage_in]]) {
    return depthAt(v.position.xy);
}
fragment float4 fmain(ScreenVertex v [[stage_in]],constant float4 *frame [[buffer(0)]],
                      DayMap field [[texture(0)]]) {
    return float4(picture(v.position.xy,frame,field),1);
}
