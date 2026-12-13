#include <metal_stdlib>
using namespace metal;

// X and Z are measured in city blocks. One positive Y is one block up.
float rnd(float2 p) {
    float3 v=fract(float3(p.x,p.y,p.x)*float3(.1031,.11369,.13787));
    v+=dot(v,v.yzx+19.19);
    return fract((v.x+v.y)*v.z);
}
float square(float a) { return a*a; }
float glow(float d) {return 1./(1.+d*d);}
float gate(float x,float w,float px) {return 1.-smoothstep(w,w+px,abs(x));}
float repeatLine(float x,float w,float px) {
    float blur=clamp(px,.002,.499);
    float t=abs(fract(x+.5)-.5);
    float s=clamp((w+.5*blur-t)/blur,0.,min(1.,2.*w/blur));
    return mix(s,2.*w,smoothstep(.45,1.,px));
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
    h.d=d; h.c=center; h.e=extent; h.kind=kind;
    h.n=a.x>=max(a.y,a.z)?float3(-sign(inv.x),0,0):
        (a.y>=a.z?float3(0,-sign(inv.y),0):float3(0,0,-sign(inv.z)));
}
bool within(float3 d,float3 inv,float3 radius,float limit) {
    float3 a=d*inv, b=radius*abs(inv);
    float3 lo=a-b, hi=a+b;
    return max(0.,max(lo.x,max(lo.y,lo.z)))<=min(limit,min(hi.x,min(hi.y,hi.z)));
}
void landmark(float3 ro,float3 inv,thread Hit &h) {
    // Spire, set back in four stages. Two sides are different widths.
    if(within(float3(-9,9,47)-ro,inv,float3(2.01,9.01,2.01),h.d)) {
        box(ro,inv,float3(-9,6,47),float3(2,6,2),5.,h);
        box(ro,inv,float3(-9,13.25,47),float3(1.48,1.25,1.48),5.,h);
        box(ro,inv,float3(-9,15.3,47),float3(.57,.8,.57),5.,h);
        box(ro,inv,float3(-9,17,47),float3(.044,.9,.044),6.,h);
    }
    // The three ribs share the first pass's sixteenth-note spacing.
    if(within(float3(0,.3,0)-ro,inv,float3(.87,.31,.28),h.d)) {
        for(int i=-1;i<=1;i++){
            float z=.235*float(i);
            box(ro,inv,float3(0,.51,z),float3(.86,.075,.034),7.,h);
            box(ro,inv,float3(-.69,.25,z),float3(.046,.25,.034),7.,h);
            box(ro,inv,float3(.69,.25,z),float3(.046,.25,.034),7.,h);
        }
    }
}
void district(float2 cell,float3 ro,float3 inv,thread Hit &h) {
    float2 c=cell+.5;
    float x=c.x,z=c.y;
    // Two turning aprons and the base of the mast are open on every pass.
    if((abs(z-20.)<2.&&min(abs(x),abs(x+18.))<2.)||
       (abs(x+9.)<2.&&abs(z-47.)<2.))return;
    float a=rnd(cell), b=rnd(cell+13.73);
    float2 e=float2(.285+.13*b,.3+.11*a);
    if(abs(x)<1.||abs(x+18.)<1.){
        c.x+=sign(abs(x)<1.?x:x+18.)*.115;
        e.x=.285;
        if(abs(z)<1.&&abs(x)<1.){c.x=sign(x)*.878;e.x=.116;}
    }
    if(abs(z-20.)<1.){c.y+=sign(z-20.)*.13;e.y=.28;}
    if(abs(x+18.)<1.&&z>43.&&z<50.)return;
    float y=.38+3.15*a*a+.93*b;
    if(abs(x)<1.&&abs(z-29.)<1.)y=4.83;
    box(ro,inv,float3(c.x,.5*y,c.y),float3(e.x,.5*y,e.y),1.,h);
    if(b>.35) {
        float cap=.09+.21*b;
        box(ro,inv,float3(c.x,y+cap,c.y),float3(e.x*.7,cap,e.y*.76),2.,h);
        if(b>.88)box(ro,inv,float3(c.x,y+cap*2.+.17,c.y),float3(.012,.17,.012),6.,h);
    }
    // Trams and service bridges. Each span belongs to the cell it occupies.
    if((abs(x)<1.&&abs(z)>2.&&fmod(cell.y+96.,6.)==0.)||
       (abs(x+18.)<1.&&z<39.&&fmod(cell.y,5.)==1.)){
        float deck=.49+.64*rnd(float2(4,cell.y));
        box(ro,inv,float3(x,deck,z),float3(.5,.046,.102),3.,h);
    }
    if(abs(z-20.)<1.&&x< -5.&&x> -6.)
        box(ro,inv,float3(x,.77,z),float3(.118,.053,.5),3.,h);
}
Hit trace(float3 ro,float3 rd) {
    float3 inv=1./select(min(rd,float3(-.000001)),max(rd,float3(.000001)),rd>=float3(0));
    Hit h;
    h.d=rd.y<0.?min(75.,-ro.y*inv.y):75.;
    h.kind=0.; h.c=h.e=h.n=float3(0);
    landmark(ro,inv,h);
    float enter=0.;
    if(ro.y>5.8) {
        if(rd.y>=0.)return h;
        enter=(5.8-ro.y)*inv.y;
    }
    float2 cell=floor(ro.xz+enter*rd.xz);
    float2 way=sign(inv.xz);
    float2 span=abs(inv.xz);
    float2 edge=(cell-ro.xz+.5+.5*way)*inv.xz;
    for(int i=0;i<55;i++) {
        if(enter>h.d||ro.y+rd.y*enter>5.81)break;
        district(cell,ro,inv,h);
        if(edge.x<edge.y){enter=edge.x;edge.x+=span.x;cell.x+=way.x;}
        else {enter=edge.y;edge.y+=span.y;cell.y+=way.y;}
    }
    return h;
}
// Sunrise across the channel. The horizon stays registered when the eye banks.
float3 sky(float3 d,float dawn) {
    float3 sun=normalize(float3(.24,.115,-1.));
    float a=max(d.y,0.);
    float rim=exp(-6.*a);
    float facing=max(0.,dot(sun,d));
    float heat=dawn*pow(facing,6.);
    float3 col=mix(float3(.018,.004,.065),float3(.027,.018,.118),dawn);
    col+=mix(float3(.18,.043,.34),float3(.47,.23,.61),dawn)*rim;
    col+=float3(1.54,.31,.09)*heat*(.17+.83*rim);
    float p=length(d-sun);
    col+=dawn*float3(3.,1.2,.4)*(exp(-p*10.)*.5+1.-smoothstep(.045,.047,p));
    float layer=sin(d.y*123.+d.x*17.)+.35*sin(d.y*549.-d.z*47.)+.4*sin(d.y*78.-d.x*24.);
    col+=float3(.28,.126,.085)*rim*smoothstep(.7,1.6,layer)*(.15+heat);
    // A distant, continuous skyline. Quantize directions on a closed cylinder.
    if(d.y<.09) {
        float u=atan2(d.x,d.z)*81.48733;
        float silhouette=.009+.037*square(rnd(float2(floor(u),7)))+.009*step(.85,fract(u));
        float low=1.-smoothstep(silhouette-.002,silhouette+.003,d.y);
        float band=1.-smoothstep(-.205,-.025,d.y);
        col=mix(col,col*float3(.58,.61,.71)+float3(.045,.041,.069),low*.61);
        col=mix(col,float3(.096,.069,.19)+float3(.42,.122,.05)*heat,band);
    }
    return col;
}
// An occulting disc. Its inclined ring system crosses the near limb only.
// Evaluate against distant sky, keeping the apparent orbit out of local haze.
float3 orbit(float3 rd,float dawn) {
    float3 col=sky(rd,dawn);
    if(rd.y>.025) {
        float2 st=rd.xz*(147./(1.+rd.y));
        float seed=rnd(floor(st));
        float star=length(fract(st)-.5);
        col+=float3(.86,.96,1.4)*smoothstep(.96,1.,seed)*smoothstep(.025,.34,rd.y)
             *(.13*glow(8.*star)+.85*glow(star*26.));
    }
    float3 axis=normalize(float3(-1.,.33,.43));
    float z=dot(rd,axis);
    if(z<.62||rd.y<0.)return col;
    float3 right=normalize(cross(axis,float3(.42,1.,.12)));
    float2 q=float2(dot(rd,right),dot(rd,cross(right,axis)))/z;
    float r=length(q), d=r-.234;
    float disk=1.-smoothstep(-.001,.001,d);
    float3 coral=float3(2.3,.40,.16);
    float phase=.55+.45*q.x/max(.01,r);
    float3 planet=float3(.027,.011,.067)+float3(.26,.058,.1)*pow(min(1.,r/.234),4.)*phase;
    float3 c=mix(col,planet,disk)+coral*(glow(d*526.)+.35*glow(d*84.)+.08*glow(d*15.))*(.36+phase);
    float v=length(q*float2(1.,6.));
    float rings=smoothstep(.27,.31,v)*(1.-smoothstep(.49,.6,v));
    float dust=.22+.046*sin(v*860.)+.08*sin(v*216.)+.045*sin(v*71.);
    c+=float3(1.7,.95,.88)*(1.-disk*step(0.,q.y))*
       (dust*rings*(1.-gate(v-.425,.008,.003))+.42*gate(v-.483,.002,.002)+.26*gate(v-.62,.001,.002));
    return mix(col,c,smoothstep(.018,.22,rd.y));
}
float3 aqua(){return float3(.023,1.85,1.22);}
float3 ember(){return float3(2.75,.51,.053);}

// For six bars the rooftops trace a wave converging on the bridge. With the
// bass return, the wave reverses and rushes under the falling camera.
float3 roofPulse(float2 p,float t) {
    float eta=t-54.4;
    if(abs(eta)>10.)return float3(0);
    float phase=length(p)-abs(eta)*(eta<0.?5.8:7.2);
    float ripples=glow(phase*1.18)+.44*glow((phase-2.65)*1.65)+.21*glow((phase-5.3)*2.);
    float3 hue=mix(aqua(),float3(2.81,.15,.38),smoothstep(-1.3,.0,eta));
    return hue*ripples*(1.-smoothstep(6.5,10.,abs(eta)));
}

float3 wall(float3 p,float3 rd,Hit h,constant float4 *f,float px) {
    float3 n=h.n,q=p-h.c;
    float t=f[0].z, kick=f[2].w, bass=f[3].w, dawn=f[5].x;
    float seed=rnd(h.c.xz), w=px*h.d/max(.12,abs(dot(rd,n)));
    float3 sun=normalize(float3(.24,.23,-1.));
    float light=max(0.,dot(n,sun))*dawn;
    float lit=.23+.77*smoothstep(.05,3.8,p.y);
    float3 trim=mix(aqua(),float3(.96,.105,2.21),step(.67,seed));
    if(h.kind==7.) {
        float rib=h.e.x>.2?abs(q.x):abs(q.y);
        float axis=h.e.x>.2?q.y/.075:q.x/.046;
        if(abs(n.z)<.5)axis=q.z/.034;
        float stripe=gate(abs(axis)-.76,.084,w*14.);
        float panels=repeatLine(rib*5.,.029,w*5.);
        float grill=repeatLine(rib*53.+axis*.54,.24,w*53.);
        float signs=gate(abs(axis),.32,w*16.)*grill;
        float chase=exp(-fract(rib*2.-t*1.25)*9.);
        float3 gold=float3(2.25,.355,.026);
        float power=.042+stripe*2.1+signs*(.41+.95*chase)+.91*gate(axis,.035,w*5.);
        return float3(.17,.073,.032)+gold*power*(1.-.7*panels)*(1.+f[5].z);
    }
    if(h.kind==6.)return float3(.066,.087,.112)+float3(3.,.037,.014)*gate(q.y-h.e.y,.058,w)*(.25+.75*kick);
    if(h.kind==3.) {
        float along=h.e.x>.3?p.x:p.z;
        float truss=repeatLine(along*6.+q.y*6.,.107,w*7.);
        float lamps=gate(abs(q.y)-.038,.004,w)*(.15+kick);
        float3 steel=float3(.04,.089,.14)*(.31+.69*truss);
        if(n.y<-.5)return steel*.33+aqua()*.65*repeatLine(along*4.,.038,w*4.);
        float train=fract(along*.45+sign(h.c.z-10.)*t*.55);
        float cabin=step(.38,train)*gate(q.y,.022,w);
        float bars=repeatLine(along*12.+t*sign(h.c.z-10.)*14.66667,.11,w*12.);
        return steel+trim*(lamps+.1*(1.-truss))+float3(1.2,.71,.43)*cabin*(1.-bars);
    }
    if(n.y>.5) {
        float2 u=q.xz/h.e.xz;
        float edge=max(abs(u.x),abs(u.y));
        float joint=max(repeatLine(q.x*9.,.025,w*9.),repeatLine(q.z*10.,.025,w*10.));
        float2 ac=fract(p.xz*float2(5,8))-.5;
        float vents=gate(ac.x,.26,w*4.)*gate(ac.y,.24,w*6.)*(1.-smoothstep(.51,.77,edge));
        float3 roof=mix(float3(.024,.045,.096),float3(.105,.111,.21),dawn);
        roof*=.94-.23*joint-.5*vents;
        roof+=float3(.13,.088,.092)*light;
        float rim=gate(edge-.94,.027,w*1.9);
        roof+=trim*rim*(.026+.086*step(.74,seed));
        roof+=roofPulse(p.xz,t)*(.12+rim*.91);
        if(seed>.72&&h.kind!=5.){
            float circle=gate(length(u)-.57,.039,w*2.);
            float pad=max(gate(abs(u.x)-.24,.037,w*2.)*gate(u.y,.31,w),gate(u.y,.032,w)*gate(u.x,.25,w));
            roof+=float3(.38,.45,.5)*(pad+circle)*.43;
        }
        return roof;
    }
    float side=abs(n.x)>.5?q.z:q.x;
    float span=abs(n.x)>.5?h.e.z:h.e.x;
    float across=side/span;
    bool tower=h.kind==5.;
    float pitch=tower?9.:14.+floor(seed*5.)*2.;
    float bays=tower?11.:18.+floor(seed*6.)*3.;
    float2 id=float2(side*bays,p.y*pitch);
    float2 cell=floor(id);
    float2 uv=fract(id);
    float horizontal=repeatLine(id.y,.112,w*pitch);
    float vertical=repeatLine(id.x,.078,w*bays);
    float3 refl=reflect(rd,n);
    float gleam=pow(max(0.,dot(refl,sun)),55.)*dawn;
    float reflectSky=smoothstep(-.12,.53,refl.y);
    float3 glass=mix(float3(.011,.008,.025),float3(.068,.116,.248),reflectSky);
    glass*=.72+.65*dawn;
    glass+=float3(1.3,.46,.15)*gleam;
    // A broken reflection of the facing facades, narrowing toward the skyline.
    float street=abs(n.x)>.5?p.z:p.x;
    float mirror=street+(abs(n.x)>.5?refl.z:refl.x)*.55/max(.18,abs(dot(rd,n)));
    float shadow=rnd(float2(floor(mirror*1.3),h.c.z));
    glass*=.28+.72*smoothstep(.09,.14,refl.y-.35*shadow);
    glass+=aqua()*.045*repeatLine(mirror*3.,.075,w*5.);
    float verticals=repeatLine(side*3.6,.036,w*3.6);
    float3 alloy=mix(float3(.052,.054,.108),float3(.137,.114,.176),seed);
    alloy*=(.41+.36*dawn+1.2*light);
    float glassMask=(1.-horizontal)*(1.-vertical);
    if(seed<.33)glassMask*=1.-verticals;
    if(seed>.70)glassMask*=1.-repeatLine(id.y*.25,.047,w*pitch*.25);
    float3 outC=mix(alloy,glass,glassMask);
    float r=rnd(cell+floor(h.c.xz*7.));
    float row=rnd(float2(cell.y,h.c.x));
    float occupancy=.082+.32*row;
    float on=smoothstep(1.-occupancy,.99,r);
    float fade=smoothstep(.52,2.2,w*pitch);
    float blind=smoothstep(.12,.48,uv.y)*(1.-.62*step(.76,fract(uv.y*5.+r)));
    float desk=(step(.43,uv.y)+.3)*(1.-.67*gate(uv.x-r,.14,.04)*step(uv.y,.68));
    float3 lamp=mix(float3(.34,.82,.98),float3(1.45,.39,.33),step(.46,row));
    float wave=exp(-fract(street*.128+p.y*.18-t*.625)*14.);
    float energy=.21+.46*wave+.19*bass;
    float room=1.-.86*repeatLine(id.x*2.,.038,w*bays*2.);
    outC+=lamp*mix(on*blind*desk*room*glassMask,.28*occupancy,fade)*energy;
    float edge=1.-smoothstep(.88,.98,abs(across));
    outC=mix(alloy,outC,edge);
    float crown=gate(q.y-h.e.y+.032,.008,w);
    float rail=gate(abs(across)-.877,.01,w/span);
    outC+=roofPulse(p.xz,t)*(.027+.67*crown+.21*rail);
    if(tower){
        float spine=gate(abs(across)-.63,.009,w/span);
        float slices=repeatLine(p.y*.63,.033,w*.63);
        outC=outC*.6+float3(.02,.04,.058);
        outC+=aqua()*(spine*.93+rail*.51+verticals*.079+slices*.38+2.*crown);
        float sweep=exp(-fract(p.y*.16-t*.625)*13.);
        outC+=float3(2.,.14,.13)*gate(side,.048,w)*(.34+wave);
        float chevron=repeatLine((p.y+.57*abs(side))*.87,.09,w);
        outC+=aqua()*chevron*gate(across,.32,w)*(.23+1.6*sweep);
        outC+=float3(.75,.4,.18)*gate(abs(across)-.73,.03,w)*repeatLine(p.y*5.,.21,5.*w);
    } else {
        outC+=trim*(crown*(.09+.31*step(.7,seed))+rail*(.022+.25*step(.65,seed))*(.43+.7*wave));
        // Inset illuminated wayfinding panels with an asymmetric bar pattern.
        if(seed>.51&&p.y<1.65) {
            float pos=p.y-.69;
            float signX=across-.49;
            float panel=gate(signX,.18,w*3.)*gate(pos,.43,w);
            float2 tile=float2(signX*13.,pos*27.);
            float bars=repeatLine(tile.y,.14,w*27.)*step(.25,rnd(floor(tile)));
            float motif=repeatLine((abs(signX)+pos)*4.,.1,w*10.)*step(.5,fract(seed*21.));
            float litPanel=.022+.77*bars+.28*motif+.087*wave;
            outC=mix(outC,trim*litPanel,panel);
        }
    }
    float footing=gate(p.y-.107,.003,w)*gate(across,.76,.015);
    outC+=aqua()*footing*(.13+.29*kick);
    if(p.y<.27){
        float pier=repeatLine(street*9.,.093,w*9.);
        float band=gate(p.y-.2,.012,w);
        outC=outC*(.94-.68*pier)+trim*(.15*band+.073*exp(-p.y*14.));
        outC+=float3(.84,.46,.19)*gate(p.y-.068,.026,w)*gate(across,.66,.01)*(1.-pier)*.33;
    }
    return outC*(.56+.44*lit);
}
float3 aerial(float3 col,float dist,float3 rd,float3 eye,float dawn) {
    float3 fog=sky(normalize(float3(rd.x,.23,rd.z)),dawn);
    float thin=smoothstep(3.,19.,eye.y);
    float veil=exp(-dist*mix(.089,.021,thin));
    float3 mid=mix(fog*(.39-.15*thin),col,veil);
    if(dist>37.)mid=mix(mid,sky(rd,dawn),smoothstep(37.,73.,dist));
    return mid;
}
float3 hoops(float3 eye,float3 rd,float limit,constant float4 *f,float px);
float3 surface(float3 p,float3 rd,float dist,constant float4 *f,float px) {
    float x=p.x,z=p.z;
    float w=px*dist/max(.05,abs(rd.y));
    float t=f[0].z,kick=f[2].w,hat=f[4].w,dawn=f[5].x;
    float lane=abs(x)<abs(x+18.)?x:x+18.;
    bool across=abs(z-20.)<abs(lane)&&x> -21.&&x<3.;
    float u=across?z-20.:lane, v=across?x:z;
    float d=abs(u);
    float3 c=float3(.02,.019,.058)*(.8+.9*dawn);
    float seam=max(repeatLine(x*6.,.015,w*6.),repeatLine(z*8.,.016,w*8.));
    c*=1.-seam*.6;
    float wet=1.-smoothstep(.278,.32,d);
    float road=gate(d-.25,.003,w);
    float rails=gate(d-.218,.0025,w)+gate(d-.233,.0018,w);
    float dash=repeatLine(v*3.,.26,w*3.);
    float lights=repeatLine(v*5.,.064,w*5.);
    float3 strip=aqua()*(.3+.23*kick);
    float3 rose=float3(1.05,.088,2.33);
    float run=exp(-fract(v*.069-t*.625)*16.);
    float3 lineC=mix(strip,rose*.54,step(0.,u));
    c+=lineC*((road+rails)*(.51+.62*run)+(.3+hat)*lights*gate(d-.27,.017,w));
    c+=float3(.38,.57,.74)*gate(u,.0021,w)*dash;
    c+=float3(.025,.084,.14)*exp(-d*7.)*(.38+.6*kick);
    if(wet>0.&&dist<14.) {
        float rough=.008*sin(93.*z+4.*sin(x*18.))+.01*(rnd(floor(p.xz*float2(24.,117.)))-.5);
        float3 r=normalize(float3(rd.x+rough,abs(rd.y)+rough*.52,rd.z-rough*.5));
        Hit a=trace(p+float3(0,.0002,0),r);
        float3 reflection=a.kind>0.?wall(p+r*a.d,r,a,f,px*2.):orbit(r,dawn)*.75;
        if(dist<6.) {
            reflection+=hoops(p,r,min(a.d,8.-dist),f,px*2.)*(1.-smoothstep(3.,6.,dist));
        }
        float fresnel=.18+.56*square(1.-abs(rd.y));
        c+=reflection*wet*fresnel*(1.-.26*seam)*(1.-smoothstep(8.,14.,dist));
    }
    c+=ember()*.31*exp(-abs(z)*2.7)*gate(x,.6,.1);
    return c;
}
// Light in the mist above the three bridge spans. The closest part of each
// beam must be in front of the first opaque surface, or it stays occluded.
float3 beacons(float3 eye,float3 dir,float limit,constant float4 *f) {
    float3 col=float3(0);
    float kick=f[2].w, time=f[0].z;
    float denom=max(dot(dir.xz,dir.xz),.00001);
    float reach=-dot(eye.xz,dir.xz)/denom;
    if(reach>0.&&reach<limit+1.) {
        float3 p=eye+reach*dir;
        float2 q=p.xz;
        float radius=length(q);
        float fade=smoothstep(.45,1.2,p.y)*(1.-smoothstep(5.,10.,p.y));
        float aura=glow(radius*1.72)*fade;
        float beams=0.;
        for(int i=-1;i<=1;i++) {
            float2 u=eye.xz-float2(float(i)*.58,0.);
            float t=-dot(u,dir.xz)/denom;
            float d=length(u+t*dir.xz);
            float y=eye.y+t*dir.y;
            float mask=smoothstep(.51,.63,y)*(1.-smoothstep(2.,7.,y));
            beams+=smoothstep(0.,.09,t)*(glow(d*14.)+.18*glow(3.*d))*mask*(.43+.57*glow((y-fract(time*.625)*6.)*2.));
        }
        float aperture=smoothstep(-1.,.1,limit-reach)*smoothstep(0.,.8,reach);
        col+=ember()*(.125*aura+.79*beams)*(.76+.24*kick)*aperture;
    }
    float3 source=float3(0,.48,0)-eye;
    float t=dot(source,dir);
    if(t>0.&&t<limit+1.1) {
        float3 s=source-t*dir;
        float dy=length(s.yz);
        float d=length(float2(max(abs(s.x)-.7,0.),dy));
        float streak=glow(dy*12.)*glow(s.x*1.37);
        float halo=glow(3.*d);
        col+=float3(2.2,.31,.02)*(.34*halo+.58*streak)*(.71+f[5].z*.56)
            *smoothstep(0.,.31,t)*smoothstep(-1.1,-.25,limit-t);
    }
    float3 lamp=float3(-9,17.88,47)-eye;
    float l=dot(lamp,dir);
    if(l>0.&&l<limit+.26) {
        float3 s=lamp-l*dir;
        float d=length(s);
        col+=float3(1.97,.064,.032)*(.2+.8*kick)*(glow(12.*d)+.19*glow(2.*d));
    }
    return col;
}

// Split-level guide lights and passing traffic. Intersect a plane near the
// wet channel so parallax, the bank and the rush on pullout all agree.
float3 stream(float3 eye,float3 rd,float limit,constant float4 *f,float px) {
    float3 c=float3(0);
    float x=eye.x;
    bool crossway=abs(eye.z-20.)<2.&&x< -1.&&x> -17.;
    float lane=x< -9.?x+18.:x;
    float a=crossway?eye.z-20.:lane;
    float ray=crossway?rd.z:rd.x;
    if(abs(a)>=.288||abs(ray)<.0001||eye.y>2.1)return c;
    float t=(sign(ray)*.288-a)/ray;
    if(t<=0.||t>limit||t>12.)return c;
    float3 p=eye+t*rd;
    float u=crossway?p.x:p.z;
    float laneMask=crossway?smoothstep(1.,2.,min(-p.x,18.+p.x)):smoothstep(1.,2.,abs(p.z-20.));
    float clear=1.-smoothstep(.20,.288,abs(a));
    float v=p.y;
    float w=px*t;
    float fade=laneMask*clear*(1.-smoothstep(4.,12.,t))*(1.-smoothstep(1.2,2.1,eye.y));
    float motion=u*sign(ray)-f[0].z*.69;
    float3 color=ray>0.?float3(1.57,.092,2.65):aqua();
    float bracket=repeatLine(u*5.,.084,w*5.);
    float chase=exp(-fract(motion*.36)*34.);
    float light=gate(v-.043,.0012,w)*(.41+chase*1.6);
    float bloom=(.05+.14*chase)*glow((v-.043)*74.);
    float posts=bracket*gate(v-.022,.022,w);
    c=color*(light+bloom+.21*posts)*(.76+.24*f[2].w);
    float marks=gate(v-.073,.005,w)*repeatLine(u*.58,.041,w);
    c+=float3(.72,.91,1.33)*marks*(.5+f[4].w);
    // Moving rows of vehicle lights on two suspended levels.
    float h=.3+.24*step(.5,v);
    float trail=exp(-fract(motion*.159+floor(h*6.)*.31)*12.);
    c+=color*(gate(v-h,.004,w)+glow((v-h)*64.)*.27)*trail*2.;
    return c*fade;
}

// Split projection hoops are planes in city space. The descent stack is
// horizontal. The two canal runs are vertical. Test occlusion per ray.
float3 hoops(float3 eye,float3 rd,float limit,constant float4 *f,float px) {
    float3 col=float3(0);
    bool drop=eye.y>5.;
    bool west=eye.x< -9.;
    float side=eye.x+(west?18.:0.);
    float den=drop?rd.y:rd.z;
    if(abs(den)<.002)return col;
    if(drop){
        if(den>0.||abs(eye.x)>12.||abs(eye.z-30.)>13.)return col;
    }else if(eye.y>2.||abs(side)>2.)return col;
    float weight=drop?1.-smoothstep(9.,12.,max(abs(eye.x),abs(eye.z-30.))):
                      (1.-smoothstep(1.2,2.,eye.y))*(1.-smoothstep(.5,2.,abs(side)));
    if(weight<=0.)return col;
    float reach=drop?16.:11.;
    for(int i=0;i<6;i++){
        float k=float(i);
        float plane=drop?19.-k*2.5:(west?24.+k*2.16:(i<3?-10.+3.*k:4.+3.25*(k-3.)));
        float t=(plane-(drop?eye.y:eye.z))/den;
        if(t<=0.||t>=min(reach,limit))continue;
        float3 hit=eye+rd*t;
        float radius=drop?1.85-.132*k:.239;
        float2 p=drop?hit.xz-float2(0.,28.52+.095*(plane-6.)+.009*square(plane-6.)):
                         float2(hit.x+(west?18.:0.),hit.y-.257);
        p/=radius;
        float r=length(p);
        if(r<.64||r>1.32)continue;
        float a=atan2(p.y,p.x)*.15915494+k*.116;
        float w=clamp(px*t/(radius*abs(den)),.001,.15);
        float segment=fract(a*3.);
        float cut=smoothstep(.015,.034,segment)*(1.-smoothstep(.77,.79,segment));
        float bright=exp(-fract(a*3.-f[0].z*1.25)*7.);
        float core=gate(r-1.,.012,w)*min(1.,.029/w);
        float halo=glow((r-1.)*21.);
        float scale=gate(r-.919,.028,w)*repeatLine(a*60.,.22,w*10.);
        float rim=gate(r-1.092,.004,w)*gate(segment-.185,.141,.02);
        float3 tone=mix(aqua(),float3(1.68,.24,2.67),step(.5,fract(a+.13)));
        float power=(core*2.6+.36*halo+.34*scale)*cut*(.77+bright)+rim;
        col+=(tone*power+float3(2.2,1.1,.32)*gate(r-.98,.062,w)*gate(segment-.893,.018,.019))
             *(1.-smoothstep(.20,.31,abs(r-1.)))
             *smoothstep(.11,.54,t/radius)*(1.-smoothstep(reach*.56,reach,t))*(.64+.31*f[2].w);
    }
    return col*weight;
}

// Two aerial routes above the roof line. Use a common haze falloff across
// the two directions of travel. Their radii clear the central spire.
float3 transit(float3 eye,float3 dir,float limit,constant float4 *f,float px) {
    float3 col=float3(0);
    if(eye.y<4.||abs(dir.y)<.01)return col;
    for(int i=0;i<2;i++){
        float k=float(i);
        float t=(6.25+k*2.1-eye.y)/dir.y;
        if(t<=.08||t>=limit||t>59.)continue;
        float2 q=eye.xz+dir.xz*t-float2(-9.,47.);
        float r=length(q);
        float lane=r-14.-k*13.;
        if(abs(lane)>1.)continue;
        float w=px*t;
        float a=atan2(q.y,q.x)*.15915494;
        float track=gate(abs(lane)-.17,.021,w)*.19+gate(lane,.19,w)*.014;
        float3 light=float3(0);
        for(int j=-1;j<=1;j+=2) {
            float u=float(j);
            float v=lane-.09*u;
            float pulse=fract(a*(11.+12.*k)-u*f[0].z*.3125);
            float trail=exp(-pulse*6.)*smoothstep(.0,.018,pulse);
            float cars=repeatLine(pulse*18.,.32,w*2.);
            float intensity=glow(v*9.)*.21+gate(v,.031,w)*(.44+cars);
            light+=(j==1?float3(2.,.49,.16):float3(.23,.78,1.5))*intensity*trail;
        }
        float span=1.-smoothstep(23.,59.,t);
        col+=span*smoothstep(.18,1.,t)*(light+float3(.51,.36,.91)*track)
            *(1.-smoothstep(.66,1.,abs(lane)))*(.64+.22*f[3].w);
    }
    return col*smoothstep(4.,6.,eye.y);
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
    col=mix(col,float3(.18,1.,.82),alpha*two);
    p.x+=.94;
    float stripes=gate(p.x-.4,.33,aa)*gate(p.y-.5,.5,aa)*repeatLine((p.x-.16)*4.,.31,aa);
    col=mix(col,float3(.98,.976,.944),alpha*logo);
    return mix(col,float3(1.,.274,.39),alpha*stripes);
}
float3 picture(float2 pixel,constant float4 *f) {
    float2 size=f[0].xy;
    float high=min(size.y,size.x/2.12);
    float2 uv=(pixel-size*.5)*float2(2.,-2.)/high;
    if(abs(uv.y)>1.)return float3(0);
    float3 eye=f[1].xyz;
    float3 rd=normalize(f[2].xyz+f[1].w*(uv.x*f[3].xyz+uv.y*f[4].xyz));
    float px=f[1].w*2./high;
    float dawn=f[5].x;
    Hit h=trace(eye,rd);
    float3 p=eye+h.d*rd;
    float3 col;
    if(h.kind==0.&&h.d>=75.) col=orbit(rd,dawn);
    else {
        col=h.kind==0.?surface(p,rd,h.d,f,px):wall(p,rd,h,f,px);
        col=aerial(col,h.d,rd,eye,dawn);
    }
    col+=beacons(eye,rd,h.d,f);
    col+=stream(eye,rd,h.d,f,px);
    col+=hoops(eye,rd,h.d,f,px);
    col+=transit(eye,rd,h.d,f,px);
    float rad=dot(uv,uv);
    float vignette=1.-.076*rad;
    col=max(col*vignette,0.);
    float3 scene=col;
    col=(col*(2.27*col+.032))/(col*(2.13*col+.56)+.135);
    col=pow(clamp(col,0.,1.),float3(.4545));
    float grain=rnd(pixel+floor(f[0].z*24.)*float2(3.11,7.73))-.5;
    col+=grain*.016;
    if(f[0].z<4.6)col=wordmark(col,uv,f[0].z,2./high);
    float3 sdr=clamp(col*f[5].w,0.,1.);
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
fragment float4 fmain(ScreenVertex v [[stage_in]],constant float4 *frame [[buffer(0)]]) {
    return float4(picture(v.position.xy,frame),1);
}
