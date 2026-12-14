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
struct City { uint4 index[256*320]; Shape items[327680]; uint4 lights[1024*512]; };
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
            box(ro,inv,float3(c.x,.5*y,c.y),float3(e.x,.5*y,e.y),1.,h,5.);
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
            if(r>.12&&beginGroup(ro,inv,float3(c.x,y+.22,c.y),float3(e.x,.23,e.y),h,roofGroup,5.)){
                // Service core, independent cooling banks, supply trunks and mast.
                float cap=.024+.066*b;
                float2 top=c+e*float2(r-.5,.2+.38*b)*.76;
                box(ro,inv,float3(top.x,y+cap,top.y),float3(e.x*(.25+.19*r),cap,e.y*(.15+.22*a)),2.,h);
                if(r>.74) {
                    box(ro,inv,float3(top.x,y+cap*2.+.024,top.y),float3(.014,.025,.014),9.,h);
                    box(ro,inv,float3(top.x,y+cap*2.+.102,top.y),float3(.0037,.102,.0037),6.,h);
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
        if(shape.center.w<0.&&shape.extent.x==.5&&shape.extent.y==.118){
            float3 lo=float3(1.e4),hi=-lo;
            for(uint j=i+1;j<i+uint(-shape.center.w);j++){
                Shape b=h.items[j];
                lo=min(lo,b.center.xyz-b.extent.xyz);
                hi=max(hi,b.center.xyz+b.extent.xyz);
            }
            float3 a=shape.center.xyz, r=shape.extent.xyz;
            lo=max(a-r,lo-.0005);hi=min(a+r,hi+.0005);
            shape.center.xyz=.5*(hi+lo);
            shape.extent.xyz=.5*(hi-lo);
        }
        city.items[base+i]=shape;
        top=max(top,shape.center.y+shape.extent.y);
    }
    city.index[xy.x+256*xy.y]=uint4(base,base+h.count,as_type<uint>(top+.002),0u);
}

// Used unchanged for the sun map and for ambiguous intersections.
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
        district(cell,ro,inv,h);
        if(edge.x<edge.y){enter=edge.x;edge.x+=span.x;cell.x+=way.x;}
        else {enter=edge.y;edge.y+=span.y;cell.y+=way.y;}
    }
    return h;
}

void lotBox(float3 ro,float3 inv,float3 center,float3 extent,float kind,thread Hit &h,float mask,thread bool &uncertain) {
    float3 quick=(center-ro)*inv, halfSize=abs(inv)*extent;
    float3 lo=quick-halfSize,hi=quick+halfSize;
    float nearT=max(lo.x,max(lo.y,lo.z)),farT=min(hi.x,min(hi.y,hi.z));
    float margin=.00002*max(1.,max(abs(inv.x),max(abs(inv.y),abs(inv.z))));
    if((mask<9.||mask>=32.)&&nearT>min(farT,h.d)+margin)return;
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
    if(abs(d-h.d)<eps&&(ro.y>5.5||kind==2.||kind==9.||(kind==8.&&h.kind==3.)))uncertain=true;
    if(d>farD||d>=h.d||(d<.00005&&kind!=4.))return;
    surface(ro,inv,center,extent,kind,h,a,b,d);
}
void intersectLot(int2 cell,float3 ro,float3 inv,thread Hit &h,device const City &city,thread bool &uncertain) {
    int2 xy=cell+int2(144,144);
    if(any(uint2(xy)>=uint2(256,320))){uncertain=true;return;}
    uint4 list=city.index[xy.x+256*xy.y];
    if(list.x==list.y)return;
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

// All three paths (eye, glass and water) use the same daylight and skyline.
float3 toSun(){return normalize(float3(.118,.203,-1.));}

// Coordinates invariant along the sunlight vector. Film plane spans 42 blocks
// across and 26 up in this sheared projection. Every pixel stores a world z,
// the first opaque intercept seen FROM the sun. The atlas is built only once.
using DayMap=texture2d<float,access::read>;
float depthAt(float2 pixel){
    float2 xy=pixel*float2(42./4096.,26./2048.)-float2(25.,6.);
    float3 o=float3(xy+float2(.118,.203)*36.,-36.);
    Hit h=referenceRay(o,-toSun(),144);
    return h.kind==0.?124.:o.z-toSun().z*h.d;
}
float sunVisible(DayMap field,float3 p) {
    float2 q=(p.xy+float2(.118,.203)*p.z+float2(25.,6.))*float2(4096./42.,2048./26.);
    if(q.x<0.||q.x>=4096.||q.y<0.||q.y>=2048.)return 1.;
    float z=field.read(uint2(q)).x;
    return smoothstep(-.032,.012,z-p.z);
}
float3 beam(){return float3(4.75,3.11,1.81);}
float sat(float x){return clamp(x,0.,1.);}
float fifth(float x){return x*x*x*x*x;}
float2 turn(float2 p){return float2(1.68*p.x-1.24*p.y,1.24*p.x+1.68*p.y)+9.21;}
float cloudShape(float2 p){
    float a=.52*noise2(p);p=turn(p);a+=.25*noise2(p);
    p=turn(p);a+=.135*noise2(p);p=turn(p);a+=.066*noise2(p);
    return a+.034*noise2(turn(p));
}
// Four corners of a lattice plane in one vector. Adjacent cells share the
// corner values, including at a change of height or wind direction.
float4 lattice(float x){
    float4 p=fract((x+float4(0.,1.,59.,60.))*.10317);
    p*=p+33.33;
    return fract((p+p)*p);
}
float reliefMapRaw(float2 xz);
using Lut=texture2d<float>;
kernel void makeLut(texture2d<float,access::write> image [[texture(0)]],uint2 xy [[thread_position_in_grid]]){
    if(xy.x>=5888u){
        int h=int(xy.x)-6656+59*(int(xy.y)-512);
        image.write(float4(lattice(float(h)).x,lattice(float(h+163)).x,0,0),xy);
        return;
    }
    if(xy.x>=256u){
        float2 c=float2(int2(xy)-int2(3072,2560))*.25;
        float h=reliefMapRaw(c);
        image.write(float4(h,0,0,0),xy);return;
    }
    int h=int(xy.x%64)+(int(xy.y)+2048*(int(xy.x/64)-2))*59;
    image.write(float4(lattice(float(h)).x,lattice(float(h+163)).x,0,0),xy);
}
float original(float3 p){
    float3 i=floor(p), f=fract(p);
    f=f*f*(3.-2.*f);
    float h=dot(i,float3(1.,163.,59.));
    float4 a=mix(lattice(h),lattice(h+163.),f.y);
    float2 z=mix(a.xy,a.zw,f.z);
    return mix(z.x,z.y,f.x);
}
float fineVapor(float3 p,Lut lut){
    float3 i=floor(p), f=fract(p);
    f=f*f*(3.-2.*f);
    float h=dot(i,float3(1.,163.,59.));
    constexpr sampler linear(coord::pixel,filter::linear,address::clamp_to_edge);
    float row=floor((h+.125)*(1./59.));
    float tile=floor(row/2048.);
    float2 uv=float2(h-row*59.+(tile+2.)*64.,row-tile*2048.)+f.xz+.5;
    float2 y=lut.sample(linear,uv).rg;
    return mix(y.x,y.y,f.y);
}
float vapor(float3 p,Lut lut){
    float3 i=floor(p), f=fract(p);
    f=f*f*(3.-2.*f);
    constexpr sampler linear(coord::pixel,filter::linear,address::clamp_to_edge);
    float2 uv=i.xz+float2(-14.,3.)*i.y+float2(6656.5,512.5)+f.xz;
    float2 y=lut.sample(linear,uv).rg;
    return mix(y.x,y.y,f.y);
}
float3 eddy(float3 p){
    return float3(1.64*p.x-1.23*p.z,2.05*p.y,1.23*p.x+1.64*p.z)+float3(7.3,9.1,3.7);
}
// Light through a humid coastal atmosphere. Saturation falls mainly at low elevation.
float3 airLight(float3 d) {
    float mu=dot(d,toSun());
    float scatter=.0019/pow(max(.021,1.021-mu),1.43);
    return float3(.38,.541,.787)*(.62+.16*mu*mu)
        +float3(1.,.533,.223)*(.111+.68*square(.5+.5*mu)+scatter*1.28);
}
float3 windCoord(float3 p,float t) {
    float h=p.y-34.;
    return (p-float3(.262+h*.006,.009,.076-h*.005)*t)*float3(.048,.082,.061)+float3(1.42,3.05,2.16);
}
float cloudBase(float3 q,Lut lut){
    return .68*vapor(q,lut)+.32*vapor(eddy(q),lut);
}
float lightThroughCloud(float3 p,float t,Lut lut) {
    float3 q=windCoord(p+toSun()*((34.-p.y)/toSun().y),t);
    float optical=smoothstep(.47,.74,cloudBase(q,lut));
    return 1.-.54*optical;
}
// World-space layer with height-dependent advection, turbulent erosion,
// a light ray into each billow, and front-to-back extinction.
float3 cloudBank(float3 c,float3 eye,float3 d,float t,bool detailed,float jitter,Lut lut) {
    float a=d.y;
    if(a<=.058)return c;
    float mu=dot(d,toSun()), sunward=.5+.5*mu;
    float3 high=eye+d*((102.-eye.y)/a);
    float2 p=(high.xz-float2(.47,.19)*t)*float2(.009,.032);
    p.y+=1.13*noise2(p*.42);
    float veil=smoothstep(.48,.74,cloudShape(p+.42*noise2(p*.83)));
    c=mix(c,float3(.94,.884,.835)*(.68+.76*sunward),veil*.26*smoothstep(.086,.42,a));
    float span=14./a;
    // Geometric steps along the ray, so near wisps receive more samples
    // and the low sun never resolves a stack of parallel slices.
    float stepLen=span/(detailed?26.:4.);
    float nearD=(28.-eye.y)/a;
    float extinction=1.;
    float3 inscatter=float3(0);
    float rim=.031/(.031+max(.0,1.-mu));
    float3 cloudAmbient=mix(float3(.195,.267,.37),float3(.546,.522,.518),sunward);
    float3 solar=float3(1.50,1.069,.715)*(.77+.42*sunward+2.24*rim);
    float along=nearD;
    if(detailed){
        float u=log(nearD+14.)/.032;
        along=exp(.032*floor(u))-14.;
    }
    for(int i=0;i<(detailed?45:4);i++){
        if(along>nearD+span)break;
        if(detailed)stepLen=(14.+along)*.032519;
        float dist=along+(detailed?mix(.5,jitter,.29):.5)*stepLen;
        along+=stepLen;
        if(dist<nearD)continue;
        float3 x=eye+d*dist;
        float3 q=windCoord(x,t);
        float h=(x.y-28.)/14.;
        float envelope=.497+.394*square(h-.33)+.175*(1.-smoothstep(.0,.22,h));
        float m=cloudBase(q,lut);
        if(abs(m-(envelope-.124))<.004)m=.68*original(q)+.32*original(eddy(q));
        if(m<envelope-.124)continue;
        float3 r=eddy(eddy(q))+float3(.031*t,-.022*t,.0);
        float shape=.79*m+.21*fineVapor(r,lut);
        if(detailed) {
            r=eddy(r);
            shape+=.126*(fineVapor(r,lut)-.5)+.08*(fineVapor(eddy(r),lut)-.5)+.035*(fineVapor(eddy(eddy(r)),lut)-.5);
        }
        float rho=smoothstep(envelope,envelope+.19,shape)*smoothstep(.0,.095,h)*(1.-smoothstep(.82,1.,h));
        if(rho<=.001)continue;
        float sunDensity=cloudBase(q+float3(.021,.055,-.216),lut);
        float thickness=max(0.,sunDensity-envelope+.065)*(1.13-h*.69);
        float light=exp(-8.7*thickness-.81*rho);
        float3 shade=cloudAmbient*(.61+.6*h)+solar*light;
        float opacity=1.-exp(-rho*min(4.8,stepLen*.21));
        inscatter+=shade*(opacity*extinction);
        extinction*=1.-opacity;
        if(extinction<.012)break;
    }
    float clarity=exp(-.0029*nearD)*smoothstep(.058,.23,a);
    return mix(c,c*extinction+inscatter,clarity);
}
// The high country is a continuous height field beyond the city. Long folds
// run inland from a broken coast. Erosion narrows the ridges at high elevation.
float reliefMapRaw(float2 xz){
    float2 q=(xz+float2(.0,36.))*float2(.013,.016);
    float weathering=noise2(q*.58+31.4);
    float range=max(-xz.x-73.,max(xz.y-121.,xz.x-146.));
    float coast=smoothstep(-20.,135.,range+86.*(weathering-.48));
    float slope=smoothstep(-202.,-47.,xz.y+32.*weathering);
    float2 p=q+float2(.75,.34)*noise2(q*.81);
    float f=.55*(1.-abs(noise2(p)*2.-1.))+.45*noise2(.79*p+1.8);
    p=turn(p);
    f+=.445*(1.-abs(noise2(p)*2.-1.)); p=turn(p);
    f+=.24*(1.-abs(noise2(p)*2.-1.)); p=turn(p);
    f+=.115*(1.-abs(noise2(p)*2.-1.)); p=turn(p);
    f+=.068*(1.-abs(noise2(p)*2.-1.)); p=turn(p);
    f+=.034*(1.-abs(noise2(p)*2.-1.)); p=turn(p);
    f+=.017*(1.-abs(noise2(p)*2.-1.));
    float high=.17+.68*weathering+.23*noise2(q*.26);
    return (2.4+41.*high*f*.544*(.53+.47*f*.544))*slope*coast;
}
float quickHeight(float2 p,Lut lut){
    constexpr sampler bilin(coord::pixel,filter::linear,address::clamp_to_edge);
    return lut.sample(bilin,p*4.+float2(3072.5,2560.5)).x;
}
float3 skyline(float3 eye,float3 d,float3 c,float3 haze,float t,bool detailed,Lut lut) {
    float2 dir=d.xz/max(.0001,length(d.xz));
    float dip=sqrt(max(.0,2.*eye.y/98000.));
    float altitude=d.y+dip;
    float sea=1.-smoothstep(-.0011-.29*dip,.0011+.29*dip,altitude);
    float facing=pow(sat(dot(dir,normalize(toSun().xz))),48.);
    float shoreward=smoothstep(-.84,.12,dir.y);
    float3 ocean=mix(float3(.055,.103,.137),haze,(.505+.33*shoreward)*exp(min(0.,altitude)*4.6));
    ocean+=float3(.81,.55,.305)*facing*.247;
    if(altitude<.01 && eye.y>1.){
        // Distant harbour air obscures the end of the near geometry.
        float2 p=eye.xz+dir*(eye.y/max(.024,-d.y));
        float wisps=cloudShape((p-float2(.092,.032)*t)*.061);
        float humidity=smoothstep(1.,11.,eye.y)*(.27+.47*wisps);
        ocean=mix(ocean,haze,humidity);
        ocean+=float3(.76,.43,.196)*facing*.148*noise2(p*float2(.14,1.7));
    }
    c=mix(c,ocean,sea);
    if(d.y<-.47||d.y>.212||dir.y<-.86||!detailed)return c;
    // Fixed ground radii along an azimuth. Higher rays must see the
    // very same ridge samples as lower rays, including at a grazing peak.
    float3 scan=d/max(.001,length(d.xz));
    if(eye.y+scan.y*63.+.021<0.)return c;
    float range=63.,prevD=range;
    float3 pos=float3(0.);

    for(int i=0;i<71;i++){
        float j=float(i);
        range=64.+j*(1.68+.09*j);
        if(eye.y+scan.y*range>50.||prevD>=625.)break;
        pos=eye+scan*range;
        float alt=pos.y+range*range/196000.;
        if(alt<=0.&&eye.y+scan.y*prevD+prevD*prevD/196000.<=.12)break;
        float ht=quickHeight(pos.xz,lut);
        if(alt>ht+.25){prevD=range;continue;}
        if(alt>ht-.25||ht<.1)ht=reliefMapRaw(pos.xz);
        float v=alt-ht;
        if(v<=0.) {
            if(v>pos.y+.5*range*range/98000.-.01)break;
            float a=prevD,b=range;
            for(int k=0;k<4;k++){
                float m=.5*(a+b);
                float3 p=eye+scan*m;
                float ht=quickHeight(p.xz,lut);
                float y=p.y+m*m/196000.;
                if(abs(y-ht)<.25)ht=reliefMapRaw(p.xz);
                if(y>ht)a=m;else b=m;
            }
            float at=.5*(a+b);
            pos=eye+scan*at;
            float height=pos.y+at*at/196000.;
            if(height<=.12||at>=625.)break;
            float eps=.00158*at;
            float h=quickHeight(pos.xz,lut);
            float east=quickHeight(pos.xz+float2(eps,0),lut);
            float north=quickHeight(pos.xz+float2(0,eps),lut);
            float3 normal=normalize(float3(h-east,eps,h-north));
            float3 across=pos+toSun()*10.;
            float occlusion=smoothstep(-2.,3.,across.y-quickHeight(across.xz,lut));
            float sun=occlusion*sat(dot(normal,toSun()));
            float rough=cloudShape(pos.xz*.37+pos.y*.17);
            float crest=smoothstep(20.,27.,height-4.*rough)*smoothstep(.42,.87,normal.y);
            float3 rock=mix(float3(.026,.05,.057),float3(.064,.077,.101),smoothstep(6.,18.,height));
            rock=mix(rock,float3(.601,.74,.895),crest);
            rock*=.54+.81*rough;
            float3 terrain=rock*(float3(.33,.49,.64)*(.48+.52*normal.y)+beam()*sun*.557);
            float valley=noise2(pos.xz*.08-float2(.013,.005)*t);
            float fog=exp(-max(0.,height-5.*valley)/5.8);
            float depth=at*(.00382+.0037*fog)+.87*fog;
            float3 air=mix(haze,float3(.135,.241,.415),.61*smoothstep(4.,20.,height));
            air+=float3(.127,.089,.066)*fog*valley;
            float3 mountains=mix(air,terrain,exp(-depth*float3(1.01,.94,.844)));
            return mix(c,mountains,smoothstep(.12,2.8,height)*(1.-smoothstep(420.,625.,at)));
        }
        prevD=range;

    }
    return c;
}
float3 sky(float3 eye,float3 d,float time,bool detailed,float jitter,Lut lut){
    float a=max(0.,d.y), mu=dot(toSun(),d);
    float dist=length(d-toSun());
    float3 blue=float3(.037,.115,.268)*(.88+.36*mu*mu);
    float3 horizon=airLight(d);
    float3 c=mix(blue,horizon,exp(-a*5.66));
    c+=float3(1.,.587,.265)*(.009/(.006+square(dist))+.146*exp(-17.*a));
    c+=float3(1.,.692,.341)*(46.*(1.-smoothstep(.00375,.0055,dist))+
        .29*exp(-dist*8.)+.00073/(.000062+dist*dist));
    c=cloudBank(c,eye,d,time,detailed,jitter,lut);
    if(d.y<.24)c=skyline(eye,d,c,horizon,time,detailed,lut);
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
    float column=distance*(.00275+.0125*layer(o.y,y1,3.6)+.023*layer(o.y,y1,.85));
    float3 trans=exp(-column*float3(.85,1.,1.19));
    return mix(airLight(d),c,trans);
}
// Sample the part of the eye ray below the inversion, stopping at the first
// visible surface. Wind shear advects the wisps faster than the harbour fog.
float3 marineLayer(float3 c,float3 eye,float3 d,float limit,float t,float jitter,DayMap field,Lut lut) {
    if(limit<.18)return c;
    float start=0.,end=min(limit,66.);
    if(eye.y>6.2){
        if(d.y>=-.00001)return c;
        start=(6.2-eye.y)/d.y;
    }else if(d.y>.0001)end=min(end,(6.2-eye.y)/d.y);
    if(start>=end)return c;
    float delta=(end-start)*.125;
    float total=0.,lit=0.;
    float3 glow=airLight(d);
    for(int i=0;i<8;i++){
        float dist=start+(float(i)+mix(.5,jitter,.62*smoothstep(.74,3.,delta)))*delta;
        float3 p=eye+d*dist;
        float y=max(p.y,0.);
        float3 q=(p-t*float3(.078+.014*y,.0,.034-.009*y))*float3(.147,.312,.188);
        float3 ed=eddy(q);
        float large=vapor(q,lut);
        float mid=vapor(ed+float3(.0,-.021*t,.0),lut);
        float3 flake=eddy(ed)+float3(.038*t,.0,.024*t);
        float texture=.53*large+.263*mid+.141*vapor(flake,lut)+.066*fineVapor(eddy(flake),lut);
        float envelope=1.-smoothstep(1.6,5.95,y+1.56*(mid-.59));
        float low=smoothstep(.14,1.4,y);
        float bay=smoothstep(-28.,-4.,p.z);
        float density=smoothstep(.476,.757,texture)*envelope*(.08+.92*low)*(.1+.9*bay);
        density*=1.-smoothstep(41.,65.,dist);
        float thickness=density*delta*.226;
        float weight=(1.-exp(-thickness))*exp(-total);
        float light=.76+.24*smoothstep(.44,3.9,y);
        if(dist<9.)light+=.24*(sunVisible(field,p)-.6)*(1.-smoothstep(3.,9.,dist));
        lit+=weight*light;
        total+=thickness;
    }
    float opacity=1.-exp(-total);
    float3 fill=.32*glow+float3(.07,.108,.151);
    float3 sunlight=.358*glow+float3(.171,.089,.036);
    return c*(1.-opacity)+fill*opacity+sunlight*lit;
}
float3 ambient(float3 n,float y){
    float up=.52+.48*n.y;
    float courtyard=.23+.77*smoothstep(.09,2.8,y);
    return float3(.295,.399,.52)*(.175+1.05*up)*mix(courtyard,1.,.44*max(n.y,0.))
        +float3(.177,.106,.06)*(.135+.78*max(0.,-n.y)+.32*courtyard);
}
// Project the city onto a 1/32-block grid normal to world Z.
// Each cell stores a conservative lit interval and a guaranteed shadow
// interval. The unused middle band still traces the original model.
kernel void makeLight(device City &city [[buffer(0)]],uint2 xy [[thread_position_in_grid]]) {
    float2 u=(float2(xy)+.5)/32.-float2(23.,4.);
    float2 slope=float2(.118,.203);
    // Radius of a tile + 1.375e-3 blocks for rounding and shared offsets.
    float tol=.017;
    float clear=200., dark=200., second=200.;
    uint first=0u;
    int start=int(floor((u.y-5.60)/.203))-1;
    for(int z=start;z<start+32;z++){
        if(float(z)>dark+.1)break;
        float line=u.x-.118*(float(z)+.5);
        for(int x=int(floor(line-.14));x<=int(floor(line+.14));x++){
            uint4 list=city.index[(x+144)+(z+144)*256];
            if(u.y-.203*(float(z)+1.04)-tol>as_type<float>(list.z))continue;
            float3 lo=float3(float(x),.0,float(z));
            float3 hi=lo+float3(1.,5.44,1.);
            uint group=0, nested=0;
            for(uint i=list.x;i<list.y;i++){
                Shape shape=city.items[i];
                float3 c=shape.center.xyz, e=shape.extent.xyz;
                float k=shape.center.w, m=shape.extent.w;
                if(k<0.){
                    if(i<group)nested=i+uint(-k);
                    if(i>=group){
                        group=i+uint(-k);
                        lo=max(c-e,float3(x,0,z));
                        hi=min(c+e,float3(x+1,5.44,z+1));
                    }
                    continue;
                }
                if(m>=9.&&m<32.)c.y+=m<16.?.009:m==25.?.013:-.006;
                float2 a=(u-c.xy-e.xy-tol)/slope, b=(u-c.xy+e.xy+tol)/slope;
                float nearZ=max(c.z-e.z-.001,max(a.x,a.y));
                float farZ=min(c.z+e.z+.001,min(b.x,b.y));
                if(nearZ>farZ)continue;
                if(nearZ<clear){
                    second=clear;
                    clear=nearZ;
                    first=i;
                }else second=min(second,nearZ);
                // Only a fully opaque box inside the lot and its
                // broad phase can prove a shadow for the whole light tile.
                if(i>=nested&&k!=4.&&k<11.){
                    float3 l=max(c-e,i<group?lo:float3(x,0,z));
                    float3 r=min(c+e,i<group?hi:float3(x+1,5.44,z+1));
                    float2 w=(u-r.xy+tol)/slope, v=(u-l.xy-tol)/slope;
                    if(max(l.z+.001,max(w.x,w.y))<=min(r.z-.001,min(v.x,v.y)))
                        dark=min(dark,farZ);
                }
            }
        }
    }
    city.lights[xy.x+1024*xy.y]=uint4(as_type<uint>(clear),as_type<uint>(dark),first,as_type<uint>(second));
}

float visibility(float3 p,float3 n,device const City &city){
    if(dot(n,toSun())<=0.)return 0.;
    float3 ro=p+.00028*n;
    float2 uv=ro.xy+float2(.118,.203)*ro.z;
    uint2 xy=uint2(int2(floor((uv+float2(23.,4.))*32.)));
    if(all(xy<uint2(1024,512))&&ro.y>=0.&&ro.y<=5.5){
        uint4 data=city.lights[xy.x+1024*xy.y];
        if(ro.z>as_type<float>(data.y))return 0.;
        bool lit=ro.z<as_type<float>(data.x);
        if(!lit && ro.z<as_type<float>(data.w)){
            Shape s=city.items[data.z];
            float m=s.extent.w;
            float3 c=s.center.xyz;
            if(m>=9.&&m<32.)c.y+=m<16.?.009:m==25.?.013:-.006;
            float3 a=(c-ro)/toSun()-s.extent.xyz/abs(toSun());
            lit=s.center.w!=4. && max(a.x,max(a.y,a.z))<-.00004;
        }
        if(lit){
            // The projection misses both independent landmarks.
            if(!(abs(uv.x+3.454)<2.26&&uv.y>9.10)&&!(abs(uv.x)<1.04&&uv.y<.64&&uv.y>-.10))return 1.;
            Hit h;
            h.d=100.; h.kind=0.;
            landmark(ro,1./toSun(),h);
            return h.kind>0.?0.:1.;
        }
    }
    return castRay(ro,toSun(),32,city).kind>0.?0.:1.;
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
float3 reflected(float3 p,float3 dir,float w,float time,int steps,DayMap field,device const City &city,Lut lut) {
    Hit a=castRay(p,dir,steps,city);
    if(a.kind==0.&&a.d>=100.)return sky(p,dir,time,false,.5,lut);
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
    if(h.kind==1.||h.kind==5.){
        // Weathered roof membranes, paired pipes, maintenance path and
        // occasional planted terraces clear of the equipment apron.
        float2 side=age<.5?offset:offset.yx;
        float pipe=AA(abs(side.y+.063)-.009,.003,w)*AA(side.x,.16,w);
        float track=AA(abs(side.x)-.092,.021,w)*smoothstep(.02,.07,lip);
        float herb=step(.847,age)*AA(side.y-.112,.061,w)*smoothstep(.023,.082,lip);
        top=mix(top,light*float3(.105,.159,.058)*(.52+.83*chips),herb);
        top=mix(top,light*float3(.562,.53,.486),track*.68);
        top=mix(top,light*float3(.412,.447,.472),pipe);
        top*=1.-.26*AA(abs(side.y+.079)-.009,.005,w)*AA(side.x,.16,w);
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
float3 architecture(float3 p,float3 rd,Hit h,float px,float time,DayMap field,device const City &city,Lut lut,float sun) {
    float3 n=h.n,q=p-h.c;
    float cosine=max(.015,-dot(rd,n));
    float w=px*h.d/max(.16,cosine);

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
    float2 look=float2(abs(n.x)>.5?rd.z:rd.x,rd.y);
    float2 sunXY=float2(abs(n.x)>.5?toSun().z:toSun().x,toSun().y);
    float cone=px*h.d;
    float fx=cone*bays*sqrt(1.+square(look.x/max(.12,cosine)));
    float fy=cone*floors*sqrt(1.+square(look.y/max(.12,cosine)));
    bool curtain=!stone&&!loft;
    float tintId=rnd(h.c.xz+7.17);
    float horizontal=repeatLine(st.y,loft?.194:stone?.145:mix(.027,.086,tintId),fy);
    float vertical=repeatLine(st.x,loft?.143:stone?.079:mix(.016,.045,seed),fx);
    float fillet=repeatLine(st.x*.25,.023,fx*.25);
    float course=repeatLine(st.y*.25,.021,fy*.25);
    float distanceToCorner=extent-abs(offset);
    float glass=(1.-vertical)*(1.-horizontal);
    float rib=tower?repeatLine(st.x*.25,.073,fx*.25):fillet;
    if(tower||stone)glass*=1.-rib;
    glass*=1.-AA(distanceToCorner,.009,w);
    // At distance a pane covers a handful of pixels. Integrate the strip
    // of ceiling and opaque spandrel, retaining the mullions and blind groups.
    float3 metal=mix(float3(.083,.106,.119),float3(.67,.648,.59),tintId);
    float3 glazing=mix(float3(.256,.498,.532),float3(.697,.75,.839),seed);
    float suite=rnd(float2(floor(block.x*.25),block.y)+h.c.xz);
    float open=smoothstep(.24,.8,suite);
    float blindsAt=mix(.23,.88,open)+.085*(id-.5);
    float shadesOn=smoothstep(blindsAt-.015-fy*.5,blindsAt+.015+fy*.5,uv.y);
    float skyShare=smoothstep(-.46,.68,rd.y)*smoothstep(.0,1.9,p.y);
    float3 distant=0.;
    float aerial=smoothstep(.018,.035,cone);
    if(aerial>0.){
        float3 wall=loft?float3(.32,.193,.122):stone?float3(.427,.41,.369):metal;
        float panel=repeatLine(st.y-.18,.088,fy);
        float3 glassSky=glazing*mix(float3(.022,.033,.052),float3(.32,.397,.51),skyShare);
        float3 window=glassSky*(.762+.14*row+.15*id)+float3(.05,.045,.035)*shadesOn*(.3+.7*row);
        window+=.15*float3(1.,.77,.52)*step(.937,suite)*(.32+.68*row);
        float3 trim=wall*l*(.74+.21*row+.083*id);
        distant=mix(trim,window,.98*glass*(1.-.35*panel))*(.7+.3*smoothstep(.03,.35,p.y));
        if(aerial>=1.)return distant;
    }
    float3 facade=concrete(float2(x,p.y),w);
    if(loft) {
        float brick=grid(x*142.+.5*floor(p.y*284.),p.y*284.,w*142.,w*284.,.029,.064);
        facade*=mix(float3(.68,.33,.20),float3(1.1,.71,.46),seed*3.)*(1.-brick*.34);
    }else if(!stone) {
        facade=tower?float3(.41,.413,.4):metal;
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
    float lamp=step(.91-.117*row,id)*step(.24,row);
    float inside=1.-smoothstep(.32,.55,abs(room.x-.5));
    float tubes=AA(progress-.52,.049,fy)*AA(room.x-.5,.345,fx)*ceiling;
    float shades=repeatLine(insetUV.x*6.+id,.185,fx*6.)*step(.73,id);
    float interior=.043+.192*inside+.15*blind+.138*ceiling+2.07*tubes;
    interior*=.99-.44*blinds-.33*off-.215*furniture-.25*shades;
    float3 bulbs=mix(float3(.89,.72,.52),float3(1.33,.656,.238),row);
    float3 roomLight=bulbs*lamp*interior*.72;
    roomLight=mix(roomLight,bulbs*.018,smoothstep(.38,1.15,max(fx,fy)));
    float3 tint=mix(float3(.328,.587,.713),float3(.777,.8,.754),seed);
    if(!loft&&!stone&&!tower&&seed>.6)tint*=float3(.839,1.01,1.022);
    if(tower)tint=float3(.532,.738,.815);
    float3 pane=.014*tint+.005*l+roomLight*(.59+.32*row);
    pane+=(.017+.024*off+.015*ceiling)*tint*ambient(n,p.y);
    pane+=.016*beam()*sun*sunMask*(.47+.46*off);
    float blindsDown=1.-smoothstep(.39,.43,uv.y-(id-.58)*1.9);
    pane+=(.93-.49*blinds)*blindsDown*float3(.05,.047,.034)*(.21+l)*(.34+.73*row);
    float fresnel=.189+.61*fifth(1.-cosine);
    float range=1.-smoothstep(5.,14.,h.d);
    float3 r=reflect(rd,n);
    float3 env=mix(float3(.066,.12,.173),float3(.79,.82,.86),smoothstep(-.28,.42,r.y));
    if(range>.001 && glass>.008){
        float wobble=.018*(1.-smoothstep(.13,.75,fx));
        float3 dir=normalize(r+wobble*(float3(id-.5,row-.5,.3)+float3(uv.x,uv.y,uv.x)-.5));
        env=mix(env,reflected(p+n*.00027,dir,w,time,13,field,city,lut),range);
    }
    float spec=pow(max(0.,dot(r,toSun())),690.)*sun;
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
        pane=mix(pane,.046*tint+l*.020,spandrel*.62);
    }
    // Horizontal glass bands mirror the sky more strongly above the
    // facing roofline. The cloth blinds and ceiling strips sit behind it.
    float grouping=AA(uv.y-.827,.013,fy)*step(.63,suite);
    float skyRef=skyShare*(.07+.27*fifth(1.-cosine));
    float sheers=repeatLine(st.y*18.,.167,fy*18.);
    float3 linen=float3(.78,.735,.638)*(.024+.113*shadesOn)*(.71+.42*suite-.18*sheers);
    pane+=linen*(.45+.55*row)+glazing*skyRef+float3(.41,.425,.394)*grouping;
    if(curtain){
        float band=repeatLine(st.y-.165,.082,fy);
        pane=mix(pane,pane*.54+glazing*(.024+.069*skyShare),band*.84);
        float joints=repeatLine(st.x*.333333,.011,fx*.333333);
        float3 fin=metal*(ambient(n,p.y)+beam()*sun*(.13+.23*sat(sunXY.x)));
        pane=mix(pane,fin,joints*.81);
        pane*=.93+.116*id;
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
        color+=float3(1.,.58,.24)*warm*(.062*storefront+1.28*ceiling)*(1.-col);
        color=mix(color,l*float3(.11,.07,.047),AA(p.y-.167,.01,w));
    }
    return mix(color,distant,aerial);
}

float3 ground(float3 p,float3 rd,float distance,float time,float px,DayMap field,device const City &city,Lut lut,float sun){
    float w=px*distance/max(.1,-rd.y);
    float2 c=floor(p.xz)+.5;
    float lane=min(abs(p.x),abs(p.x+18.));
    if(p.x> -18.&&p.x<0.)lane=min(lane,abs(p.z-20.));
    bool water=lane<.316||shore(c)<0.;
    float3 up=float3(0,1,0);

    if(!water){
        float2 s=abs(fract(p.xz+.5)-.5);
        float d=min(s.x,s.y),along=s.x<s.y?p.z:p.x;
        float path=smoothstep(.071,.086,d);
        float stripes=AA(d-.063,.002,w)+AA(d-.005,.0016,w)*repeatLine(along*7.,.27,w*7.);
        float junction=max(s.x,s.y);
        float crossing=AA(junction-.102,.019,w)*AA(d,.061,w)*repeatLine(d*68.,.225,w*68.);
        stripes=stripes*smoothstep(.073,.085,junction)+crossing*.88+AA(junction-.135,.0028,w)*AA(d,.06,w);
        float2 stonePaving=p.xz*float2(28.,57.);
        float paving=grid(stonePaving.x,stonePaving.y,w*28.,w*57.,.019,.041);
        float fading=noise2(p.xz*13.);
        float3 albedo=concrete(p.xz,w)*(.149+.32*path)*(1.-.41*paving*path)+(.165+.28*fading)*stripes;
        float park=smoothstep(.51,.68,noise2(p.xz*1.57));
        albedo=mix(albedo,float3(.049,.086,.023),park*path);
        // A local lane per street. Traffic follows the road through
        // contiguous blocks. The canal has its own uninterrupted towpath.
        if(lane>.94&&d<.073){
            float lateral=fract((s.x<s.y?p.x:p.z)+.5)-.5;
            float drive=sign(lateral);
            float u=along*drive-time*(s.x<s.y?.149:.173);
            float k=rnd(float2(floor(u*3.5),floor((s.x<s.y?p.x:p.z)+.5)+drive*.53));
            float z=(fract(u*3.5)-.5)/3.5;
            float side=d-.034;
            float body=AA(side,.014,w)*AA(z,.036,w)*step(.43,k);
            float glass=AA(side,.011,w)*AA(abs(z)-.018,.006,w);
            float3 paint=mix(float3(.044,.052,.068),float3(.75,.737,.677),smoothstep(.62,.91,k));
            albedo=mix(albedo,mix(paint,float3(.065,.132,.17),glass),body);
        }
        return albedo*(ambient(up,.01)*.62+beam()*sun*toSun().y);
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
    float3 env=reflected(p+up*.00031,r,w*.55,time,26,field,city,lut);
    float glancing=smoothstep(.019,.22,w)*bay;
    float aligned=pow(sat(dot(r,toSun())),104.);
    float3 remote=float3(.137,.206,.274)+float3(.813,.538,.308)*aligned;
    float3 softSky=mix(float3(.172,.258,.352),airLight(rd),.47+.19*chop);
    env=mix(env,softSky,bay*(.208+.24*chop));
    env=mix(env,remote,.77*glancing);
    float spec=(pow(sat(dot(r,toSun())),1420.)*(1.+3.*bay)+aligned*bay*.089)*sun;
    float3 body=float3(.010,.027,.03)*(.52+.68*sun+.21*noise2(q*4.));
    float3 color=mix(body,env,F)+beam()*spec*(.41+F);
    float lit=noise2(p.xz*float2(7.,23.)+time*.35);
    color+=float3(.01,.021,.027)*lit*sun;
    color+=float3(.96,.71,.43)*pow(sat(dot(r,toSun())),61.)*.056*sun;
    color+=bay*float3(.012,.031,.041)*(.45+.42*noise2(p.xz*.5));
    color+=bay*float3(1.,.61,.3)*.218*pow(sat(dot(rd.xz/max(.001,length(rd.xz)),normalize(toSun().xz))),79.)*exp(5.*rd.y);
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
float3 picture(float2 pixel,constant float4 *f,DayMap field,device const City &city,Lut lut) {
    float2 size=f[0].xy;
    float high=min(size.y,size.x/2.12);
    float2 uv=(pixel-size*.5)*float2(2.,-2.)/high;
    if(abs(uv.y)>1.)return float3(0);
    float3 eye=f[1].xyz;
    float3 rd=normalize(f[2].xyz+f[1].w*(uv.x*f[3].xyz+uv.y*f[4].xyz));
    float px=f[1].w*2./high;
    float time=f[0].z;
    float jitter=rnd(pixel*float2(1.261,.894));
    Hit h=castRay(eye,rd,72,city);
    float3 p=eye+h.d*rd;
    float3 col=float3(0);
    if(h.d<93.){
        float3 n=h.kind==0.?float3(0.,1.,0.):h.n;
        float sun=visibility(p,n,city)*lightThroughCloud(p,time,lut);
        col=h.kind==0.?ground(p,rd,h.d,time,px,field,city,lut,sun):architecture(p,rd,h,px,time,field,city,lut,sun);
        float seaWeight=(1.-smoothstep(-24.,-13.,p.z));
        float waterRange=sat(1.-(p.y+.005)*12.)*seaWeight*(h.kind==0.?1.:0.);
        col=mist(col,eye,rd,h.d*(1.-.82*waterRange));
    }
    if(h.d>46.)col=mix(col,sky(eye,rd,time,true,jitter,lut),smoothstep(46.,93.,h.d));
    col=marineLayer(col,eye,rd,h.d,time,jitter,field,lut);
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
    c+=grain*.009;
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
                      DayMap field [[texture(0)]],device const City &city [[buffer(1)]],Lut lut [[texture(1)]]) {
    return float4(picture(v.position.xy,frame,field,city,lut),1);
}
