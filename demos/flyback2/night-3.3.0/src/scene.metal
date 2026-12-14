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
// The low three bits choose which product is fused with the subtraction
// on X/Y/Z. For a shared center the old shader first formed t, for the
// other axes it formed the radius first. Preserve those choices at ties.
// 8 denotes an infill slab, 9 and 12 the two roof rims, 16 a podium trim.
// 25 is a supply trunk. 32 and 40 mark the deck and web of the same bridge.
// Keep their small offsets separate from the ray origin until tracing.
struct Hit { float d; float3 n,c,e; float kind; };
void surface(float3 ro,float3 inv,float3 center,float3 extent,float kind,thread Hit &h,
             float3 a,float3 b,float d) {
    // The opaque portion of a balustrade or a crown stays inside its
    // capture box. Use the same openings for daylight, mirrors and the eye.
    if(kind==4.) {
        // One envelope per stack. Intersect just the next floor slab in
        // the ray's direction, also for rays starting behind a handrail.
        float stop=min(b.x,min(b.y,b.z));
        float start=max(d,.00005);
        if(stop<start)return;
        float floors=15.+floor(4.*rnd(center.xz));
        float y=ro.y+start/inv.y, dir=sign(inv.y);
        float band=floor((y+.003)*floors)/floors;
        float above=y-band;
        float3 pos=ro+d/inv-center;
        float across=a.x>a.z?pos.z:pos.x;
        bool side=d>.00005&&d>a.y;
        if(side&&above>.003&&above<.021&&band>center.y-extent.y&&
           (above>.019||above<.008||abs(fract(across*86.)-.5)<.051)) {
            kind=9.;
        } else {
            if(dir>0.&&above>.003)band+=1./floors;
            float at=(band-ro.y-.003*dir)*inv.y;
            if(at>d){d=at;a.y=at;}
            if(d<.00005||d>=h.d||d>stop||band<center.y-extent.y||band>center.y+extent.y)return;
            kind=8.;
        }
    }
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
void box(float3 ro,float3 inv,float3 center,float3 extent,float kind,thread Hit &h,float mask=0.) {
    if(mask==16.)center.y-=.006;
    if(mask==25.)center.y+=.013;
    if(mask==12.||mask==9.)center.y+=.009;
    float3 t=(center-ro)*inv;
    float3 r=abs(inv)*extent;
    float3 a=t-r;
    float d=max(a.x,max(a.y,a.z));
    if(d>=h.d||(d<.00005&&kind!=4.))return;
    float3 b=t+r;
    if(d>min(b.x,min(b.y,b.z)))return;
    surface(ro,inv,center,extent,kind,h,a,b,d);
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

bool groupHit(float3 d,float3 inv,float3 radius,float limit,float m) {
    float3 a=d*inv, b=radius*abs(inv);
    bool3 choose=(int(m)&int3(1,2,4))!=int3(0);
    float3 lo=select(fma(d,inv,-b),fma(-abs(inv),radius,a),choose);
    float3 hi=select(fma(d,inv,b),fma(abs(inv),radius,a),choose);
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
            // Include the blade piers (+.047) and plant decks (ht+.063).
            if(!within(o-ro,inv,float3(r+.052,.5*ht+.07,r+.052),h.d))continue;
            box(ro,inv,o,float3(r,.5*ht,.67*r),5.,h);
            box(ro,inv,o,float3(.67*r,.5*ht,r),5.,h);
            box(ro,inv,o,float3(.883*r,.5*ht,.883*r),5.,h);
            // Recessed plant decks, parapet flashings and blade piers.
            float3 ledge=float3(-9.,ht-.060,47.);
            box(ro,inv,ledge,float3(r+.019,.066,.67*r+.019),2.,h);
            box(ro,inv,ledge,float3(.67*r+.019,.066,r+.019),2.,h);
            box(ro,inv,ledge,float3(.883*r+.019,.066,.883*r+.019),2.,h);
            for(int j=-1;j<=1;j+=2) {
                float s=float(j);
                float3 u=o+float3(s*.632*r,0.,0.);
                float3 v=o+float3(0.,0.,s*.632*r);
                box(ro,inv,u,float3(.023,.5*ht,r+.047),8.,h);
                box(ro,inv,v,float3(r+.047,.5*ht,.023),8.,h);
                float3 plant=ledge+float3(s*(r-.139),.094,.077);
                box(ro,inv,plant,float3(.047,.029,.32*r),2.,h);
                box(ro,inv,plant+float3(.059,-.014,0.),float3(.011,.016,.48*r),9.,h);
            }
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

// City layout and dimensions match city.h. Out-of-grid rays re-run the reference.
// Each lot contains its boxes in the original intersection order. A negative
// type marks a broad-phase test. Its magnitude is the length of that subtree.
struct Shape { float4 center, extent; };
struct Builder { Shape items[64]; uint count; };
struct City { uint4 index[256*320]; Shape items[327680]; };
void emit(float3 center,float3 extent,float kind,thread Builder &h,float flags=0.) {
    if(h.count<64)h.items[h.count]=Shape{float4(center,kind),float4(extent,flags)};
    ++h.count;
}
void endGroup(uint i,thread Builder &h) {
    if(i<64)h.items[i].center.w=-float(h.count-i);
}
// The generator and the reference tracer use the same model. The tracer
// checks a group immediately. The builder records it and expands all members.
bool beginGroup(float3 ro,float3 inv,float3 c,float3 e,thread Hit &h,thread uint &id,float mask=0.) {
    id=0;
    return nearQuay(c-ro,inv,e,h.d);
}
bool beginGroup(float3 ro,float3 inv,float3 c,float3 e,thread Builder &h,thread uint &id,float mask=0.) {
    id=h.count;
    emit(c,e,-1.,h,mask);
    return true;
}
void endGroup(uint i,thread Hit &h) {}
void box(float3 ro,float3 inv,float3 c,float3 e,float kind,thread Builder &h,float mask=0.) {
    emit(c,e,kind,h,mask);
}
void coolingUnit(thread float3 &unit,float w,float j,float x,thread Builder &h) {
    unit.x=fma(w,.501*j,x);
}
void coolingUnit(thread float3 &unit,float w,float j,float x,thread Hit &h) {}

template<typename Target>
void district(float2 cell,float3 ro,float3 inv,thread Target &h) {
    uint quayGroup,buildingGroup,roofGroup;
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
    if(z> -27.&&x>6.&&abs(z-17.)>2.&&bank< -1.25&&rnd(cell+32.51)>.974) {
        box(ro,inv,float3(x,.025,z),float3(.089,.025,.35),9.,h);
        box(ro,inv,float3(x,.062,z+.241),float3(.084,.044,.084),8.,h);
        box(ro,inv,float3(x,.059,z-.091),float3(.078,.026,.235),7.,h);
    }
    if(bank<0.||(abs(x+9.)<2.&&abs(z-47.)<2.))return;
    if((north||east)&&!corner&&beginGroup(ro,inv,float3(x,.115,z),float3(.5,.118,.5),h,quayGroup)){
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
        endGroup(quayGroup,h);
    }
    if(!north&&abs(x)<4.&&abs(z)>2.&&fmod(cell.y+96.,6.)==0.){
        float deck=.49+.34*rnd(float2(4,cell.y));
        box(ro,inv,float3(x,deck,z),float3(.5,.025,.11),3.,h,32.);
        box(ro,inv,float3(x,deck-.043,z),float3(.5,.018,.081),7.,h,40.);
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
                box(ro,inv,float3(lo.x+.44*gap.x,l*.5,z-.083),float3(.43*gap.x,l*.5,.24+.084*b),1.,h,8.);
            if(gap.y>.14&&a>.27)
                box(ro,inv,float3(c.x,l*.36,lo.y+.48*gap.y),float3(e.x,.36*l,.47*gap.y),1.,h);
            y*=.53+.47*smoothstep(.3,.95,zone);
        }
        // The second broad phase also covers parapets, projecting floors
        // and the highest antenna. The audit captures the full envelope.
        if(beginGroup(ro,inv,float3(c.x,.5*y+.22,c.y),float3(e.x+.04,.5*y+.23,e.y+.04),h,buildingGroup)){
            bool quay=north||east;
            float style=rnd(c);
            float podium=0.;
            if(a>.62){
                podium=min(y*.48,.16+.45*r);
                box(ro,inv,float3(c.x,.5*podium,c.y),float3(e.x,.5*podium,e.y),1.,h);
                if(quay)box(ro,inv,float3(c.x,podium,c.y),float3(e.x+.004,.008,e.y+.004),8.,h,16.);
                e*=float2(.72+.24*r,.61+.32*b);
            }
            // Offset upper floors preserve shafts of daylight between slabs.
            float mid=y;
            if(y>1.09&&style>.33){
                mid=y*(.58+.27*r);
                box(ro,inv,float3(c.x,.5*mid,c.y),float3(e.x,.5*mid,e.y),1.,h);
                float2 setback=e*float2(.09+.22*b,.09+.32*a);
                c+=setback*float2(1.5*r-.76,.86-1.76*b);
                e-=setback;
            }
            // A few of the wider towers have a clear deck in lieu of rooftop
            // cooling units. Only the topmost storey can receive a landing pad.
            bool medical=cell.x==1.&&cell.y==27.;
            bool pad=min(e.x,e.y)>.207&&(medical||(y>1.25&&rnd(c-9.87)<.049));
            box(ro,inv,float3(c.x,.5*y,c.y),float3(e.x,.5*y,e.y),pad?14.:1.,h,5.);
            if(quay) {
                float2 margin=.498-abs(c-cell-.5)-e;
                float2 overhang=min(min(float2(.023),e*.12),margin);
                float start=mid<y?mid:podium;
                float floors=15.+floor(4.*rnd(c));
                start=(floor(max(.16,start+.007)*floors)+1.)/floors-.005;
                float end=floor((y-.021)*floors)/floors+.022;
                if(style>.305&&style<.735&&end>start+.01) {
                    box(ro,inv,float3(c.x,.5*(end+start),c.y),
                               float3(e.x+overhang.x,.5*(end-start),e.y+overhang.y),4.,h,5.);
                }else{
                    // Narrow pilasters and the shadow of the shop canopy.
                    float2 facade=c;
                    if(north)facade.x-=sign(abs(x)<1.?x:x+18.)*e.x;
                    else facade.y-=sign(z-20.)*e.y;
                    float2 span=north?float2(.014,e.y*.928):float2(e.x*.928,.014);
                    box(ro,inv,float3(facade.x,min(.17,y-.012),facade.y),float3(span.x,.006,span.y),9.,h);
                    for(int j=-1;j<=1;j+=2) {
                        float2 axis=north?float2(0.,1.):float2(1.,0.);
                        float2 pier=facade+axis*e*float(j)*.822;
                        box(ro,inv,float3(pier.x,.5*y,pier.y),float3(.011,.5*y,.011),8.,h);
                    }
                }
            }
            if(!pad&&r>.12&&beginGroup(ro,inv,float3(c.x,y+.22,c.y),float3(e.x,.23,e.y),h,roofGroup,5.)){
                // Service core, independent cooling banks, supply trunks and mast.
                float cap=.024+.066*b;
                float2 top=c+e*float2(r-.5,.2+.38*b)*.76;
                box(ro,inv,float3(top.x,y+cap,top.y),float3(e.x*(.25+.19*r),cap,e.y*(.15+.22*a)),2.,h);
                if(r>.74) {
                    box(ro,inv,float3(top.x,y+cap*2.+.024,top.y),float3(.014,.025,.014),9.,h);
                    box(ro,inv,float3(top.x,y+cap*2.+.102,top.y),float3(.0037,.102,.0037),6.,h);
                    box(ro,inv,float3(top.x,y+cap*2.+.201,top.y),float3(.0061,.006,.0061),6.,h);
                }
                if(quay||a>.55){
                    float3 run=float3(c.x,y+.013,c.y-e.y*.301);
                    box(ro,inv,float3(run.x,y,run.z),float3(e.x*.79,.013,.014),9.,h,25.);
                    box(ro,inv,float3(top.x,y+.014,c.y),float3(.016,.014,e.y*.367),8.,h);
                    for(int j=-1;j<=1;j++) {
                        float3 unit=run+float3(e.x*.501*float(j),.018,-e.y*.29);
                        coolingUnit(unit,e.x,float(j),run.x,h);
                        box(ro,inv,unit,float3(e.x*.183,.031,e.y*.219),2.,h);
                        if(quay)box(ro,inv,unit+float3(0.,.032,0.),float3(e.x*.14,.005,e.y*.163),9.,h);
                    }
                }
                if(quay) {
                    for(int j=-1;j<=1;j+=2) {
                        float s=float(j);
                        box(ro,inv,float3(c.x+s*(e.x-.005),y,c.y),float3(.005,.01,e.y),8.,h,12.);
                        box(ro,inv,float3(c.x,y,c.y+s*(e.y-.005)),float3(e.x,.01,.005),8.,h,9.);
                    }
                }
                endGroup(roofGroup,h);
            }
            endGroup(buildingGroup,h);
        }
    }
    if((abs(x)<1.&&abs(z)>2.&&fmod(cell.y+96.,6.)==0.)||
       (abs(x+18.)<1.&&z<39.&&fmod(cell.y,5.)==1.)){
        float deck=.49+.34*rnd(float2(4,cell.y));
        float post=x-sign(abs(x)<1.?x:x+18.)*.106;
        box(ro,inv,float3(post,.5*(deck-.06),z),float3(.019,.5*(deck-.06),.047),8.,h);
        box(ro,inv,float3(x,deck,z),float3(.5,.025,.11),3.,h,32.);
        box(ro,inv,float3(x,deck-.043,z),float3(.5,.018,.081),7.,h,40.);
        box(ro,inv,float3(x,deck+.036,z-.104),float3(.5,.012,.005),8.,h);
        box(ro,inv,float3(x,deck+.036,z+.104),float3(.5,.012,.005),8.,h);
    }
    if(east&&x< -5.&&x> -6.) {
        box(ro,inv,float3(x,.25,z-sign(z-20.)*.106),float3(.057,.25,.021),8.,h);
        box(ro,inv,float3(x,.57,z),float3(.124,.03,.5),3.,h);
        box(ro,inv,float3(x,.52,z),float3(.086,.02,.5),7.,h);
    }
}

kernel void makeCity(device City &city [[buffer(0)]],device atomic_uint *counter [[buffer(1)]],
                     uint2 xy [[thread_position_in_grid]]) {
    // Subtract in integer space so the compiler cannot fold the origin into rnd.
    float2 cell=float2(int2(xy)-int2(144,144));
    Builder h; h.count=0;
    district(cell,float3(0),float3(0),h);
    uint base=atomic_fetch_add_explicit(counter,h.count,memory_order_relaxed);
    if(h.count>64||base+h.count>327680) {
        atomic_store_explicit(counter+1,1u,memory_order_relaxed);
        return;
    }
    float top=0.;
    for(uint i=0;i<h.count;i++){
        Shape shape=h.items[i];
        city.items[base+i]=shape;
        top=max(top,shape.center.y+shape.extent.y);
    }
    city.index[xy.x+256*xy.y]=uint4(base,base+h.count,as_type<uint>(top+.002),0u);
}

// Used unchanged for the moon map and for ambiguous intersections.
Hit referenceRay(float3 ro,float3 rd,int steps) {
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
        // Upper bound for the two height laws, including rooftop gear.
        // The high north pair and the eastern cable-stayed bridge are exceptions.
        // Keep the bound's hash separate from building generation. Use the
        // global maximum near a possible wrap at the fract discontinuity.
        float a=rnd(floor(cell)), a3=a*a*a;
        float top=max(.88+4.36*a3,1.24+2.5*a3);
        float2 c=cell+.5;
        if(a<.01||(abs(c.x)<1.&&abs(c.y-29.)<1.))top=5.3;
        if(c.y==17.5&&abs(c.x-18.)<5.)top=max(top,1.76);
        if(within(float3(c.x,.5*top,c.y)-ro,inv,float3(.54,.5*top+.01,.54),h.d))
            district(cell,ro,inv,h);
        if(edge.x<edge.y){enter=edge.x;edge.x+=span.x;cell.x+=way.x;}
        else {enter=edge.y;edge.y+=span.y;cell.y+=way.y;}
    }
    return h;
}

void lotBox(float3 ro,float3 inv,float3 center,float3 extent,float kind,thread Hit &h,float mask,thread bool &uncertain) {
    float3 diff=center-ro;
    if(mask==8.)diff.z=(floor(center.z)+.5-ro.z)-.083;
    if(mask>=9.&&mask<32.){
        float off=mask<16.?.009:mask==25.?.013:-.006;
        diff.y=center.y+(off-ro.y);
        center.y+=off;
    }
    if(mask>=32.){
        float random=rnd(float2(4.,floor(center.z)));
        float off=mask==32.?.49:.447;
        diff.y=fma(.34,random,(off-ro.y));
    }
    float3 t=diff*inv;
    float3 r=abs(inv)*extent;
    bool3 choose=(int(mask)&int3(1,2,4))!=int3(0);
    float3 a=select(fma(diff,inv,-r),fma(-abs(inv),extent,t),choose);
    float d=max(a.x,max(a.y,a.z));
    float3 b=select(fma(diff,inv,r),fma(abs(inv),extent,t),choose);
    float farD=min(b.x,min(b.y,b.z));
    // A near tangent or an ambiguous normal can change the visible material.
    // Retry the entire ray in the original order for those rare cases.
    float eps=.00001*(1.+d);
    if(d>min(farD,h.d)+eps||(d<.00005-eps&&kind!=4.))return;
    float middle=max(min(a.x,a.y),min(max(a.x,a.y),a.z));
    if(d+eps>farD||d-middle<eps||abs(d-.00005)<eps)uncertain=true;
    // Coplanar service parts and thin bridge railings retain the original tie order.
    if(abs(d-h.d)<eps&&(kind==2.||kind==9.||(kind==8.&&h.kind==3.)))uncertain=true;
    if(d>farD||d>=h.d||(d<.00005&&kind!=4.))return;
    surface(ro,inv,center,extent,kind,h,a,b,d);
}
void intersectLot(int2 cell,float3 ro,float3 inv,thread Hit &h,device const City &city,thread bool &uncertain) {
    int2 xy=cell+int2(144,144);
    if(any(uint2(xy)>=uint2(256,320))){uncertain=true;return;}
    uint4 list=city.index[xy.x+256*xy.y];
    float top=as_type<float>(list.z);
    if(!within(float3(float(cell.x)+.5,.5*top,float(cell.y)+.5)-ro,inv,float3(.54,.5*top+.01,.54),h.d))return;
    uint i=list.x;
    while(i<list.y){
        Shape shape=city.items[i];
        float k=shape.center.w;
        if(k<0.){
            if(!groupHit(shape.center.xyz-ro,inv,shape.extent.xyz,h.d,shape.extent.w)){
                i+=uint(-k);continue;
            }
        }else lotBox(ro,inv,shape.center.xyz,shape.extent.xyz,k,h,shape.extent.w,uncertain);
        ++i;
    }
}
Hit castRay(float3 ro,float3 rd,int steps,device const City &city) {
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
    bool redo=false;
    for(int i=0;i<steps;i++) {
        if(enter>h.d||ro.y+rd.y*enter>5.51)break;
        bool uncertain=false;
        intersectLot(int2(cell),ro,inv,h,city,uncertain);
        redo=redo||uncertain;
        if(edge.x<edge.y){enter=edge.x;edge.x+=span.x;cell.x+=way.x;}
        else {enter=edge.y;edge.y+=span.y;cell.y+=way.y;}
    }
    if(redo)return referenceRay(ro,rd,steps);
    return h;
}

// The original depth atlas is now aligned with the moon. The city and
// light are static over the flight. The lens light is evaluated separately.
float2 solarSlope(){return float2(-.28,.193);}
float3 toSun(){return normalize(float3(solarSlope(),-1.));}

// Coordinates invariant along the moonlight vector. Film plane spans 58 blocks
// across and 26 up in this sheared projection. Every pixel stores a world z,
// the first opaque intercept seen from the moon. The atlas is built only once.
using DayMap=texture2d<float,access::read>;
float depthAt(float2 pixel){
    float2 xy=pixel*float2(58./4096.,26./2048.)-float2(38.,4.);
    float3 o=float3(xy+solarSlope()*36.,-36.);
    Hit h=referenceRay(o,-toSun(),144);
    return h.kind==0.?124.:o.z-toSun().z*h.d;
}
float sunVisible(DayMap field,float3 p) {
    float2 q=(p.xy+solarSlope()*p.z+float2(38.,4.))*float2(4096./58.,2048./26.);
    if(q.x<0.||q.x>=4096.||q.y<0.||q.y>=2048.)return 1.;
    float z=field.read(uint2(q)).x;
    return smoothstep(-.032,.012,z-p.z);
}
float3 beam(){return float3(.069,.096,.156);}
float sat(float x){return clamp(x,0.,1.);}
float fifth(float x){return x*x*x*x*x;}
float2 turn(float2 p){return float2(1.68*p.x-1.24*p.y,1.24*p.x+1.68*p.y)+9.21;}
// Airglow and reflected city light. A clear atmosphere has no cloud volume.
float3 airLight(float3 d) {
    float y=max(0.,d.y);
    float land=smoothstep(-.93,.36,d.z);
    float town=.64+.36*noise2(d.xz*5.6);
    float3 air=mix(float3(.003,.007,.018),float3(.012,.024,.055),exp(-y*3.4));
    return air+mix(float3(.026,.018,.014),float3(.071,.044,.029),land)*town*exp(-y*9.4);
}
// Equal-area hemisphere. The stars live on the celestial sphere, independent
// of the eye and frame number. The only animated property is flux.
float3 stars(float3 eye,float3 d,float time,float px) {
    if(d.y<.075)return float3(0.);
    float offshore=smoothstep(13.,24.,-eye.z)*smoothstep(.13,.85,-d.z);
    float climb=smoothstep(1.5,11.,eye.y);
    float dark=max(.89*offshore,.67*climb);
    float altitude=smoothstep(.075,.477,d.y);
    float contrast=altitude*(.169+.831*dark);
    if(contrast<.015)return float3(0.);
    float moonloss=1.-.94*smoothstep(.957,.998,dot(d,toSun()));
    float limit=(.012+.169*dark)*altitude*moonloss;
    float2 q=d.xz*23./sqrt(1.+d.y);
    float2 cell=floor(q);
    float aperture=.00035;
    float area=square(aperture)+square(.365*px);
    float elevation=smoothstep(.027,.37,d.y);
    float3 c=float3(0.);
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        float2 g=cell+float2(i,j);
        float mag=rnd(g+.337);
        if(mag>limit)continue;
        float2 star=g+float2(rnd(g-7.8),rnd(g+52.4));
        float2 delta=(star-q)/23.;
        if(dot(delta,delta)>17.*area)continue;
        float2 disc=star/23.;
        float h=1.-dot(disc,disc);
        float3 v=float3(disc.x*sqrt(1.+h),h,disc.y*sqrt(1.+h));
        float r2=dot(d-v,d-v);
        float amp=.0058/(.007+pow(mag,1.28));
        amp*=1.-smoothstep(.42*limit,limit,mag);
        float hue=rnd(g-36.3);
        float3 tint=mix(float3(.69,.831,1.),float3(1.,.922,.83),hue);
        tint=mix(tint,float3(1.,.56,.34),smoothstep(.856,.994,hue)*.74);
        float phi=6.283185*rnd(g+6.7);
        float n=.50*sin(time*(9.1+phi)+32.*mag)+.31*sin(time*(23.2+phi)+phi)+.19*cos(time*(37.+phi)+22.*hue);
        float flicker=1.+(.159-.082*elevation)*n;
        float psf=exp(-.5*r2/area)*square(aperture)/area;
        c+=tint*amp*psf*flicker;
    }
    return c*contrast*moonloss;
}
// The high country is a continuous height field beyond the city. Long folds
// run inland from a broken coast. Erosion narrows the ridges at high elevation.
float fold(float2 q) {
    return 1.-abs(noise2(q)*2.-1.);
}
float reliefMap(float2 xz){
    float2 q=(xz+float2(.0,36.))*float2(.013,.016);
    float weathering=noise2(q*.58+31.4);
    float range=max(-xz.x-73.,max(xz.y-121.,xz.x-146.));
    float coast=smoothstep(-20.,135.,range+86.*(weathering-.48));
    float slope=smoothstep(-202.,-47.,xz.y+32.*weathering);
    float2 p=q+float2(.75,.34)*noise2(q*.81);
    float f=.55*fold(p)+.45*noise2(.79*p+1.8);
    p=turn(p);
    f+=.445*fold(p); p=turn(p);
    f+=.24*fold(p); p=turn(p);
    f+=.115*fold(p); p=turn(p);
    f+=.068*fold(p); p=turn(p);
    f+=.034*fold(p); p=turn(p);
    f+=.017*fold(p);
    float high=.17+.68*weathering+.23*noise2(q*.26);
    return (2.4+41.*high*f*.544*(.53+.47*f*.544))*slope*coast;
}
float3 skyline(float3 eye,float3 d,float3 c,float3 haze,float t,bool detailed) {
    float2 dir=d.xz/max(.0001,length(d.xz));
    float dip=sqrt(max(.0,2.*eye.y/98000.));
    float altitude=d.y+dip;
    float sea=1.-smoothstep(-.0011-.29*dip,.0011+.29*dip,altitude);
    float3 ocean=mix(float3(.005,.012,.022),haze,.35*exp(min(0.,altitude)*9.));
    if(sea>.0&&eye.y>1.&&dir.y<-.89){
        float da=length(dir-normalize(toSun().xz));
        float phase=noise2(eye.xz+dir*53.+float2(d.y*112.,d.y*732.-t*.55));
        float lobe=exp(-square(da/.063)-square((d.y+toSun().y)*6.2));
        ocean+=float3(.032,.049,.064)*lobe*(.21+1.86*phase*phase)*smoothstep(.89,.98,-dir.y);
    }
    c=mix(c,ocean,sea);
    if(d.y<-.27||d.y>.212||dir.y<-.965||!detailed)return c;
    // Fixed horizontal sampling avoids view-dependent edges on the ridge.
    float3 scan=d/max(.001,length(d.xz));
    float previous=63.;
    float previousGap=eye.y+scan.y*previous;
    bool deferred=false;
    float3 prev=eye;
    for(int i=0;i<39;i++){
        float j=float(i);
        float range=64.+j*(2.85+.268*j);
        float3 pos=eye+scan*range;
        if(pos.y>48.||pos.y<-4.)break;
        float2 q=(pos.xz+float2(.0,36.))*float2(.013,.016);
        float weathering=noise2(q*.58+31.4);
        float bound=max(-pos.x-73.,max(pos.z-121.,pos.x-146.))+86.*(weathering-.48);
        // f <= 1.919, high <= .4+.68*weathering. Bound the relief
        // before its seven folds. A skipped sample can still be the
        // previous endpoint for interpolation, so keep its exact position.
        float cap=(2.5+44.*(.4+.68*weathering))*smoothstep(-20.,135.,bound);
        float h=pos.y>cap+.001?-1.:reliefMap(pos.xz);
        float height=pos.y+range*range/196000.;
        float gap=height-h;
        if(gap<=0.){
            // Interpolate range at each crossing, fade shallow coastal
            // terrain into water instead of quantizing the shelf by step.
            if(deferred){
                previousGap=prev.y+previous*previous/196000.-reliefMap(prev.xz);
            }
            float u=sat(previousGap/max(.0001,previousGap-gap));
            float tHit=mix(previous,range,u);
            float aboveSea=eye.y+scan.y*tHit+tHit*tHit/196000.;
            float edge=smoothstep(-.965,-.758,dir.y)*smoothstep(.0,1.95,aboveSea);
            float3 ridge=mix(float3(.004,.008,.018),haze,1.-exp(-.00345*tHit));
            c=mix(c,ridge,edge);
            break;
        }
        prev=pos;
        deferred=h<0.;
        previousGap=gap;
        previous=range;
    }
    return c;
}
float3 sky(float3 eye,float3 d,float time,bool detailed,float px){
    float3 c=airLight(d);
    float3 luna=toSun();
    float a=length(d-luna);
    if(detailed)c+=stars(eye,d,time,px);
    // Gibbous moon, restrained optical scatter and a subpixel limb.
    float3 glow=float3(.83,.89,1.);
    c+=glow*(.033/(1.+square(a/.054))+.12/(1.+square(a/.011)));
    if(a<.016){
        float radius=.0054;
        float blur=detailed?px*.55:.001;
        float disc=1.-smoothstep(radius-blur,radius+blur,a);
        float3 v=(d-luna)/radius;
        float z=sqrt(sat(1.-dot(v,v)));
        float phase=smoothstep(-.055,.1,.655*z-.728*v.x+.2*v.y);
        float maria=noise2(v.xy*5.);
        c+=glow*disc*phase*(.77+.92*maria);
    }
    return skyline(eye,d,c,airLight(float3(d.x,0.,d.z)),time,detailed);
}
// Closed form of the slant optical depth for a layer of exponential density.
float layer(float y0,float y1,float height){
    float diff=(y1-y0)/height;
    if(abs(diff)<.005)return exp(-.5*(y0+y1)/height);
    return (exp(-y0/height)-exp(-y1/height))/diff;
}
float3 mist(float3 c,float3 o,float3 d,float distance) {
    float y1=max(0.,o.y+d.y*distance);
    float column=distance*(.0035+.0058*layer(o.y,y1,2.1));
    float3 trans=exp(-column*float3(.85,1.,1.19));
    return mix(airLight(d),c,trans);
}
float3 ambient(float3 n,float y){
    float up=.52+.48*n.y;
    float court=.62+.38*smoothstep(.09,2.8,y);
    return float3(.034,.055,.092)*(.26+.92*up)*court
        +float3(.029,.019,.013)*(.34+.68*max(0.,-n.y)+.29*(1.-court));
}
// Chin-mounted landing light very near the entrance pupil. The beam rolls
// with the aircraft. First-hit shading naturally clips it at parapets.
float3 landingLamp(float2 slope,float distance){
    if(distance>=4.)return float3(0.);
    float2 q=slope+float2(0.,.176);
    float2 pupil=q*float2(3.65,4.48);
    float r2=dot(pupil,pupil);
    float optic=exp(-r2*1.46)+.173*exp(-.26*r2);
    float flux=.685*optic*(1.-smoothstep(2.6,4.,distance))/(.135+distance*distance);
    return float3(.89,.952,1.)*flux;
}
float AA(float x,float halfWidth,float w){
    return sat((halfWidth-abs(x))/max(w,.00004)+.5)*min(1.,2.*halfWidth/max(w,.00004));
}
float grid(float a,float b,float px,float py,float wx,float wy){
    float row=repeatLine(a,wx,px), col=repeatLine(b,wy,py);
    return row+col-row*col;
}
// Enamel backplates, bent glass lettering and a second, thinner trim circuit.
// The tangent points to screen right when a wall is seen head-on.
float tubeSeg(float2 q,float2 a,float2 b){
    float2 v=b-a;
    return length(q-a-v*clamp(dot(q-a,v)/dot(v,v),0.,1.));
}
float tubeRect(float2 q,float2 span,float r){
    float2 d=abs(q)-span+r;
    return length(max(d,float2(0.)))+min(max(d.x,d.y),0.)-r;
}
float tubeLetter(float2 q,int letter){
    float x=q.x,y=q.y;
    float2 a=float2(-.32,.5),b=float2(.32,.5);
    float left=tubeSeg(q,-b,a);
    float topStroke=tubeSeg(q,a,b);
    float low=tubeSeg(q,-b,-a);
    float bar=tubeSeg(q,float2(-.32,0.),float2(.29,0.));
    if(letter==1)return min(tubeSeg(float2(abs(x),y),float2(0.,.5),float2(.34,-.5)),
                            tubeSeg(q,float2(-.22,-.145),float2(.22,-.145)));
    if(letter==5)return min(min(left,bar),min(topStroke,low));
    if(letter==6)return min(left,min(topStroke,bar));
    if(letter==8)return min(tubeSeg(float2(abs(x),y),-a,b),bar);
    if(letter==9)return min(max(abs(x)-.167,min(low,topStroke)),tubeSeg(q,float2(0.,-.5),float2(0.,.5)));
    if(letter==12)return min(left,low);
    if(letter==14)return min(tubeSeg(float2(abs(x),y),-a,b),tubeSeg(q,a,-a));
    if(letter==20)return min(topStroke,tubeSeg(q,float2(0.,-.5),float2(0.,.5)));
    if(letter==22)return tubeSeg(float2(abs(x),y),float2(0.,-.5),float2(.34,.5));
    if(letter==23){
        float2 u=float2(abs(x),y);
        return min(tubeSeg(u,float2(.23,-.5),float2(.36,.5)),
                   tubeSeg(u,float2(.23,-.5),float2(0.,.14)));
    }
    if(letter==26)return min(tubeSeg(q,b,-b),min(topStroke,low));
    if(letter==2||letter==16||letter==18){
        float yy=letter==2?abs(y):y;
        float d=abs(length(float2(max(0.,x-.067),yy-.25))-.25);
        d=max(d,-.32-x);
        if(letter==18)d=min(d,tubeSeg(q,float2(-.033,0.),-a));
        return min(d,left);
    }
    float d=abs(tubeRect(q,float2(.32,.5),.245));
    if(letter==3)d=max(d,min(x,.24-abs(y)));
    if(letter==4)d=min(left,min(max(-.08-x,d),max(x+.08,min(topStroke,low))));
    if(letter==10||letter==21){
        d=min(tubeSeg(float2(abs(x),y),float2(.32,0.),b),max(d,y));
        if(letter==10)d=max(d,min(.16-x,y+.19));
    }
    return d;
}
float3 signage(float3 color,float3 p,float3 rd,Hit h,float w,float time){
    if(h.kind!=1.||abs(h.n.y)>.5||h.d>16.||h.e.y<.113)return color;
    float extent=abs(h.n.x)>.5?h.e.z:h.e.x;
    if(extent<.101)return color;
    float2 key=floor(h.c.xz)+h.n.xz*.302;
    float choice=rnd(key+4.261);
    // On the low quays a single shop wraps the street corner. Downtown,
    // staggered terraces house separate tenants, each with its own lighting.
    bool harbor=h.c.z< -4.;
    if(choice<(harbor?.59:.623))return color;
    if(!harbor)key+=float2(h.e.y,h.e.y*.17);
    float where=rnd(key-2.314),style=rnd(key+27.6),brand=rnd(key+11.54);
    float x=dot((p-h.c).xz,float2(-h.n.z,h.n.x));
    float high=h.c.y+h.e.y;
    bool upright=h.e.y>.212&&style>.48;
    // HOTEL, PIER, PORT, JAZZ, CLUB, WAVE, CAFE, LUNA, TIDE, NOVA, OPEN.
    int code=brand<.11?12767720:brand<.19?595248:brand<.28?674288:
        brand<.35?878634:brand<.43?87427:brand<.52?186423:brand<.65?170019:
        brand<.76?47788:brand<.84?168244:brand<.94?55790:464399;
    float count=code==12767720?5.:4.;
    float span=upright?1.416:1.058;
    float wide=.5*count*span;
    float2 size=upright?float2(.735,wide+.57):float2(wide+.97,.963);
    float scale=upright?min(min(.089+.044*where,extent*.79),(high-.108)/(2.*size.y)):
                        min(.059+.042*style,(extent-.019)/size.x);
    float x0=upright?(where>.5?1.:-1.)*(extent-size.x*scale-.036):0.;
    float lower=.084+size.y*scale;
    float upper=high-.031-size.y*scale;
    float y0=mix(lower,upper,(upright?.21+.59*where:where>.72?.965:.085+.29*where));
    float2 u=(float2(x,p.y)-float2(x0,y0))/scale;
    if(abs(u.x)>size.x+1.27||abs(u.y)>size.y+1.27)return color;
    float aa=clamp(w/scale,.003,2.);
    if(aa>=1.8)return color;
    float frame=tubeRect(u,size,.123);
    float fade=(1.-smoothstep(9.,16.,h.d))*(1.-smoothstep(.79,1.8,aa));
    float3 hot=float3(1.,.026,.079),gold=float3(1.,.396,.063);
    float3 ice=float3(.049,.718,1.),mint=float3(.024,1.,.534);
    float palette=rnd(key+.329);
    float3 ink=palette<.22?hot:palette<.45?ice:palette<.54?mint:palette<.72?gold:
               palette<.82?float3(.501,.174,1.):float3(1.,.715,.439);
    float3 trim=palette<.22?gold:(palette<.54?float3(.945,.602,.442):palette<.72?hot:ice);
    float3 panel=float3(.004,.009,.016)+ink*.004;
    float3 lit=mix(color,panel,1.-smoothstep(-aa*.5,aa*.5,frame));
    lit+=float3(.055,.055,.059)*AA(frame+.046,.018,aa);
    float column=upright?-u.y:u.x-.327;
    float cell=clamp(floor(column/span+.5*count),0.,count-1.);
    float at=(cell+.5-.5*count)*span;
    float2 letter=upright?float2(u.x,u.y+at):float2(column-at,u.y);
    if(style<.17)letter.x-=.146*letter.y;
    int glyph=(code>>(5*int(cell)))&31;
    float tube=tubeLetter(letter,glyph);
    float tubeAA=min(1.,.113/aa)*sat(.5+(.057-tube)/aa);
    float body=AA(column,wide,aa)*AA(upright?u.x:u.y,.53,aa);
    tubeAA=mix(tubeAA,.267*body,smoothstep(.14,.46,aa));
    float line=abs(frame+.145);
    if(upright){
        // Paired guide rails with little downturned arrows top and bottom.
        float2 b=float2(abs(u.x),abs(u.y)-wide);
        line=min(max(line,b.y-.056),tubeSeg(b,float2(0.,.354),float2(.37,.143)));
    }else{
        float2 b=u+float2(wide+.335,0.);
        float repeatY=(fract(b.y*3.4+.5)-.5)/3.4;
        float arrows=max(abs(repeatY-.38*(abs(b.x)-.118)),max(abs(b.y)-.393,abs(b.x)-.244));
        if(brand>.5){
            float slat=b.x-.26*b.y;
            arrows=max(abs(abs(slat)-.12),abs(b.y)-.36);
        }
        line=min(line,arrows);
    }
    float wire=AA(line,.026,aa);
    float soft=exp(-tube*6.4);
    float rim=exp(-line*5.3);
    float spill=exp(-max(0.,frame)*3.);
    float3 glow=ink*(2.62*tubeAA+.217*soft)+trim*(1.12*wire+.074*rim);
    glow+=float3(.156)*tubeAA+(.029*ink+.021*trim)*spill;
    return mix(color,lit+glow,fade);
}

// Cheap secondary shading keeps the geometry in the reflected image registered
// without growing an unbounded chain of glass-to-glass paths.
float3 reflected(float3 p,float3 dir,float w,float time,int steps,DayMap field,device const City &city) {
    Hit a=castRay(p,dir,steps,city);
    if(a.kind==0.&&a.d>=100.)return sky(p,dir,time,false,.5);
    float3 u=p+dir*a.d;
    float3 c=float3(.004,.011,.022);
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
        if(a.kind==10.)base=float3(1.,.56,.18);
        c=base*(ambient(n,u.y)+beam()*direct*.55);
        if(a.kind==10.)c=float3(3.2,1.95,.83);
        if(a.kind==7.)c+=float3(.99,.24,.061)*AA(u.y-a.c.y,.005,w);
        if(a.kind==1.||a.kind==5.||a.kind==14.) {
            float shine=smoothstep(.02,.79,dir.y)*.47;
            float3 pane=base*.027+float3(.03,.052,.09)*shine*fill;
            float lamp=rnd(floor(float2(x*18.,u.y*16.))+a.c.xz);
            pane+=mix(float3(.89,.432,.181),float3(.51,.68,.86),seed)*smoothstep(.705,.99,lamp)*(.46+.54*fill)*(1.-smoothstep(.037,.113,w));
            c=mix(c,pane,(1.-mullion)*.84);
            if(a.d<5.&&abs(n.y)<.5)c=signage(c,u,dir,a,w,time);
        }
    }
    return mist(c,p,dir,min(a.d,45.));
}
float3 concrete(float2 st,float scale){
    float broad=noise2(st*2.3), wear=noise2(st*12.2);
    float pores=(noise2(st*144.)-.5)*(1.-smoothstep(.001,.009,scale));
    return float3(.373,.356,.335)*(.49+.48*broad+.32*wear+.442*pores);
}
// Separate red obstruction lights from the much fainter, irregular stars.
// Soft edges on each pulse keep the top lamp from changing in a single frame.
float aviation(float2 center,float time){
    float phase=abs(fract(.666667*time+rnd(center+.187)*.76+.15)-.5);
    return 1.-smoothstep(.084,.238,phase);
}
float3 helideck(float3 base,float2 pos,float extent,float w,float3 light){
    // Unlit, painted touchdown marks. Spaced green lamps around the square
    // perimeter and three pairs of approach lights at its near threshold.
    float size=min(.226,extent*.828);
    float2 q=pos/size;
    float f=w/size;
    float2 k=abs(q);
    float edge=max(k.x,k.y);
    float radial=length(q);
    float deck=AA(edge,1.,f);
    float border=AA(edge-.895,.014,f);
    float service=AA(edge-1.074,.053,f)*repeatLine((q.x+q.y)*8.,.225,f*8.);
    float ring=AA(radial-.658,.037,f);
    float letter=AA(k.x-.199,.061,f)*AA(q.y,.379,f);
    letter=max(letter,AA(q.y,.053,f)*AA(q.x,.198,f));
    float3 c=mix(base,float3(.048,.089,.086)*(.47+light),deck);
    c+=float3(.82,.621,.189)*(.332*ring+.097*service);
    c+=float3(.927,.954,.87)*(.131*border+.52*letter);
    float2 uv=float2(edge,min(k.x,k.y));
    float2 lamps=float2(uv.x-.941,uv.y-.314*floor(uv.y/.314+.5));
    float2 approach=float2(k.x-.356,q.y-.747);
    approach.y-=.135*clamp(floor(approach.y/.135+.5),0.,2.);
    float r2=dot(lamps,lamps);
    float wide=.00093+.145*f*f;
    float core=.00093/wide*square(wide/(wide+r2));
    float spill=.111/square(1.+64.*r2);
    float leads=1.32*.00093/wide*square(wide/(wide+dot(approach,approach)));
    c+=float3(.035,1.,.462)*(2.71*core+spill)+float3(.83,.93,1.)*leads;
    return mix(base,c,1.-smoothstep(.39,1.8,f));
}
float3 roof(float3 p,Hit h,float w,float3 rd,float sun,float3 spot,float time) {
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
    float3 light=spot+ambient(h.n,p.y)+beam()*toSun().y*sun;
    float shade=.71+.29*smoothstep(.012,.08,lip);
    float3 top=base*light*shade;
    if(h.kind==2.){
        float2 u=fract(offset*11.+.5)-.5;
        float louver=AA(u.x,.39,w*11.)*AA(u.y,.34,w*11.);
        top*=1.-louver*(.51+.26*repeatLine(st.x*6.,.136,w*72.));
        float fan=length(u);
        float grill=repeatLine(fan*23.,.17,w*253.);
        float ring=AA(fan-.262,.029,w*11.);
        float hub=AA(fan,.056,w*11.);
        float vents=(.12+.34*grill+.32*hub+.78*ring);
        top=mix(top,light*float3(.239,.266,.276)*vents,AA(fan,.292,w*11.));
    }else{
        float2 q=(p.xz-h.c.xz+.07)*float2(11.,13.);
        float2 u=fract(q)-.5;
        float strip=AA(u.x,.347,w*11.)*AA(u.y,.39,w*13.)*sat((lip-.048)*40.);
        float ducts=step(.64,rnd(floor(q)+h.c.xz))*strip*(1.-smoothstep(.018,.062,w));
        top=mix(top,light*float3(.18,.195,.216)*(.73+.74*step(.16,length(u))),ducts);
    }
    top=mix(top,float3(.61,.58,.53)*light,rim);
    float glint=pow(max(0.,dot(toSun(),reflect(rd,h.n))),25.);
    if(h.kind==14.)top=helideck(top,offset,min(h.e.x,h.e.z),w,light);
    if(h.kind==1.||h.kind==5.){
        float d=length(toEdge);
        float apron=sat(.137/(1.+55.*d*d));
        if(p.y>1.4&&age>.28){
            float v=square(.008)+.17*w*w;
            top+=float3(1.,.022,.005)*(.13+.87*aviation(h.c.xz,time))*(3.8*square(v/(v+d*d))*.000064/v+.23*apron);
        }
        if(age<.51)top+=float3(.94,.63,.31)*apron*step(.0,offset.x);
    }
    return top+beam()*sun*(.037+.12*age)*glint;
}

float3 bridge(float3 p,float3 rd,Hit h,float w,float sun,float3 spot,float time) {
    float3 n=h.n,q=p-h.c;
    float along=h.e.z>h.e.x?p.z:p.x;
    float side=h.e.z>h.e.x?q.x:q.z;
    float2 st=float2(along,abs(n.y)>.5?side:q.y);
    float3 l=spot+ambient(n,p.y)+beam()*sun*max(0.,dot(n,toSun()));
    if(h.kind==8.&&h.e.y>3.){
        // Illuminated vertical fins on the observation tower.
        float end=max(abs(q.x),abs(q.z))-max(h.e.x,h.e.z);
        float strip=AA(end,.007,w);
        float wash=exp(-abs(end)*24.);
        float foot=fract((p.y-.48)/2.24);
        float3 optic=mix(float3(.19,.399,.85),float3(1.,.68,.349),smoothstep(13.7,16.3,p.y));
        return l*.32+optic*((.052+.27*foot*foot)*wash+.37*strip);
    }
    if(p.y<.224&&h.kind!=7.){
        bool horizontal=abs(p.z-20.)<.56&&p.x<-.85&&p.x>-17.15;
        float2 tile=floor(p.xz);
        float axis=horizontal?p.x:p.z;
        float offset=horizontal?abs(p.z-20.):min(abs(p.x),abs(p.x+18.));
        if(offset<.63&&abs(p.z)>.9&&rnd(tile+9.)>.14){
            float2 loc=float2(fract(axis)-.5,offset-.306);
            float d2=dot(loc,loc)+square(p.y-.133);
            float3 bulb=mix(float3(1.,.709,.374),float3(1.,.438,.108),rnd(tile+2.9));
            l+=bulb*.0153/(.0052+d2)*(.63+.37*max(0.,n.y));
            if(h.kind==12.)return l*float3(.226,.173,.117)+bulb*.018/(1.+d2*300.);
        }
    }
    if(h.kind==13.)return (.054+l)*float3(.93,.931,.92);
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
        return (leaf*(.026+.92*l)+scatter)*crown*pow(.12+1.56*foliage,2.9);
    }
    if(h.kind==10.)return mix(float3(.013),float3(5.,2.8,.87),AA(q.y,.005,w));
    if(h.kind==9.)return float3(.07,.073,.065)*l;
    if(h.kind==6.){
        float pulse=aviation(h.c.xz,time);
        float gap=h.e.y-q.y;
        float cover=h.e.y<.01?1.:AA(gap-.007,.009,w);
        float halo=exp(-43.*gap);
        return float3(.3,.33,.36)*l+float3(1.,.011,.003)*(.032+3.85*pulse)*(cover+.127*halo);
    }
    if(h.kind==7.){
        float rust=noise2(st*float2(62.,8.));
        float3 plate=mix(float3(.162,.049,.024),float3(.423,.136,.041),rust);
        float bolts=repeatLine(along*62.,.1,w*62.)*AA(abs(q.y)-.017,.0018,w);
        float rib=repeatLine(along*9.,.036,w*9.);
        float flange=AA(abs(q.y)-h.e.y,.004,w);
        float3 edge=float3(1.,.395,.104)*(.35*AA(q.y,.002,w)+.042*exp(-abs(q.y)*94.))*(.36+.64*repeatLine(along*3.,.37,w*3.));
        return edge+plate*(l+float3(.24,.158,.094))*(.67+.26*rib+.49*flange+.37*bolts+.14*noise2(st*179.));
    }
    if(h.kind==8.&&abs(n.y)<.5 && h.e.y>.14) {
        float face=abs(n.x)>.5?q.z:q.x;
        float2 surface=float2(face,p.y);
        float grain=noise2(surface*float2(214.,26.));
        float joints=repeatLine(p.y*7.25,.012,w*7.25);
        float streak=noise2(surface*float2(83.,2.2));
        return l*concrete(surface,w)*(.69+.24*grain+.29*streak-.5*joints);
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
float3 architecture(float3 p,float3 rd,Hit h,float px,float time,DayMap field,float3 spot,device const City &city) {
    float3 n=h.n,q=p-h.c;
    float cosine=max(.015,-dot(rd,n));
    float w=px*h.d/max(.16,cosine);
    float sun=sunVisible(field,p+n*.012);
    spot*=cosine;
    if((h.kind>=6.&&h.kind!=14.)||h.kind==3.)return bridge(p,rd,h,w,sun,spot,time);
    if(n.y>.5)return roof(p,h,w,rd,sun,spot,time);
    float x=abs(n.x)>.5?p.z:p.x, offset=abs(n.x)>.5?q.z:q.x;
    float extent=abs(n.x)>.5?h.e.z:h.e.x;
    float seed=rnd(h.c.xz);
    float3 l=spot+ambient(n,p.y)+beam()*sun*max(0.,dot(n,toSun()));
    if(h.kind==2.) {
        if(h.c.y>7.&&abs(h.c.x+9.)<1.){
            float3 hue=mix(float3(.275,.535,.95),float3(.77,.523,.276),smoothstep(13.,16.,p.y));
            float groove=repeatLine(x*29.,.18,29.*w);
            float uplight=exp(-abs(q.y+h.e.y)*8.);
            l+=hue*(.235+.8*uplight)*(1.-.67*groove);
            if(h.e.y>.3)l+=hue*repeatLine(x*7.,.21,w*7.)*1.5;
        }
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
    float2 look=float2(abs(n.x)>.5?rd.z:rd.x,rd.y);
    float2 sunXY=float2(abs(n.x)>.5?toSun().z:toSun().x,toSun().y);
    float cone=px*h.d;
    float fx=cone*bays*sqrt(1.+square(look.x/max(.12,cosine)));
    float fy=cone*floors*sqrt(1.+square(look.y/max(.12,cosine)));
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
    // Individually clad piers, sill joints and rain streaks on the masonry.
    float2 slab=float2(st.x*.5,st.y*2.);
    float courseJoint=grid(slab.x,slab.y,fx*.5,fy*2.,.006,.017);
    float veneer=rnd(floor(slab)+h.c.xz);
    float flute=repeatLine(st.x*4.,.071,fx*4.);
    if(stone)facade*=float3(1.15,1.01,.891)*(.858+.247*veneer-.33*courseJoint-.17*flute);
    if(!stone&&!loft){
        float anodized=rnd(float2(block.x,h.c.z));
        facade*=.71+.35*anodized+.123*veneer-.24*courseJoint;
        if(seed<.44&&!tower)facade*=float3(.55,.64,.74);
    }
    float ledge=AA(q.y-h.e.y+.016,.012,w);
    float seam=repeatLine(st.y-.142,.023,fy);
    float relief=repeatLine(st.x-.057,.038,fx);
    facade*=.805+.15*row+.126*id-.38*seam-.29*relief+.48*ledge+.27*course;
    if(tower)facade*=.8+.32*rib+.17*fillet;
    float stains=noise2(float2(x*54.,p.y*4.));
    float ageing=mix(.79+.365*stains,1.,smoothstep(.007,.035,w));
    float3 base=l*facade*ageing;
    // The stone opening and the recessed plane of the sash are crossed at
    // different positions. Side and soffit shading follow the exposed reveal.
    float insetDepth=tower?.0022:loft?.0059:stone?.0049:.00285;
    float2 scale=float2(bays,floors);
    float2 insetUV=uv+insetDepth*look*scale/max(cosine,.078);
    float2 bounds=float2(loft?.352:stone?.416:.471,loft?.298:stone?.341:.422);
    float clearX=AA(insetUV.x-.5,bounds.x,fx);
    float clearY=AA(insetUV.y-.5,bounds.y,fy);
    float reveal=1.-clearX*clearY;
    float sideLit=sat(-sign(insetUV.x-.5)*sunXY.x);
    float sill=sat(-sign(insetUV.y-.5)*sunXY.y);
    float3 bounce=ambient(n,p.y)*(.32+.327*clearY)+beam()*sun*(sideLit*clearY+sill*(1.-clearY));
    float nearDetail=1.-smoothstep(.33,.94,max(fx,fy));
    base=mix(base,facade*bounce,glass*reveal*nearDetail);
    glass*=1.-reveal*nearDetail;
    float2 sunHit=insetUV+sunXY*insetDepth*scale/max(.047,dot(n,toSun()));
    float sunMask=AA(sunHit.x-.5,bounds.x,fx)*AA(sunHit.y-.5,bounds.y,fy);
    float3 trim=l*mix(float3(.151,.138,.102),float3(.624,.595,.528),seed);
    float rim=AA(abs(uv.y-.5)-bounds.y-.017,.014,fy);
    float underside=AA(uv.y-.5+bounds.y+.066,.033,fy);
    base=base*(1.-.41*underside)+trim*(.33+.39*sun)*rim;
    // Intersect a compartment behind each pane with the side walls, floor
    // and ceiling. The nearest wall cuts off the view of the back wall.
    float depth=.045+.061*row;
    float2 rate=look*scale;
    float2 wallDist=(.5+.5*sign(rate)-insetUV)/select(min(rate,float2(-.001)),max(rate,float2(.001)),rate>=float2(0));
    float rear=depth/cosine;
    float hit=max(.0,min(rear,min(wallDist.x,wallDist.y)));
    float2 room=insetUV+rate*hit;
    float progress=hit/rear;
    float off=step(wallDist.x,min(rear,wallDist.y));
    float ceiling=step(wallDist.y,min(rear,wallDist.x))*step(.0,rate.y);
    float blinds=repeatLine(insetUV.y*14.+id,.214,fy*14.)*step(.55,row);
    float blind=smoothstep(.25,.33,room.y+.37*id);
    float furniture=AA(room.x-.41,.16,.06)*step(room.y,.43);
    // Suites share a light circuit, individual bays have closed blinds.
    float suite=rnd(float2(floor(block.x*.25)+h.c.x,block.y+h.c.z));
    float busy=rnd(h.c.zx+11.);
    float occupied=step(.876-.23*busy-(tower?.065:.0),.48*suite+.52*row);
    float lamp=max(occupied*step(.14,id),step(.945,id)*step(.26,row));
    float inside=1.-smoothstep(.32,.55,abs(room.x-.5));
    float tubes=AA(progress-.52,.049,fy)*AA(room.x-.5,.345,fx)*ceiling;
    float shades=repeatLine(insetUV.x*6.+id,.185,fx*6.)*step(.73,id);
    float interior=.043+.192*inside+.15*blind+.138*ceiling+2.07*tubes;
    interior*=.99-.44*blinds-.33*off-.215*furniture-.25*shades;
    float3 bulbs=mix(float3(1.,.773,.485),float3(1.,.458,.152),suite);
    float office=smoothstep(.412,.715,seed+.13*(row-.5));
    if(tower)office=.83;
    bulbs=mix(bulbs,mix(float3(.534,.744,1.),float3(1.,.93,.752),suite),office);
    float power=(.56+1.52*id)*(.72+.69*busy);
    float3 roomLight=bulbs*lamp*interior*power;
    float unresolved=smoothstep(.52,1.56,max(fx,fy));
    float activity=.014+.099*busy*busy+.168*row*row;
    roomLight=mix(roomLight,bulbs*activity,unresolved);
    float3 tint=mix(float3(.328,.587,.713),float3(.777,.8,.754),seed);
    if(!loft&&!stone&&!tower&&seed>.6)tint*=float3(.839,1.01,1.022);
    if(tower)tint=float3(.532,.738,.815);
    float3 pane=.006*tint+.032*l+roomLight*(.59+.32*row);
    pane+=(.017+.024*off+.015*ceiling)*tint*ambient(n,p.y);
    pane+=.016*beam()*sun*sunMask*(.47+.46*off);
    float blindsDown=1.-smoothstep(.39,.43,uv.y-(id-.58)*1.9);
    pane+=(.93-.49*blinds)*blindsDown*float3(.03,.031,.035)*(.16+l)*(.34+.73*row);
    float fresnel=.189+.61*fifth(1.-cosine);
    float range=1.-smoothstep(5.,14.,h.d);
    float3 r=reflect(rd,n);
    float3 env=mix(float3(.009,.012,.021),float3(.024,.039,.074),smoothstep(-.28,.42,r.y));
    if(range>.001 && glass>.008){
        float wobble=.018*(1.-smoothstep(.13,.75,fx));
        float3 dir=normalize(r+wobble*(float3(id-.5,row-.5,.3)+float3(uv.x,uv.y,uv.x)-.5));
        env=mix(env,reflected(p+n*.00027,dir,w,time,13,field,city),range);
    }
    float spec=pow(max(0.,dot(r,toSun())),1010.)*sun;
    float3 reflection=tint*(env+beam()*spec*4.27*mix(1.,sunMask,nearDetail));
    float gasket=AA(abs(insetUV.x-.5)-bounds.x+.025,.014,fx)+AA(abs(insetUV.y-.5)-bounds.y+.024,.015,fy);
    float grime=noise2(float2(x*188.,p.y*26.));
    reflection*=1.-.14*nearDetail*grime;
    pane=mix(pane,reflection,fresnel+.13*(tower?1.:seed));
    pane*=.715+.4*mix(id,.48,smoothstep(.21,.79,fx));
    pane*=1.-.42*nearDetail*sat(gasket);
    pane*=1.-.66*repeatLine(st.x*2.,.028,fx*2.);
    float seal=max(repeatLine(st.y-.121,.021,fy),repeatLine(st.x-.069,.017,fx));
    float inset=1.-.44*seal-.24*AA(uv.y-.81,.067,fy);
    pane*=mix(inset,.907,smoothstep(.36,.87,max(fx,fy)));
    if(!loft){
        float fin=repeatLine(st.x*.125,.032,fx*.125)*step(.4,seed);
        float spandrel=repeatLine(st.y*.333333,.069,fy*.333333);
        glass*=1.-fin;
        pane=mix(pane,.014*tint+l*.043,spandrel*.62);
    }
    float3 color=mix(base,pane,glass);
    float drain=AA(uv.x-.16,.043,fx)*AA(uv.y-.033,.014,fy);
    color*=1.-.59*drain;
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
        color+=float3(1.,.58,.24)*warm*(.37*storefront+3.05*ceiling)*(1.-col);
        color=mix(color,l*float3(.11,.07,.047),AA(p.y-.167,.01,w));
    }
    float height=h.e.y-q.y;
    if(tower||seed>.83){
        float3 crown=tower?float3(.81,.69,.43):float3(.333,.752,1.);
        float crownGlow=AA(height-.037,.005,w)+.24*exp(-height*16.);
        color+=crown*crownGlow*(tower?.98:.43);
        if(tower)color+=float3(.41,.689,1.)*AA(distanceToCorner-.024,.005,w)*.75;
    }
    color+=spot*(.043+.25*pow(cosine,38.))*glass;
    return signage(color,p,rd,h,w,time);
}
// A street is a one-block chord between two signalised intersections.
// World-space lamp footprints expand with the projected pixel area. Their
// peak falls as they become unresolved, preserving light in high views.
float streetPoint(float2 q,float radius,float width) {
    float area=radius*radius;
    float support=area+.145*width*width;
    float v=support/(support+dot(q,q));
    return area*v*v/support;
}
float streetDelay(float2 junction) {
    return .12+1.06*rnd(junction+23.76);
}
// Alternating green wave. Each intersection releases one direction for
// 6 s plus 1 s amber and an all-red clearance. A full period is 16 s.
float3 streetSignal(float2 rel,float2 node,bool north,float time,float w) {
    float phase=16.*fract((time-streetDelay(node))*.0625+.5*(node.x+node.y+(north?0.:1.)));
    float go=1.-smoothstep(5.94,6.03,phase);
    float stop=smoothstep(6.95,7.05,phase);
    float amber=1.-go-stop;
    float3 color=float3(.022,1.,.57)*go+float3(1.,.43,.022)*amber+float3(1.,.021,.009)*stop;
    // Three recessed lenses at the kerb and their coloured wash extending
    // across the stop bar. One active lens faces each approaching queue.
    float approach=-sign(rel.y);
    float2 q=float2(rel.x*approach*(north?-1.:1.)-.078,abs(rel.y)-.132);
    float2 lamp=q+float2(0.,.011*(stop-go));
    float face=streetPoint(lamp,.0051,w);
    float glow=streetPoint(lamp,.021,w);
    float wash=streetPoint((q+float2(.021,-.029))*float2(1.,.6),.044,w);
    float caseEdge=AA(q.x,.009,w)*AA(q.y,.022,w);
    return color*(7.8*face+.34*glow+.058*wash)+float3(.015,.018,.022)*caseEdge;
}
// Clip a ray, expressed in height above its pavement hit, against a car slab.
float carLayer(float2 q,float2 tangent,float2 halfSize,float lo,float hi){
    float2 reciprocal=1./select(min(tangent,float2(-.00001)),max(tangent,float2(.00001)),tangent>=float2(0));
    float2 center=-q*reciprocal;
    float2 radius=abs(reciprocal)*halfSize;
    float2 a=center-radius,b=center+radius;
    float top=min(min(b.x,b.y),hi);
    return top>max(max(a.x,a.y),lo)?top:-1.;
}
// Constant-speed cruise between smooth acceleration and braking ramps.
float blockJourney(float t) {
    float h=clamp(min(t,1.-t),0.,.5);
    float v=h<.204?(.5/.204)*h*h:h-.102;
    return t<.5?v/.796:1.-v/.796;
}
float3 nightLane(float3 road,float2 p,float2 slope,float time,float w,bool north) {
    float2 node=floor(p+.5);
    float2 rel=p-node;
    float side=abs(rel.x);
    float2 physical=north?node:node.yx;
    if(side>.222)return road;
    float roadSeed=rnd(float2(node.x,north?12.17:-7.61));
    float boulevard=smoothstep(.42,.74,roadSeed);
    float width=1.-smoothstep(.052,.105,side);
    float lampCount=roadSeed>.54?3.:2.;
    float2 local=float2(side-.069,(fract(p.y*lampCount)-.5)/lampCount);
    float block=rnd(float2(node.x+34.276,floor(p.y)+(north?.374:10.682)));
    float lampStyle=mix(.45,block,smoothstep(.04,.18,abs(rel.y)));
    float3 sodium=mix(float3(1.,.424,.122),float3(1.,.713,.446),roadSeed);
    sodium=mix(sodium,float3(.469,.637,.9),smoothstep(.61,.94,lampStyle));
    float3 lighting=sodium*(.017+.035*boulevard)*width;
    float damp=1.-smoothstep(.15,.213,side);
    float wet=.76+.42*noise2(p*22.);
    lighting+=sodium*(.137+.083*boulevard)*streetPoint(local*float2(1.,.61),.069,w)*wet;
    lighting+=sodium*(1.8*streetPoint(local,.0063,w)+.21*streetPoint(local,.023,w));
    lighting*=.38+.35*lampStyle+.39*boulevard;
    if(side<.094&&abs(rel.y)>.062&&w<.058){
        float crossing=AA(abs(rel.y)-.102,.021,w)*AA(side,.061,w)*repeatLine(side*69.,.234,w*69.);
        float stripes=(AA(side-.063,.002,w)+AA(side-.005,.0016,w)*repeatLine(p.y*7.,.27,w*7.))*
            smoothstep(.074,.084,abs(rel.y))+crossing*.84+AA(abs(rel.y)-.143,.003,w)*AA(side,.06,w);
        lighting+=sodium*(.05+.079*boulevard)*stripes*(1.-smoothstep(.022,.058,w));
    }
    if(max(side,abs(rel.y))<.223)lighting+=streetSignal(rel,physical,north,time,w);
    road+=lighting*damp;
    if(side>.156||w>.36)return road;
    // Alternate the release nodes each half-cycle. The same platoon ID
    // persists as its origin advances by one junction. Nearest-node wrap
    // happens outside the support of the vehicles, not during a crossing.
    float tick=floor(time*.125);
    float parity=2.*fract(.5*(tick+node.x+(north?0.:1.)));
    float2 mid=p+.011*slope;
    float fade=1.-smoothstep(.16,.36,w);
    for(int j=-1;j<=1;j+=2) {
        float dir=float(j);
        float lateral=node.x+dir*(north?-.033:.033);
        if(abs(mid.x-lateral)>.071+.61*w)continue;
        float origin=2.*floor((mid.y*dir+.19+.65-parity)*.5)+parity;
        float2 node0=float2(node.x,dir*origin);
        float delay=streetDelay(north?node0:node0.yx);
        float elapsed=time-8.*tick-delay;
        float platoon=rnd(float2(node.x-.161*dir+(north?.0:34.3),origin-tick));
        if(platoon<.25-.195*boulevard)continue;
        float pitch=.092+.024*platoon;
        float2 d=slope*float2(1.,dir);
        for(int k=0;k<3;k++){
            float order=float(k);
            if(order>1.+boulevard+platoon*1.55-.69)break;
            float t=(elapsed-.446*order)/5.78;
            float along=origin-.19+blockJourney(t)-order*pitch;
            float2 q=float2(p.x-lateral,p.y*dir-along);
            float2 f=q+.011*d;
            if(abs(f.y)>.194+.57*w)continue;
            float braking=max(1.-smoothstep(.0,.134,t),smoothstep(.77,.96,t));
            float spread=.014+.155*max(.0,q.y);
            float shine=smoothstep(.022,.054,q.y)*(1.-smoothstep(.046,.191,q.y));
            float beamCore=shine*exp(-square(q.x/spread));
            float back=streetPoint(float2(q.x,(q.y+.047)*.58),.023,w);
            float shadow=streetPoint(q*float2(1.,.5),.033,w);
            road*=1.-.89*shadow*fade;
            road+=fade*(float3(.216,.21,.196)*beamCore+float3(.122,.006,.002)*back*(.35+.65*braking));
            if(w<.035 && abs(f.y)<.035+.012*abs(d.y)){
                float roof=carLayer(q+float2(0,.004),d,float2(.0127,.019),.012,.023);
                float base=carLayer(q,d,float2(.0148,.034),.002,.014);
                float y=max(base,roof);
                if(y>.0){
                    float2 u=q+d*y;
                    float paint=fract(platoon+order*.371);
                    float3 body=mix(float3(.009,.014,.023),float3(.137,.142,.156),smoothstep(.33,.9,paint));
                    if(paint>.26&&paint<.38)body=float3(.132,.027,.016);
                    if(roof>base&&roof<.0229)body=float3(.016,.023,.045);
                    if(base>roof&&base<.0139)body*=.28;
                    float glass=AA(abs(u.y+.004)-.019,.004,w)*AA(u.x,.012,w);
                    body=mix(body,float3(.032,.052,.08),glass);
                    road=mix(road,body,1.-smoothstep(.009,.035,w));
                }
            }
            // White and red pairs continually resolve into single points
            // with range. A rearward view favours tail and brake lights.
            float2 fore=float2(abs(f.x)-.0098,f.y-.032);
            float2 rear=float2(fore.x,f.y+.032);
            float view=clamp(d.y*.57,-.75,.75);
            float carTint=fract(platoon+.621*order);
            float3 head=mix(float3(1.,.839,.591),float3(.65,.818,1.),carTint);
            float3 tail=float3(1.,.018,.006)*(.51+.66*braking);
            float energy=1.+smoothstep(.009,.046,w);
            float lead=6.8*energy*streetPoint(fore,.0043,w)+.132*streetPoint(fore,.018,w);
            float stop=7.8*energy*streetPoint(rear,.0044,w)+.205*streetPoint(rear,.017,w);
            road+=fade*(head*lead*(1.+view)+tail*stop*(1.-view));
        }
    }
    return road;
}
float3 nightStreet(float3 road,float2 p,float w,float3 rd,float time) {
    float2 slope=rd.xz/min(-.13,rd.y);
    float footprint=w*sqrt(max(.1,-rd.y));
    float3 c=nightLane(road,p,slope,time,footprint,true);
    return nightLane(c,p.yx,slope.yx,time,footprint,false);
}

float3 ground(float3 p,float3 rd,float distance,float time,float px,DayMap field,float3 spot,device const City &city){
    float w=px*distance/max(.1,-rd.y);
    float2 c=floor(p.xz)+.5;
    float lane=min(abs(p.x),abs(p.x+18.));
    if(p.x> -18.&&p.x<0.)lane=min(lane,abs(p.z-20.));
    bool water=lane<.316||shore(c)<0.;
    float3 up=float3(0,1,0);
    float sun=sunVisible(field,p+up*.012);
    spot*=max(.0,-rd.y);
    if(!water){
        float2 s=abs(fract(p.xz+.5)-.5);
        float d=min(s.x,s.y),along=s.x<s.y?p.z:p.x;
        float path=smoothstep(.071,.086,d);
        float junction=max(s.x,s.y);
        float crossing=AA(junction-.102,.021,w)*AA(d,.061,w)*repeatLine(d*69.,.234,w*69.);
        float stripes=(AA(d-.063,.002,w)+AA(d-.005,.0016,w)*repeatLine(along*7.,.27,w*7.))*
            smoothstep(.074,.084,junction)+crossing*.84+AA(junction-.143,.003,w)*AA(d,.06,w);
        float2 stonePaving=p.xz*float2(28.,57.);
        float paving=grid(stonePaving.x,stonePaving.y,w*28.,w*57.,.019,.041);
        float fading=noise2(p.xz*13.);
        float3 albedo=concrete(p.xz,w)*(.149+.32*path)*(1.-.41*paving*path)+(.165+.28*fading)*stripes;
        float park=smoothstep(.51,.68,noise2(p.xz*1.57));
        albedo=mix(albedo,float3(.049,.086,.023),park*path);
        float3 road=albedo*(spot+ambient(up,.01)*.77+beam()*sun*toSun().y);
        if(lane>.914&&d<.23)road=nightStreet(road,p.xz,w,rd,time);
        if(lane<.51){
            float x=abs(p.z-20.)==lane?p.x:p.z;
            float dist=length(float2(lane-.359,(fract(x*3.)-.5)/3.));
            road+=float3(.42,.213,.075)/square(1.+118.*dist*dist);
        }
        return road;
    }
    // Long canal swell plus capillary ripples. Normal bandwidth narrows
    // continuously toward grazing footprints to limit pinpoint shimmer.
    float bay=1.-smoothstep(-21.,-13.,p.z);
    float2 q=p.xz;
    float2 flow=float2(noise2(q*2.5+time*.072),noise2(q*3.81-time*.085))-.5;
    float swell=1.-smoothstep(.024,.29,w);
    float2 oceanSlope=float2(noise2(q*float2(4.,10.)-time*.32),noise2(q*float2(8.,4.)+time*.235))-.5;
    float chop=noise2(q*float2(1.7,3.1)-time*.06);
    q+=flow*(.009+.073*bay);
    float2 s=oceanSlope*(.049*bay*swell);
    float2 wind=float2(.61,.79);
    float wave=37.-16.*bay;
    float weight=(.017+.007*bay)*(.52+.96*chop);
    for(int j=0;j<8;j++){
        float a=dot(q,wind)*wave+time*sqrt(.151*wave)+bay*float(j+1)*flow.x;
        float b=sin(a);
        s+=cos(a)*wind*(weight/(1.+square(w*wave*.28)));
        q+=.41*b*wind/wave;
        wind=float2(-.62*wind.x-.785*wind.y,.785*wind.x-.62*wind.y);
        wave*=1.98;
        weight*=.98;
    }
    float ripple=(noise2(q*float2(51.,149.)+time*.74)-.5)/(1.+w*63.);
    s+=ripple*float2(.042,.088);
    // At the mouth the long fetch changes the distribution of wave slopes.
    // Short wind waves ride on two much longer crossing swells. The normals
    // decorrelate over the crests and merge into a specular lobe at distance.
    if(bay>.001) {
        float2 sea=p.xz;
        float2 drift=float2(.074,.025)*time;
        float2 swell0=normalize(float2(.37,.93));
        float2 swell1=normalize(float2(-.76,.65));
        float a=dot(sea,swell0)*10.7-1.271*time+flow.x*2.;
        float b=dot(sea,swell1)*17.3-1.616*time+flow.y*3.;
        float2 slope=.034*swell0*sin(a)+.023*swell1*sin(b);
        float height=.5+.25*(cos(a)+cos(b));
        float2 ripples=(sea-drift)*float2(33.,86.)+flow*3.2;
        float2 shortWaves=float2(.0);
        for(int i=0;i<4;i++){
            float2 detail=float2(noise2(ripples),noise2(ripples+82.5))-.5;
            shortWaves+=detail/(1.+w*float(12<<i));
            ripples=turn(ripples)+detail*.63-float2(.59,.15)*time;
        }
        slope+=shortWaves*float2(.077,.126)*(.74+.46*height);
        s=mix(s,slope*swell,bay);
    }
    float3 n=normalize(float3(s.x,1.,s.y));
    float3 r=reflect(rd,n);
    r.y=max(.004,r.y);
    r=normalize(r);
    float cosine=sat(-dot(n,rd));
    float F=.021+.979*fifth(1.-cosine);
    float3 env=reflected(p+up*.00031,r,w*.55,time,26,field,city);
    float glancing=smoothstep(.019,.22,w)*bay;
    float aligned=pow(sat(dot(r,toSun())),228.);
    float3 remote=float3(.012,.022,.041)+float3(.18,.239,.27)*aligned;
    env=mix(env,remote,.75*glancing);
    float spec=(pow(sat(dot(r,toSun())),2210.)*(2.+6.*bay)+aligned*.31)*sun;
    float3 body=float3(.002,.008,.014)*(.47+.35*sun+.33*noise2(q*4.));
    float3 color=mix(body,env,F)+beam()*spec*(.48+F);
    color+=spot*float3(.087,.158,.193)*(.28+.72*chop+2.5*abs(s.x));
    color+=bay*float3(.034,.048,.054)*pow(sat(dot(rd.xz/max(.001,length(rd.xz)),normalize(toSun().xz))),125.)*exp(5.*rd.y);
    return color*(1.-.24*(1.-bay)*(1.-smoothstep(.0,.055,abs(lane-.27))));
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
// NIGHT, optically spaced to match the cap height of the edition mark.
float edition(float2 p,float aa){
    int glyph=int(floor(p.x));
    if(glyph<0||glyph>4||abs(p.y-.5)>.66)return 0.;
    float2 q=float2(fract(p.x)*1.59-.4,p.y);
    float stroke=strokeDist(q,float2(0,0),float2(0,1));
    float right=strokeDist(q,float2(.747,0),float2(.747,1));
    if(glyph==0)stroke=min(min(stroke,right),strokeDist(q,float2(0,1),float2(.747,0)));
    if(glyph==1)stroke=strokeDist(q,float2(.374,0),float2(.374,1));
    if(glyph==2){
        float2 k=q-float2(.399,.5);
        stroke=abs(length(float2(k.x,max(.0,abs(k.y)-.117)))-.383);
        if(k.y>.0&&k.x>.0)stroke=max(stroke,min(k.y,k.x)-.166);
        stroke=min(stroke,strokeDist(q,float2(.46,.46),float2(.78,.46)));
    }
    if(glyph==3)stroke=min(min(stroke,right),strokeDist(q,float2(0,.5),float2(.747,.5)));
    if(glyph==4)stroke=min(strokeDist(q,float2(-.04,1.),float2(.79,1.)),strokeDist(q,float2(.374,0),float2(.374,1)));
    return gate(stroke,.062,aa);
}
float3 wordmark(float3 col,float2 uv,float t,float px) {
    float alpha=smoothstep(.12,.48,t)*(1.-smoothstep(2.8,3.24,t));
    if(alpha<=0.)return col;
    float2 p=(uv-float2(-1.678,-.752))/.129;
    float aa=px/.129;
    float logo=letters(p,aa);
    float label=edition((p-float2(8.29,.194))/.57,aa/.57);
    col=mix(col,float3(.621,.896,1.),label*alpha);
    p.x-=.24*p.y;
    float two=gate(abs(p.x-7.53)-.175,.105,aa)*gate(p.y-.5,.5,aa);
    col=mix(col,float3(.57,.823,1.),alpha*two);
    p.x+=.94;
    float stripes=gate(p.x-.4,.33,aa)*gate(p.y-.5,.5,aa)*repeatLine((p.x-.16)*4.,.31,aa);
    col=mix(col,float3(.98,.976,.944),alpha*logo);
    return mix(col,float3(.97,.35,.212),alpha*stripes);
}

// Film shoulder, then display encoding. Headroom=1 is also used by the
// sub-frame integrator, which accumulates in linear display light.
float3 picture(float2 pixel,constant float4 *f,DayMap field,device const City &city) {
    float2 size=f[0].xy;
    float high=min(size.y,size.x/2.12);
    float2 uv=(pixel-size*.5)*float2(2.,-2.)/high;
    if(abs(uv.y)>1.)return float3(0);
    float3 eye=f[1].xyz;
    float3 rd=normalize(f[2].xyz+f[1].w*(uv.x*f[3].xyz+uv.y*f[4].xyz));
    float px=f[1].w*2./high;
    float time=f[0].z;
    float aperturePx=px*max(.45,dot(rd,f[2].xyz));
    Hit h=castRay(eye,rd,eye.y>4.?104:72,city);
    float3 p=eye+h.d*rd;
    float3 col;
    float farPlane=smoothstep(3.,5.,eye.y);
    float start=35.+13.*farPlane, end=52.+20.*farPlane;
    if(h.d>=end)col=sky(eye,rd,time,true,aperturePx);
    else{
        float3 spot=landingLamp(uv*f[1].w,h.d);
        col=h.kind==0.?ground(p,rd,h.d,time,px,field,spot,city):architecture(p,rd,h,px,time,field,spot,city);
        float seaWeight=(1.-smoothstep(-24.,-13.,p.z));
        float waterRange=sat(1.-(p.y+.005)*12.)*seaWeight*(h.kind==0.?1.:0.);
        col=mist(col,eye,rd,h.d*(1.-.82*waterRange));
        if(h.d>start)col=mix(col,sky(eye,rd,time,true,aperturePx),smoothstep(start,end,h.d));
    }
    // Optical bloom of the top aircraft warning lamp, masked by nearer walls.
    float3 aerial=float3(-9.,17.892,47.)-eye;
    float depth=dot(aerial,rd);
    if(depth>.0&&depth<h.d+.05){
        float3 v=aerial-depth*rd;
        float size=.018+.0022*depth;
        float scatter=square(size*size/(size*size+dot(v,v)));
        col+=float3(1.,.023,.004)*aviation(float2(-9.,47.),time)*scatter*.71;
    }
    float exposure=mix(1.08,1.27,smoothstep(1.,7.,eye.y));
    float vignette=1.-.041*dot(uv,uv);
    float3 scene=max(col*vignette*exposure,0.);
    float3 c=scene;
    c=(c*(2.35*c+.035))/(c*(2.25*c+.64)+.185);
    c=pow(clamp(c,0.,1.),float3(.4545));
    float luma=dot(c,float3(.23,.69,.08));
    c=mix(float3(luma),c,.953);
    c=(c-.18)*1.022+.176;
    c+=float3(.004,.006,.012)*square(1.-sat(c.y));
    c*=float3(1.015,1.,.984);
    float grain=rnd(pixel+floor(time*24.)*float2(3.11,7.73))-.5;
    c+=grain*.006;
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
                      DayMap field [[texture(0)]],device const City &city [[buffer(1)]]) {
    return float4(picture(v.position.xy,frame,field,city),1);
}
