#include <metal_stdlib>
using namespace metal;
#include "scorecut.part"

// RUNOUT. All lengths in the turntable shot are relative to the platter radius.
constant float PI2 = 6.28318530718f;
float rise(float a, float b, float x) { return smoothstep(a,b,x); }
float band(float x, float w, float blur) { return 1.0f-rise(w,w+blur,abs(x)); }
float sq(float x) { return x*x; }
float hash21(float2 p) {
    float3 p3 = fract(float3(p.x,p.y,p.x)*float3(.1031f,.1030f,.0973f));
    p3 += dot(p3,p3.yzx+33.33f);
    return fract((p3.x+p3.y)*p3.z);
}
float2 turn(float2 p,float a) {
    return float2(p.x*cos(a)-p.y*sin(a),p.x*sin(a)+p.y*cos(a));
}
float3 viewRay(float3 from,float3 at,float2 uv,float spread,float roll) {
    float3 forward=normalize(at-from);
    float3 right=normalize(cross(forward,float3(0,1,0)));
    float3 up=cross(right,forward);
    float2 v=turn(uv,roll)*spread;
    return normalize(forward+right*v.x+up*v.y);
}
float needleBeat(float t) {
    float b=fmod(max(0.0f,t),2.0f);
    float e=b>=1.5f?b-1.5f:(b>=.75f?b-.75f:b);
    if(t<.5f || (t>=64.0f && t<66.0f)) return 0.0f;
    if(t<.75f) e=t-.5f;
    return exp(-9.0f*e);
}
// Filter narrow periodic markings before they become smaller than a pixel.
float periodic(float p,float width,float pixel) {
    float w=clamp(pixel,.018f,.45f);
    float d=abs(fract(p+.5f)-.5f);
    float wave=1.0f-rise(max(0.0f,width-w*.5f),width+w*.5f,d);
    return mix(wave,width*2.0f,rise(.28f,.9f,pixel));
}
struct Hit { float d; float3 n; int material; };
float3 rayInverse(float3 dir) {
    return float3(1.0f)/(dir+select(float3(-.000001f),float3(.000001f),dir>=float3(0)));
}
float boxEntry(float3 rel,float3 dir,float3 extent,thread float3 &normal) {
    float3 inv=rayInverse(dir);
    float3 t1=(-extent-rel)*inv, t2=(extent-rel)*inv;
    float3 lo=min(t1,t2), hi=max(t1,t2);
    float t=max(lo.x,max(lo.y,lo.z));
    if(t<=.0002f || t>min(hi.x,min(hi.y,hi.z))) return 1e5f;
    normal=lo.x>=max(lo.y,lo.z)?float3(-sign(dir.x),0,0):
           (lo.y>=lo.z?float3(0,-sign(dir.y),0):float3(0,0,-sign(dir.z)));
    return t;
}
float sphereEntry(float3 rel,float3 dir,float radius) {
    float b=dot(rel,dir), c=dot(rel,rel)-radius*radius, k=b*b-c;
    return k>0.0f?-b-sqrt(k):1e5f;
}
void rod(float3 ro,float3 rd,float3 a,float3 b,float radius,int mat,thread Hit &hit) {
    float3 v=b-a, oc=ro-a;
    float len=length(v); v/=len;
    float dv=dot(rd,v), ov=dot(oc,v);
    float3 dy=rd-v*dv, oy=oc-v*ov;
    float aa=dot(dy,dy), bb=dot(dy,oy), cc=dot(oy,oy)-radius*radius;
    float disc=bb*bb-aa*cc;
    if(disc>0.0f && aa>.000001f) {
        float t=(-bb-sqrt(disc))/aa, height=ov+t*dv;
        if(t>.0002f && t<hit.d && height>0.0f && height<len) {
            hit.d=t;hit.n=normalize(oy+t*dy);hit.material=mat;
        }
    }
    float3 end=ov+dv*max(0.0f,-dot(rd,oc))<.5f*len?a:b;
    float t=sphereEntry(ro-end,rd,radius);
    if(t>.0002f && t<hit.d) {hit.d=t;hit.n=normalize(ro+t*rd-end);hit.material=mat;}
}
void taper(float3 ro,float3 rd,float3 a,float3 b,float ra,float rb,int material,thread Hit &h) {
    float3 axis=b-a;
    float len=length(axis); axis/=len;
    float3 rel=ro-a;
    float ad=dot(rd,axis), ay=dot(rel,axis), slope=(rb-ra)/len;
    float3 dr=rd-ad*axis, pr=rel-ay*axis;
    float rad=ra+slope*ay;
    float A=dot(dr,dr)-sq(slope*ad), B=dot(dr,pr)-rad*slope*ad, C=dot(pr,pr)-rad*rad;
    float discriminant=B*B-A*C;
    if(discriminant<=0.0f || A<=.000001f) return;
    float d=(-B-sqrt(discriminant))/A, y=ay+ad*d;
    if(d<.0002f || d>=h.d || y<0.0f || y>len) return;
    float3 n=normalize(pr+d*dr-axis*slope*(ra+slope*y));
    if(material==7) {
        float angle=floor(atan2(n.z,n.x)*1.27324f+.5f)*.785398f;
        n=normalize(float3(cos(angle),n.y*1.34f,sin(angle)));
    }
    h.d=d;h.n=n;h.material=material;
}
void headBox(float3 ro,float3 rd,float3 center,float3 extent,float3 ex,float3 ey,float3 ez,
             int mat,thread Hit &hit) {
    float3 r=ro-center, normal;
    float3 local=float3(dot(r,ex),dot(r,ey),dot(r,ez));
    float3 dir=float3(dot(rd,ex),dot(rd,ey),dot(rd,ez));
    float d=boxEntry(local,dir,extent,normal);
    if(d<hit.d) {
        float3 p=local+dir*d;
        float bevel=min(.018f,min(extent.x,min(extent.y,extent.z))*.42f);
        normal=normalize(sign(p)*max(abs(p)-(extent-bevel),float3(0)));
        hit.d=d;hit.n=ex*normal.x+ey*normal.y+ez*normal.z;hit.material=mat;
    }
}
// Long studio softboxes reflected in the black lacquer and brushed aluminium.
float3 studio(float3 d) {
    float3 col=mix(float3(.016f,.024f,.038f),float3(.095f,.126f,.16f),rise(-.15f,.75f,d.y));
    float soft=exp(-sq((dot(d,normalize(float3(.54f,.70f,-.46f)))-1.0f)*7.0f));
    col+=float3(.66f,.78f,.93f)*soft;
    float key=exp(-sq((d.x+.61f)*5.6f)-sq((d.y-.43f)*2.9f))*rise(-.1f,.32f,-d.z);
    col+=float3(4.6f,2.05f,.55f)*key;
    float strip=exp(-sq((d.x-.37f)*17.0f)-sq((d.y-.53f)*3.0f))*rise(0.0f,.4f,d.z);
    col+=float3(1.65f,1.93f,2.1f)*strip;
    return col;
}
// The sampled field is a directional irradiance table, built by the M5 optics pass.
// Its independent variables are the tangent component of reflection and grazing angle.
#if defined(__METAL_VERSION__) || defined(RUNOUT_PREVIEW_OPTICS)
#define OPTICS_INPUT texture2d<float> atlas,float atlasActive
float3 diffractionField(float2 direction,OPTICS_INPUT) {
    constexpr sampler lookup(coord::normalized,address::clamp_to_edge,filter::linear);
    return atlas.sample(lookup,direction).rgb;
}
#else
#define OPTICS_INPUT float atlas,float atlasActive
float3 diffractionField(float2 direction,OPTICS_INPUT) { return float3(0); }
#endif
float3 recordFace(float2 p,float3 rd,float dist,float pix,float t,float lift,float3 ages,OPTICS_INPUT) {
    const float R=3.02f;
    float r=length(p), a=atan2(p.y,p.x), rot=t*.57f;
    float3 n=float3(0,1,0);
    float2 radial=p/max(.002f,r);
    float phase=r*43.0f-a/PI2+rot/PI2;
    float angleFromTip=atan2(sin(a-.20142f),cos(a-.20142f));
    float2 cut=scoreCut(clamp(t+angleFromTip*23.5f,0.0f,80.0f));
    phase+=(cut.x-cut.y)*.66f;
    float footprint=dist*pix*45.0f/max(.078f,-rd.y);
    float ridges=periodic(phase,.11f,footprint);
    float fine=sin(phase*PI2)* (1.0f-rise(.18f,.86f,footprint));
    n=normalize(float3(radial.x*fine*.115f,1,radial.y*fine*.115f));
    float3 refl=reflect(rd,n), env=studio(refl);
    float aniso=pow(abs(dot(radial,normalize(float2(-.56f,.83f)))),15.0f);
    float3 col=float3(.009f,.014f,.021f)+env*(.095f+.27f*ridges+.056f*aniso);
    if(atlasActive>.5f && r>.965f) {
        float2 grooveTangent=float2(-radial.y,radial.x);
        float2 angleUV=float2(.5f+.485f*dot(refl.xz,grooveTangent),.055f+.89f*clamp(refl.y,0.0f,1.0f));
        float3 lobes=diffractionField(angleUV,atlas,atlasActive);
        float grazing=.27f+.73f*sq(1.0f-clamp(-rd.y,0.0f,1.0f));
        float grooveWeight=(.17f+.83f*ridges)*(.24f+.76f*aniso);
        col+=lobes*(1.35f*grazing*grooveWeight);
    }
    float radialFans=abs(dot(radial,normalize(float2(-.57f,.82f))));
    col+=float3(.48f,.48f,.45f)*pow(radialFans,38.0f)*(.13f+.47f*ridges);
    float fineScratch=pow(max(0.0f,cos((r*13.0f+.0006f*sin(a*7.0f))*PI2)),27.0f);
    float streak=pow(.5f+.5f*cos(a*3.0f-rot*.31f+r*5.0f),12.0f);
    col+=float3(.13f,.16f,.18f)*streak*fineScratch*(1.0f-rise(.4f,1.2f,footprint));
    col+=float3(.62f,.29f,.06f)*pow(abs(dot(radial,normalize(float2(.91f,.41f)))),23.0f)*(.10f+.68f*ridges);
    float tracks=periodic(r*3.85f+.17f,.018f,footprint*.09f);
    col*=1.0f-.52f*tracks;
    // The large scratch under the tip persists in every scale of the reveal.
    float signedGroove=r-(1.94431f+.0037f*angleFromTip);
    float groove=abs(signedGroove);
    float edgePixel=max(.00024f,dist*pix*.87f);
    float leftWall=band(signedGroove-(.0028f+.0028f*cut.x),.00052f,edgePixel);
    float rightWall=band(signedGroove+(.0028f+.0028f*cut.y),.00052f,edgePixel);
    col+=float3(.71f,.84f,.97f)*leftWall*(.21f+.79f*cut.x);
    col+=float3(.78f,.34f,.092f)*rightWall*(.21f+.79f*cut.y);
    float glint=band(groove,.0029f,max(.003f,dist*pix*1.8f));
    float toward=exp(-sq((a-.20f)*1.75f));
    col+=glint*toward*float3(2.3f,1.01f,.22f)*(.34f+.42f*needleBeat(t));
    if(t>66.0f) {
        float progress=rise(67.0f,76.7f,t);
        float theta=fract((a-.201f)/PI2+1.0f);
        float trail=fract(progress-theta+1.0f);
        float sweep=exp(-trail*15.0f)*rise(66.7f,68.0f,t)*(1.0f-rise(76.4f,78.3f,t));
        float beacons=.37f+.63f*periodic(theta*139.0f,.23f,dist*pix*12.0f);
        float response=exp(-3.0f*abs(ages.x-theta*.32f));
        beacons*=.68f+.32f*response;
        float edge=max(.006f,dist*pix*2.2f);
        col+=float3(4.2f,1.40f,.14f)*sweep*beacons*exp(-groove/edge);
        col+=float3(.77f,.29f,.044f)*sweep*exp(-groove/(edge*3.9f));
    }
    if(r<.963f) {
        float2 lp=turn(p,-rot);
        float paper=hash21(floor(lp*345.0f))*.04f;
        col=float3(.60f,.088f,.029f)*(.79f+.18f*studio(reflect(rd,float3(0,1,0))).r+paper);
        float rim=periodic(r*46.0f,.13f,footprint)*rise(.80f,.87f,r);
        col*=1.0f-.69f*rim;
        float ink=step(-.12f,lp.y)*step(lp.y,.16f)*step(-.82f,lp.x)*step(lp.x,-.17f);
        float slashes=periodic((lp.x+lp.y*.62f)*13.0f,.28f,footprint*.3f);
        col=mix(col,float3(.035f,.026f,.025f),ink*slashes);
        col=mix(col,float3(.83f,.68f,.48f),band(r-.768f,.006f,.005f)*.75f);
    }
    float2 sh=p-float2(2.05f,.33f);
    float shadow=exp(-sq(sh.x*3.5f)-sq(sh.y*9.0f))*(1.0f-.38f*lift);
    col*=1.0f-.72f*shadow;
    col+=float3(.17f,.20f,.22f)*band(r-(R-.018f),.005f,.008f);
    return col;
}
float stylusLift(float t) {
    float lift=(1.0f-rise(.05f,.50f,t))*.14f;
    lift+=.105f*rise(63.60f,64.50f,t)*(1.0f-rise(65.55f,66.0f,t));
    if(t>=66.0f) lift+=.016f*exp(-11.0f*(t-66.0f))*rise(66.0f,66.04f,t);
    return lift;
}
bool rayNear(float3 ro,float3 rd,float3 center,float radius,float limit) {
    float3 delta=ro-center;
    float closest=clamp(-dot(delta,rd),0.0f,limit);
    float3 offset=delta+rd*closest;
    return dot(offset,offset)<=radius*radius;
}
Hit turntableGeometry(float3 ro,float3 rd,float t) {
    float lift=stylusLift(t);
    float3 tip=float3(1.905f,.0007f+lift,.389f);
    Hit h; h.d=1e5f;h.material=0;h.n=float3(0,1,0);
    float d=-ro.y/rd.y;
    if(d>.0001f && length((ro+d*rd).xz)<3.02f) {h.d=d;h.material=1;}
    float deck=(-.13f-ro.y)/rd.y;
    if(deck>.0001f && deck<h.d) {
        h.d=deck;h.material=2;
    }
    float3 v=normalize(float3(.92f,.0f,-.39f)), up=float3(0,1,0), side=cross(v,up);
    float3 socket=tip+v*.123f+up*.125f;
    float3 body=socket+v*.19f+up*.078f;
    float3 pivot=float3(3.03f,.40f,-1.83f);
    // Below the head (min y=.1147), inside the pickup bound, looking
    // away from the spindle and pivot. Only the needle can cross the ray.
    bool belowPickup=t>=60.1f && rd.y<=0.0f && rd.z>=0.0f && ro.y<.10f && dot(ro-tip,ro-tip)<.04f;
    if(!belowPickup && rayNear(ro,rd,float3(0,.0525f,0),.102f,h.d))
        rod(ro,rd,float3(0,.0001f,0),float3(0,.105f,0),.048f,4,h);
    // Group the pickup, its curved shaving, lever and fittings in one bounding sphere.
    if(belowPickup || rayNear(ro,rd,tip+v*.30f+up*.15f,.54f,h.d)) {
        // A parallel shift of 0.0027 toward the jewel encloses the fitted
        // tip and socket radii in a tube of radius 0.0144. Test the actual
        // forward ray interval so the reverse extension cannot admit a miss.
        float3 needleAxis=socket-tip;
        float3 axisOrigin=tip+up*.00190f-v*.00193f;
        float3 skew=cross(rd,needleAxis), offset=cross(ro-axisOrigin,needleAxis);
        float skewSquared=dot(skew,skew);
        float forward=clamp(-dot(offset,skew)/max(skewSquared,1e-12f),0.0f,h.d);
        float3 closest=offset+forward*skew;
        if((skewSquared<1e-11f || dot(closest,closest)<=.0144f*.0144f*dot(needleAxis,needleAxis)+2e-10f) &&
           rayNear(ro,rd,(tip+socket)*.5f,.101f,h.d)) {
            float3 jewel=tip+up*.020f+v*.0044f;
            taper(ro,rd,tip,jewel,.0007f,.0057f,7,h);
            taper(ro,rd,jewel,socket,.0047f,.0112f,8,h);
            rod(ro,rd,jewel+normalize(socket-jewel)*.027f,jewel+normalize(socket-jewel)*.032f,.0064f,6,h);
        }
        if(belowPickup) return h;
        if(rayNear(ro,rd,body+v*.035f+up*.012f,.285f,h.d)) {
            headBox(ro,rd,body,float3(.198f,.061f,.090f),v,up,side,5,h);
            headBox(ro,rd,body-up*.059f-v*.065f,float3(.112f,.030f,.072f),v,up,side,6,h);
            headBox(ro,rd,body+up*.067f+v*.035f,float3(.252f,.016f,.105f),v,up,side,3,h);
        }
        // The polished pickup lever, lifted clear of the spinning surface.
        float3 lever=body+side*.071f+up*.069f+v*.04f;
        if(rayNear(ro,rd,lever+side*.110f+up*.058f,.135f,h.d)) {
            rod(ro,rd,lever,lever+side*.161f+up*.061f,.007f,3,h);
            rod(ro,rd,lever+side*.161f+up*.061f,lever+side*.219f+up*.116f,.008f,3,h);
        }
        // The cutting stylus peels a continuous, curling sliver of lacquer. Bound
        // the entire helix before intersecting its short polished links.
        if(t>.5f && t<18.1f) {
            float3 curlCenter=tip+side*.046f+up*.018f;
            float3 offset=ro-curlCenter;
            float nearest=clamp(-dot(offset,rd),0.0f,h.d);
            if(length(offset+rd*nearest)<.086f) {
                float extent=rise(.50f,1.83f,t);
                // Four adjacent links occupy a narrow interval along the pickup's side axis.
                for(int group=0;group<3;group++) {
                    float mid=float(4*group+2)*(extent/12.0f);
                    float3 center=tip+side*(.109f*mid)+up*.020f;
                    if(!rayNear(ro,rd,center,.032f,h.d)) continue;
                    float3 prev=tip+up*.0016f;
                    for(int k=4*group;k<=4*group+4;k++) {
                        float f=float(k)*(extent/12.0f);
                        float a=f*9.1f+.09f*sin(t*9.0f)*f;
                        float radius=.003f+.010f*f;
                        float3 next=tip+side*(f*.109f)+v*(sin(a)*radius)+up*(.0016f+(1.0f-cos(a))*radius+.011f*f);
                        if(k>4*group && length(next-prev)>.00003f) rod(ro,rd,prev,next,.00075f+.00035f*f,9,h);
                        prev=next;
                    }
                }
            }
        }
    }
    float3 elbow=body+v*.80f+up*.13f;
    float3 stem=body+v*.185f+up*.08f;
    if(rayNear(ro,rd,(stem+elbow)*.50f,length(elbow-stem)*.50f+.043f,h.d))
        rod(ro,rd,stem,elbow,.041f,3,h);
    if(rayNear(ro,rd,(elbow+pivot)*.50f,length(elbow-pivot)*.50f+.044f,h.d))
        rod(ro,rd,elbow,pivot,.042f,3,h);
    if(rayNear(ro,rd,pivot-up*.006f,.69f,h.d)) {
    rod(ro,rd,pivot-up*.52f,pivot+up*.03f,.157f,5,h);
    rod(ro,rd,pivot+up*.038f,pivot+up*.10f,.096f,3,h);
    float3 axle=normalize(pivot-elbow);
    rod(ro,rd,pivot+axle*.03f,pivot+axle*.42f,.052f,3,h);
    rod(ro,rd,pivot+axle*.18f,pivot+axle*.36f,.129f,5,h);
    }
    return h;
}
float3 turntableColor(float3 ro,float3 rd,float t,float pix,float3 ages,Hit h,OPTICS_INPUT) {
    if(h.material==0) return studio(rd)*.26f;
    float lift=stylusLift(t);
    float3 tip=float3(1.905f,.0007f+lift,.389f);
    float3 v=normalize(float3(.92f,.0f,-.39f)),up=float3(0,1,0),side=cross(v,up);
    float3 body=tip+v*.123f+up*.125f+v*.19f+up*.078f;
    float d=-ro.y/rd.y;
    float3 col=float3(0);
    if(h.material==1) col=recordFace((ro+h.d*rd).xz,rd,h.d,pix,t,lift,ages,atlas,atlasActive);
    else if(h.material==2) {
        float2 p=(ro+h.d*rd).xz;
        float2 rim=abs(p-float2(.17f,-.03f))-float2(3.56f,3.19f);
        float edge=length(max(rim,0.0f))+min(max(rim.x,rim.y),0.0f)-.12f;
        float3 brushed=float3(.073f,.085f,.092f)*(.63f+.27f*studio(reflect(rd,up)).r);
        brushed*=1.0f+.075f*sin(p.y*180.0f)*(1.0f-rise(.18f,.8f,h.d*pix*190.0f));
        float r=length(p);
        brushed=mix(brushed,float3(.29f,.31f,.32f)*(.43f+.57f*periodic(r*65.0f,.14f,h.d*pix*70.0f)),1.0f-rise(3.045f,3.077f,r));
        float shadow=(1.0f-rise(.0f,.23f,length(p-float2(.043f,.068f))-3.02f));
        brushed*=1.0f-.59f*shadow;
        float strobe=periodic(atan2(p.y,p.x)*33.0f-t*6.0f,.25f,h.d*pix*12.0f);
        brushed+=float3(.52f,.40f,.27f)*band(r-3.046f,.011f,.006f)*strobe;
        // A recessed speed control and a short brushed index complete the plinth.
        float2 dial=p-float2(-2.89f,2.59f);
        float dialR=length(dial);
        brushed=mix(brushed,float3(.026f,.032f,.04f),1.0f-rise(.23f,.24f,dialR));
        brushed+=float3(.22f,.27f,.30f)*band(dialR-.188f,.012f,.014f);
        brushed+=float3(2.0f,.40f,.03f)*exp(-length(dial-float2(.23f,-.22f))*85.0f);
        brushed+=float3(.49f,.47f,.41f)*band(dial.x+.036f,.009f,.008f)*step(dial.y,0.0f)*step(-.14f,dial.y);
        float bevel=1.0f-rise(.0f,.085f,-edge);
        brushed*=1.0f-.38f*bevel;
        brushed+=float3(.15f,.17f,.18f)*band(edge+.045f,.006f,.012f);
        float room=.46f+.42f*rise(-4.0f,4.0f,-p.x+p.y);
        float under=1.0f-.80f*exp(-max(0.0f,edge)*5.0f);
        col=mix(brushed,float3(.021f,.033f,.046f)*room*under,rise(-.008f,.01f,edge));
        col+=float3(.12f,.14f,.16f)*band(edge,.006f,.012f);
    } else if(h.material>2) {
        float3 p=ro+h.d*rd, local=p-body;
        float3 env=studio(reflect(rd,h.n));
        float kd=.28f+.72f*max(0.0f,dot(h.n,normalize(float3(-.38f,.79f,-.46f))));
        if(h.material==5) {
            float stripe=periodic(dot(local,v)*36.0f,.11f,h.d*pix*36.0f);
            col=float3(.036f,.046f,.052f)*kd+env*.26f;
            bool head=abs(dot(local,v))<.205f && abs(dot(local,up))<.072f && length(local)<.258f;
            if(head) {
                float2 panel=float2(dot(local,v),dot(local,up));
                float isSide=rise(.60f,.89f,abs(dot(h.n,side)));
                float gasket=band(abs(panel.y)-.048f,.0018f,.0016f);
                float teeth=periodic(panel.x*77.0f,.10f,h.d*pix*82.0f);
                col*=1.0f-.64f*teeth*rise(.013f,.046f,-panel.y)*isSide;
                col+=float3(.15f,.16f,.165f)*gasket*isSide;
                float2 screw=float2(abs(panel.x-.004f)-.157f,panel.y-.013f);
                float screwR=length(screw);
                col=mix(col,float3(.37f,.30f,.18f)*(.56f+.44f*kd),isSide*(1.0f-rise(.010f,.012f,screwR)));
                col*=1.0f-.86f*isSide*band(screw.y+screw.x*.42f,.0016f,.0014f)*(1.0f-rise(.007f,.010f,screwR));
                float badge=band(panel.y+.014f,.0036f,.0022f)*step(abs(panel.x-.03f),.059f);
                col+=float3(.66f,.49f,.25f)*badge*isSide;
            } else col*=1.0f-.44f*stripe;
        } else if(h.material==6) {
            float detail=periodic(dot(local,v)*54.0f,.12f,h.d*pix*58.0f);
            col=float3(.45f,.058f,.016f)*kd*(1.0f-.21f*detail)+env*.21f;
        } else if(h.material==7) {
            col=float3(.54f,.19f,.028f)*kd+env*float3(1.5f,.83f,.36f);
        } else if(h.material==9) {
            float flash=pow(abs(dot(h.n,normalize(float3(.75f,.42f,-.31f)))),7.0f);
            col=float3(.18f,.20f,.20f)*kd+env*1.44f+float3(1.14f,.87f,.43f)*flash;
        } else if(h.material==8) {
            float line=pow(abs(dot(h.n,normalize(float3(-.43f,.67f,.61f)))),5.0f);
            col=float3(.073f,.079f,.083f)+env*.88f+float3(.82f,.64f,.36f)*line;
        } else {col=float3(.068f,.082f,.098f)*kd+env*.94f;}
    }
    float touch=exp(-length((ro+max(.001f,d)*rd-tip).xz)*86.0f);
    if(h.material==1 || h.material==7) col+=float3(1.9f,.66f,.12f)*touch*needleBeat(t);
    return col;
}
void pickupPose(float t,thread float3 &ro,thread float3 &look) {
    float3 tip=float3(1.905f,.0007f+stylusLift(t),.389f);
    float s=rise(0.0f,13.0f,t), dive=rise(12.5f,18.7f,t);
    ro=tip+mix(float3(-.72f,.27f,.77f),float3(-.115f,.069f,.31f),s)+float3(-.095f,-.057f,-.12f)*dive;
    look=tip+mix(float3(.066f,.105f,0),float3(.053f,.044f,0),s)+float3(-.04f,-.046f,-.095f)*dive;
 }
float3 openingShot(float2 uv,float t,float pix,float3 ages,OPTICS_INPUT) {
    float3 ro,look; pickupPose(t,ro,look);
    float3 rd=viewRay(ro,look,uv,.385f,.025f);
    return turntableColor(ro,rd,t,pix,ages,turntableGeometry(ro,rd,t),atlas,atlasActive);
}
float skyline(float x,float layer) {
    float k=floor(x), f=fract(x), a=hash21(float2(k,layer));
    float h=.018f+.083f*a*a;
    h*=mix(.64f,1.0f,step(.12f,f)*step(f,.78f));
    h+=.021f*step(.43f,f)*step(f,.47f)*step(.76f,a);
    return h;
}
float3 cityAir(float3 rd,float z,float daylight) {
    float3 sun=normalize(float3(-.46f,.145f,.91f));
    float facing=max(0.0f,dot(rd,sun));
    float air=exp(-max(rd.y,-.04f)*5.5f);
    float3 sky=mix(float3(.054f,.093f,.135f),float3(.48f,.51f,.51f),air);
    sky+=float3(.83f,.34f,.080f)*pow(facing,8.0f)*(.28f+.72f*air);
    float3 night=float3(.006f,.012f,.027f)+float3(.028f,.051f,.095f)*air+float3(.11f,.035f,.009f)*pow(facing,9.0f)*air;
    sky=mix(night,sky,daylight);
    float angle=atan2(rd.x,rd.z);
    float distant=skyline(angle*82.0f+z*.022f,8.0f);
    float near=skyline(angle*57.0f+z*.038f,2.0f)*.75f;
    float3 hot=float3(1.0f,.46f,.12f)*pow(facing,13.0f);
    sky=mix(mix(float3(.022f,.039f,.06f)+hot*.028f,float3(.29f,.32f,.33f)+hot*.41f,daylight),sky,rise(distant-.002f,distant+.002f,rd.y));
    sky=mix(mix(float3(.013f,.025f,.039f)+hot*.02f,float3(.22f,.26f,.28f)+hot*.30f,daylight),sky,rise(near-.0015f,near+.0015f,rd.y));
    float sunDist=length(rd-sun);
    float disc=1.0f-rise(.039f,.041f,sunDist);
    float slit=.90f+.10f*sin(rd.y*620.0f);
    sky+=float3(3.4f,1.65f,.54f)*(disc*slit+exp(-sunDist*16.0f)*.39f)*daylight;
    return sky;
}
struct BlockHit { float d;float3 n;float3 c;float3 halfsize;float seed;int kind; };
void blockBox(float3 ro,float3 dirSign,float3 inv,float3 center,float3 halfsize,float seed,int kind,thread BlockHit &h) {
    float3 rel=ro-center;
    float3 lo=(-dirSign*halfsize-rel)*inv;
    float d=max(lo.x,max(lo.y,lo.z));
    if(d<=.0002f || d>=h.d) return;
    float3 hi=(dirSign*halfsize-rel)*inv;
    if(d>min(hi.x,min(hi.y,hi.z))) return;
    h.d=d;h.n=lo.x>=max(lo.y,lo.z)?float3(-dirSign.x,0,0):
                 (lo.y>=lo.z?float3(0,-dirSign.y,0):float3(0,0,-dirSign.z));
    h.c=center;h.halfsize=halfsize;h.seed=seed;h.kind=kind;
}
void district(float2 cell,float3 ro,float3 dirSign,float3 inv,float2 ySpan,bool centerGap,thread BlockHit &hit) {
    float2 center=cell+.50f;
    bool lane=abs(center.x)<.99f;
    bool bridge=lane && abs(fmod(cell.y+1000.0f,7.0f)-4.0f)<.25f;
    if(centerGap && !bridge) return;
    // Hash a is the dominant term of the height function. No b/c sample can
    // exceed these bounds, even when it takes its supremum of one.
    float a=centerGap?0.0f:hash21(cell);
    float roofExtra=a>.80f?.54f:.20f;
    float highest=(.42f+(a*a*.85f+.44f)*3.60f)*1.36f+roofExtra+.0001f;
    if(!bridge && ySpan.x>highest) return;
    float b=hash21(cell+17.31f);
    if(!centerGap) {
        float height=.42f+(a*a*.85f+b*b*.44f)*3.60f;
        if(ySpan.x<=height*1.36f+roofExtra+.0001f) {
            float c=hash21(cell+51.4f);
            float2 halfsize=float2(.36f+.105f*b,.37f+.082f*c);
            if(lane) {
                center.x+=sign(center.x)*.095f;
                halfsize.x*=.86f;
            }
            float3 base=float3(center.x,height*.50f,center.y);
            if(ySpan.x<=height) blockBox(ro,dirSign,inv,base,float3(halfsize.x,height*.50f,halfsize.y),a,1,hit);
            if(ySpan.y>=height && (height>1.55f || c>.78f)) {
                float top=.20f+height*(.12f+.24f*c);
                float3 tower=base+float3((b-.5f)*.11f,(height+top)*.50f,(c-.5f)*.1f);
                if(ySpan.x<=height+top) blockBox(ro,dirSign,inv,tower,float3(halfsize.x*(.58f+.18f*b),top*.50f,halfsize.y*.72f),a,2,hit);
                if(a>.80f && ySpan.y>=height+top) {
                    float3 pin=tower+float3(0,top*.50f+.17f,0);
                    blockBox(ro,dirSign,inv,pin,float3(.017f,.17f,.017f),a,4,hit);
                }
            }
        }
    }
    if(bridge) {
        float y=cell.y==5.0f?.60f:1.19f+.48f*hash21(float2(cell.y,9));
        blockBox(ro,dirSign,inv,float3(sign(center.x)*.27f,y,center.y+.18f),float3(.28f,.090f,.13f),b,3,hit);
    }
}
float3 facade(float3 p,float3 rd,BlockHit h,float t,float pix,float daylight,float3 ages) {
    float3 n=h.n, rel=p-h.c;
    float seed=h.seed;
    float side=abs(n.x)>.5f?rel.z:rel.x;
    float across=side/(abs(n.x)>.5f?h.halfsize.z:h.halfsize.x);
    float floorIndex=p.y*(15.0f+floor(seed*3.0f)*2.0f);
    float bay=side*(24.0f+floor(seed*4.0f)*3.0f);
    float pixel=h.d*pix/max(.16f,abs(dot(n,rd)));
    float3 sun=normalize(float3(-.46f,.38f,.91f));
    float direct=max(dot(n,sun),0.0f), up=clamp((p.y+.18f)*.32f,.08f,1.0f);
    float3 alloy=mix(float3(.24f,.29f,.34f),float3(.57f,.53f,.43f),seed);
    float3 col;
    if(n.y>.5f) {
        float seams=max(periodic(rel.x*13.0f,.023f,pixel*13.0f),periodic(rel.z*9.0f,.025f,pixel*9.0f));
        float parapet=max(abs(rel.x/h.halfsize.x),abs(rel.z/h.halfsize.z));
        col=alloy*(.19f+.18f*up)*mix(1.0f,.60f,seams);
        col+=float3(.47f,.34f,.21f)*rise(.94f,.96f,parapet);
        float2 panels=fract(rel.xz*float2(5,8)+seed)-.5f;
        float installations=step(abs(panels.x),.31f)*step(abs(panels.y),.18f)*step(parapet,.79f);
        col=mix(col,col*.45f,installations);
        return col*mix(float3(.095f,.16f,.23f),float3(1),daylight);
    }
    if(n.y<-.5f) return float3(.025f,.037f,.052f);
    if(h.kind==4) return float3(.25f,.16f,.09f)+(1.0f-rise(.02f,.10f,h.c.y+h.halfsize.y-p.y))*float3(2.2f,.19f,.022f);
    float skyExposure=.21f+.79f*up;
    float wall=(.17f+.27f*up+.63f*direct)*skyExposure;
    col=alloy*wall*mix(float3(.10f,.15f,.23f),float3(1),daylight);
    float3 refl=reflect(rd,n);
    float skyWindow=rise(-.15f,.55f,refl.y)*(.29f+.71f*up);
    float mirror=pow(max(0.0f,dot(refl,sun)),21.0f);
    float3 glass=mix(float3(.018f,.033f,.044f),float3(.23f,.32f,.38f),skyWindow);
    glass+=float3(.79f,.41f,.125f)*mirror;
    glass*=mix(float3(.105f,.19f,.31f),float3(1),daylight);
    float horizontal=periodic(floorIndex,.095f,pixel*17.0f);
    float vertical=periodic(bay,.103f,pixel*28.0f);
    float glazing=(1.0f-horizontal)*(1.0f-vertical);
    float light=hash21(float2(floor(bay)+floor(h.c.x*9.0f),floor(floorIndex)+floor(h.c.z)*6.0f));
    float architecture=fract(seed*8.4f);
    if(architecture<.31f) glazing*=1.0f-periodic(bay/4.0f,.10f,pixel*7.0f);
    else if(architecture>.68f) glazing*=1.0f-periodic(floorIndex/5.0f,.102f,pixel*3.4f);
    float voice=floor(fract(seed*13.7f+floor(p.y*1.7f)*.187f)*3.0f);
    float age=voice<1.0f?ages.x:(voice<2.0f?ages.y:ages.z);
    float arrival=fract(p.z*.097f+floor(p.y*2.0f)*.042f+seed)*.32f;
    float musicWave=exp(-max(age-arrival,0.0f)*7.4f)*rise(arrival-.035f,arrival+.015f,age);
    float lit=rise(.78f,.89f,light+.12f*musicWave)*(.15f+musicWave*.55f);
    float shade=rise(.08f,.29f,fract(floorIndex))*(1.0f-.49f*rise(.68f,.91f,fract(floorIndex)));
    float desk=1.0f-.62f*step(.74f,fract(bay+light*.27f))*step(fract(floorIndex),.57f);
    float apartment=.70f+.30f*cos(floor(p.y*6.0f)*1.9f+seed*8.0f);
    glass+=mix(float3(.38f,.64f,.93f),float3(1.65f,.69f,.215f),step(.43f,seed))*lit*shade*desk*apartment*(1.66f-.66f*daylight);
    col=mix(col,glass,glazing*.91f);
    float edge=rise(.91f,.98f,abs(across));
    col=mix(col,alloy*(.36f+.74f*direct)*skyExposure*mix(float3(.13f,.17f,.24f),float3(1),daylight),edge*.83f);
    float crown=band(p.y-(h.c.y+h.halfsize.y-.035f),.010f,pixel+.006f);
    col+=float3(.93f,.34f,.068f)*crown*(.20f+.8f*step(.63f,seed));
    if(h.kind!=3 && h.seed>.83f) {
        float rail=band(across-.74f,.010f,pixel*1.4f);
        float dashes=rise(.19f,.27f,fract(floorIndex*.42f));
        col+=float3(.89f,.22f,.055f)*rail*dashes*(.32f+musicWave);
    }
    if(h.kind==3) {
        float truss=periodic(rel.x*13.0f+rel.y*6.4f,.07f,pixel*13.0f);
        col=mix(col,float3(.51f,.32f,.17f)*wall*mix(.25f,1.0f,daylight),max(truss,horizontal)*.75f);
    }
    return col;
}
float3 boulevard(float3 p,float3 rd,float dist,float t,float pix,float daylight) {
    float x=p.x,z=p.z;
    float footprint=dist*pix/max(.07f,-rd.y);
    float2 tile=p.xz*float2(5.0f,3.1f);
    float grout=max(periodic(tile.x,.018f,footprint*5.0f),periodic(tile.y,.018f,footprint*3.1f));
    float3 base=float3(.072f,.090f,.104f)*(.87f+.22f*hash21(floor(tile))-.39f*grout);
    float road=1.0f-rise(.245f,.395f,abs(x));
    base*=mix(.8f,.52f,road)*mix(float3(.24f,.32f,.42f),float3(1),daylight);
    float copper=band(abs(x)-.207f,.007f,footprint)+.64f*band(abs(x)-.235f,.003f,footprint);
    float crest=exp(-fract(z*.155f-(t-16.0f)*.69f)*17.0f);
    base+=float3(1.80f,.71f,.14f)*copper*(.42f+.82f*crest);
    float stitch=band(x,.003f,footprint)*step(.59f,fract(z*3.7f));
    base+=float3(.56f,.64f,.70f)*stitch*.42f;
    float shine=pow(1.0f-clamp(-rd.y,0.0f,1.0f),4.2f);
    float lamp=pow(.5f+.5f*sin(x*39.0f+sin(z*4.0f)*.31f),5.0f);
    base+=float3(.28f,.20f,.12f)*shine*(.34f+.76f*lamp);
    return base;
}
void cityPose(float t,thread float3 &ro,thread float3 &axis,thread float2 &lens) {
    float descend=rise(17.0f,32.0f,t), fly=rise(47.0f,56.3f,t), overhead=rise(59.0f,65.0f,t);
    float u=clamp(t-16.0f,0.0f,48.0f);
    // Integrating a smooth velocity ramp keeps individual towers fixed in the world.
    float acceleration=clamp((t-24.0f)/8.0f,0.0f,1.0f);
    float z=u*.54f+3.8f*acceleration*acceleration+max(t-32.0f,0.0f)*.95f;
    float height=mix(3.35f,.255f,descend)+6.84f*fly+.45f*overhead;
    float x=.062f*sin(z*.56f)+1.63f*rise(55.0f,63.0f,t);
    ro=float3(x,height,z);
    float lean=rise(36.0f,40.5f,t)*(1.0f-rise(43.2f,47.5f,t));
    float yaw=.055f*sin(z*.48f)-.46f*fly+.21f*overhead+.33f*lean;
    float tilt=mix(-.32f,.075f,descend)-.27f*fly-.65f*overhead+.14f*lean;
    axis=normalize(float3(sin(yaw),tilt,cos(yaw)));
    float roll=.034f*sin(z*.42f)*(1.0f-fly)-.065f*fly+.083f*overhead-.13f*lean;
    lens=float2(mix(.48f,.61f,descend)-.13f*fly,roll);
}
void cityCamera(float2 uv,float t,thread float3 &ro,thread float3 &rd) {
    float3 axis;float2 lens;cityPose(t,ro,axis,lens);
    rd=viewRay(ro,ro+axis,uv,lens.x,lens.y);
}
// A machined annulus is the intersection of a disc slab and two cylindrical walls.
// Cutting the bore out of the ray interval also exposes its far interior wall.
void monumentRing(float3 ro, float3 rd, float3 center, float3 axis, float radius,
                  float width, float depth, int material, thread Hit &hit, thread float2 &dial) {
    float3 rel = ro - center;
    float height = dot(rel,axis), slope = dot(rd,axis);
    float3 base = rel - height*axis, dir = rd - slope*axis;
    float aa = dot(dir,dir), bb = dot(base,dir), cc = dot(base,base);
    float enter = .0002f, leave = hit.d;
    if (abs(slope) > .00001f) {
        float nearFace = (-depth-height)/slope, farFace = (depth-height)/slope;
        enter = max(enter,min(nearFace,farFace));
        leave = min(leave,max(nearFace,farFace));
    } else if (abs(height) > depth) return;
    if (enter >= leave) return;

    float bore = radius-width;
    if (aa > .000001f) {
        float outer = bb*bb-aa*(cc-radius*radius);
        if (outer <= 0.0f) return;
        float root = sqrt(outer);
        enter = max(enter,(-bb-root)/aa);
        leave = min(leave,(-bb+root)/aa);
        if (enter >= leave) return;
        float inner = bb*bb-aa*(cc-bore*bore);
        if (inner > 0.0f) {
            float cut = sqrt(inner), cutStart = (-bb-cut)/aa, cutEnd = (-bb+cut)/aa;
            if (enter >= cutStart && enter < cutEnd) enter = cutEnd;
        }
    } else if (cc > radius*radius || cc < bore*bore) return;
    if (enter >= leave) return;

    float3 radial = base+dir*enter;
    float r = length(radial), z = height+slope*enter;
    radial /= max(r,.001f);
    float lane = (r-bore)/width;
    float bevel = min(.075f,width*.30f);
    float rim = clamp(1.0f-min(radius-r,r-bore)/bevel,0.0f,1.0f);
    float face = clamp(1.0f-(depth-abs(z))/bevel,0.0f,1.0f);
    hit.d = enter;
    hit.n = normalize(radial*rim*(lane>.5f?1.0f:-1.0f) + axis*face*(z>0.0f?1.0f:-1.0f));
    hit.material = material;
    float3 east = normalize(cross(float3(0,1,0),axis));
    dial = float2(atan2(dot(radial,cross(axis,east)),dot(radial,east))/PI2,lane);
}

float3 monument(float3 ro, float3 rd, float t, float3 ages, float daylight,
                float backgroundDepth, thread float &hitDepth) {
    hitDepth = backgroundDepth;
    const float3 center = float3(-4.0f,6.8f,62.0f);
    float3 rel = ro-(center-float3(0,2.12f,0));
    float projection = -dot(rel,rd);
    float nearest = clamp(projection,0.0f,backgroundDepth);
    if (dot(rel+nearest*rd,rel+nearest*rd) > 5.05f*5.05f) return float3(0);

    Hit h; h.d = backgroundDepth; h.material = 0; h.n = float3(0,1,0);
    float2 dial = float2(0);
    // All three finite discs share one center. A disc of radius r and half-depth d
    // fits in a sphere of radius hypot(r,d), regardless of its orientation.
    float3 crownRel=ro-center;
    float3 crownNear=crownRel+rd*clamp(-dot(crownRel,rd),0.0f,backgroundDepth);
    float crownDist2=dot(crownNear,crownNear);
    if (crownDist2 <= 2.57f*2.57f) {
        monumentRing(ro,rd,center,normalize(float3(.12f,.04f,1)),2.55f,.31f,.13f,21,h,dial);
        if (crownDist2 <= 2.17f*2.17f)
            monumentRing(ro,rd,center,normalize(float3(.87f,.15f,.49f)),2.15f,.19f,.105f,22,h,dial);
        if (crownDist2 <= 1.76f*1.76f)
            monumentRing(ro,rd,center,normalize(float3(-.63f,.31f,.71f)),1.74f,.20f,.09f,23,h,dial);
        // Each envelope includes both endpoint radii, including the rounded rod caps.
        if (crownDist2 <= 1.82f*1.82f) {
            float3 spine=normalize(float3(.28f,.95f,.16f));
            float3 axle=center+float3(0,0,-.24f);
            taper(ro,rd,axle-spine*1.72f,axle+spine*.35f,.024f,.16f,24,h);
            if (crownDist2 <= 1.11f*1.11f)
                rod(ro,rd,axle+spine*.35f,axle+spine*.93f,.166f,25,h);
            if (crownDist2 <= .80f*.80f)
                rod(ro,rd,center+float3(0,0,-.57f),center+float3(0,0,.48f),.21f,24,h);
        }
    }
    // A hit on a planted taper lies within .46 of its axis.  The normal to that
    // axis and this ray bounds their separation without dividing by a near-zero sine.
    float3 leftBase=center+float3(-.53f,-6.8f,.22f), leftTop=center+float3(-1.48f,-1.98f,0);
    float3 leftNormal=cross(rd,leftTop-leftBase);
    if (sq(dot(ro-leftBase,leftNormal)) <= .48f*.48f*dot(leftNormal,leftNormal)+.00001f)
        taper(ro,rd,leftBase,leftTop,.46f,.16f,25,h);
    float3 rightBase=center+float3(.53f,-6.8f,-.22f), rightTop=center+float3(1.48f,-1.98f,-.11f);
    float3 rightNormal=cross(rd,rightTop-rightBase);
    if (sq(dot(ro-rightBase,rightNormal)) <= .48f*.48f*dot(rightNormal,rightNormal)+.00001f)
        taper(ro,rd,rightBase,rightTop,.46f,.16f,25,h);
    if (h.material == 0) return float3(0);
    hitDepth = h.d;
    float3 key = normalize(float3(-.46f,.63f,.60f));
    float light = .33f+.67f*max(0.0f,dot(h.n,key));
    float3 refl = reflect(rd,h.n);
    float softbox = exp(-sq((refl.x+.39f)*4.0f)-sq((refl.y-.56f)*1.8f));
    float edge = pow(1.0f-clamp(-dot(rd,h.n),0.0f,1.0f),3.5f);
    float3 silver = float3(.18f,.205f,.215f)*light
                  + float3(.77f,.89f,1.0f)*(.72f*softbox+.25f*edge);
    float3 copper = float3(.60f,.25f,.073f)*light
                  + float3(1.65f,.83f,.27f)*(softbox+.38f*edge);
    float3 col;
    if (h.material<=23) {
        bool jacket = h.material==21;
        float trim = 1.0f-rise(.12f,.28f,min(dial.y,1.0f-dial.y));
        float3 enamel = float3(.030f,.075f,.081f)*light+silver*.12f;
        col = mix(jacket?enamel:(h.material==22?copper:silver),jacket?copper:silver,trim*.87f);
        float ticks = periodic(dial.x*48.0f,.093f,h.d*.006f);
        float index = ticks*(1.0f-rise(.30f,.68f,dial.y));
        col += float3(.90f,.72f,.43f)*index*.63f;
        float age = h.material==21?ages.x:(h.material==22?ages.y:ages.z);
        float phase = fract(dial.x-.60f*age+float(h.material-21)*.31f+t*.025f);
        float heat = exp(-4.6f*age)*exp(-phase*7.0f);
        col += float3(3.4f,1.02f,.15f)*heat*(.22f+.78f*trim);
    } else col = h.material==24?copper:silver*.70f;
    return col*mix(float3(.42f,.53f,.64f),float3(1),daylight);
}

// Conservative 0.5-unit roof ceilings, including bridges and antennas. The
// interval calculation and rounding proof live in reference/reveal_ceilings.py.
constant unsigned int revealRoofs[128] = {
    0x7a6ab448u,0xb686a54cu,0x6966476cu,0x48a69f4bu,0x456b94c5u,0x7b6a74dau,0x47a5bb95u,0x5b5b7547u,
    0x799b8c4du,0x085c7757u,0x4f9445c0u,0x74964d86u,0x5bcb454au,0xdb5a664eu,0xd6ce4c67u,0x7b98a9b7u,
    0x4a7ba5bau,0x4fcb87e6u,0x767b6454u,0x4cb47f75u,0xbcc7595bu,0xa67ef644u,0x4fca6fcbu,0xc9b9744fu,
    0xa88de496u,0x7cf84aa8u,0xd75d74a8u,0xfb6e5fddu,0x74bcc9bcu,0x87695656u,0x76796867u,0xf54d7454u,
    0x74cf7c76u,0xf5ba4b74u,0xc646b5f4u,0xc46589a7u,0x844774e4u,0x0afb6c47u,0x46b4d4c0u,0x645465fdu,
    0x4b989974u,0xdb777a66u,0x775a7f6fu,0x4ada959du,0xf4d47ab8u,0x6549b95fu,0x4bbb9b47u,0x49f454d6u,
    0x65c46db9u,0xfa4ef44bu,0x68945644u,0x69ac4de7u,0x767959a6u,0xe5b8d8adu,0x5e66f4d5u,0xc4b997b6u,
    0x894e666au,0xa5c54b8bu,0x7bcdc446u,0x558586e6u,0xeff6cd65u,0xff7b8b46u,0xd4574d69u,0x754dc8e7u,
    0xa4486ffau,0x04489ab8u,0x584e9560u,0xeff8bafau,0x44b58a69u,0x56e5fc8au,0xc48db689u,0xcb77b6b9u,
    0xe49a4967u,0x756cd47eu,0x6654b968u,0xa9e77b5bu,0x4f466ad7u,0xf7746744u,0x74b6474bu,0x6f544d5eu,
    0xd84a9564u,0xbaeaa466u,0x9b6b69a4u,0x44547d65u,0xa6b7c44bu,0xf769cac5u,0xbd58cd57u,0x6c9d6a54u,
    0x875eea4du,0x4f4da847u,0xc4464ea4u,0xd6ba7b99u,0x6c6bd4cdu,0x0c7a885bu,0xf894eca0u,0x776ac5c7u,
    0x98c7ecd4u,0xc9758c7fu,0xf7b64f94u,0xd8abf484u,0x47ec84c5u,0x55cd7466u,0xcae8765au,0xaa798fd7u,
    0x799f4484u,0xa645445cu,0xa5687749u,0x866b7995u,0x89abcc94u,0xb99e4a74u,0x4a547887u,0x5b765f97u,
    0x68876856u,0xf757aaecu,0xb7d5847eu,0x7644b696u,0xbabcbfb4u,0x55ae47c4u,0x5754a684u,0xe544b7e5u,
    0x74467748u,0x0b655b97u,0x95564860u,0xc4a54aa5u,0xcf9aa4bcu,0x55757494u,0xcf55744au,0x859b55d4u,
};
bool revealCellVisible(float2 cell,float lowest) {
    int x=int(cell.x)+16, z=int(cell.y)-52;
    if(unsigned(x)>=32u || unsigned(z)>=32u) return true;
    int i=32*z+x;
    unsigned int roof=(revealRoofs[i>>3]>>((i&7)*4))&15u;
    return roof==0u || lowest<=.5f*float(roof);
}
float3 intersectCity(float3 ro,float3 rd,float t,float3 ages,float daylight,float maxDepth,
                     thread BlockHit &h,thread float &ground,bool revealBounds=false) {
    ground=-ro.y/rd.y;
    float limit=ground>.0001f?min(ground,maxDepth):maxDepth;
    h.d=limit;h.kind=0;h.seed=0;h.c=float3(0);h.halfsize=float3(1);h.n=float3(0,1,0);
    // Keep the ring depth separate so the last cell retains its full span
    // and equal-depth hits still favour the buildings.
    float monumentD=h.d;
    float3 bronze=monument(ro,rd,t,ages,daylight,h.d,monumentD);
    if(rd.y<0.0f || ro.y<7.4f) {
        float2 cell=floor(ro.xz), dirSign=sign(rd.xz);
        float2 delta=1.0f/max(abs(rd.xz),float2(.000001f));
        float2 next=(dirSign*(cell-ro.xz)+.5f+.5f*dirSign)*delta;
        float3 inv=rayInverse(rd), faceSign=select(float3(-1),float3(1),rd>=float3(0));
        float entered=0.0f;
        int skipped=0;
        // Only the orrery rises above 7.45. It has its own intersection above.
        // Move directly to the first possible block in descending high-angle shots.
        if(ro.y>7.46f && rd.y<0.0f) {
            entered=min(limit,(7.46f-ro.y)/rd.y);
            float2 crossed=clamp(-floor((next-entered)/delta),float2(0),float2(45));
            skipped=int(crossed.x+crossed.y);
            cell+=dirSign*crossed;
            next+=crossed*delta;
        }
        // The 12 cells in this prism have no bridges and a maximum roof gate of 6.
        // Consume up to two X and Z crossings while the ray remains above them.
        if(revealBounds && cell.x>=-1.0f && cell.x<2.0f && cell.y>=56.0f && cell.y<60.0f && rd.z>0.0f && rd.y<0.0f) {
            float3 wall=(float3(rd.x<0.0f?-1.0f:2.0f,6.002f,60.0f)-ro)*inv;
            float2 second=next+delta, third=second+delta;
            float stop=min(min(wall.x,wall.z),min(wall.y,min(third.x,third.y)));
            float2 count=step(next,float2(stop))+step(second,float2(stop));
            float2 last=select(select(float2(0),next,count>float2(0)),second,count>float2(1));
            entered=max(entered,max(last.x,last.y));
            next=select(select(next,second,count>float2(0)),third,count>float2(1));
            cell+=count*dirSign;
            skipped+=int(count.x+count.y);
        }
        for(int i=skipped;i<45;i++) {
            if(entered>min(h.d,monumentD+.01f) || (ro.y+rd.y*entered>7.45f && rd.y>0.0f)) break;
            float leave=min(h.d,min(next.x,next.y));
            float2 y=ro.y+rd.y*float2(entered,leave);
            float2 x=ro.x+rd.x*float2(entered,leave);
            float2 ySpan=float2(min(y.x,y.y)-.001f,max(y.x,y.y)+.001f);
            if(!revealBounds || revealCellVisible(cell,ySpan.x))
                district(cell,ro,faceSign,inv,ySpan,max(abs(x.x),abs(x.y))<.19f,h);
            if(next.x<next.y) {entered=next.x;next.x+=delta.x;cell.x+=dirSign.x;}
            else {entered=next.y;next.y+=delta.y;cell.y+=dirSign.y;}
        }
    }
    if(monumentD<h.d) {h.kind=8;h.d=monumentD;}
    return bronze;
}
float3 cityHitColor(float3 ro,float3 rd,float t,float pix,float3 ages,float daylight,
                    BlockHit h,float ground,float3 bronze) {
    float3 col;
    bool geometry=h.kind>0 || (ground>.0001f && ground<52.0f);
    if(geometry) {
        float3 p=ro+rd*h.d;
        col=h.kind==8?bronze:(h.kind>0?facade(p,rd,h,t,pix,daylight,ages):boulevard(p,rd,h.d,t,pix,daylight));
        float3 haze=cityAir(normalize(float3(rd.x,.095f,rd.z)),ro.z,daylight);
        float fog=exp(-h.d*(.058f+.018f*exp(-max(p.y,0.0f))));
        col=mix(haze*.80f,col,h.kind==8?sqrt(fog):fog);
    } else col=cityAir(rd,ro.z,daylight);
    return col;
}
float3 traceCity(float3 ro,float3 rd,float t,float pix,float3 ages,float daylight,bool revealBounds=false) {
    BlockHit h;float ground;
    float3 bronze=intersectCity(ro,rd,t,ages,daylight,52.0f,h,ground,revealBounds);
    return cityHitColor(ro,rd,t,pix,ages,daylight,h,ground,bronze);
}
float3 city(float2 uv,float t,float pix,float3 ages) {
    float3 ro,rd; cityCamera(uv,t,ro,rd);
    return traceCity(ro,rd,t,pix,ages,rise(47.5f,56.0f,t));
}

// Descend from the cutting diamond into the same physical stereo groove. Coordinates
// are a polar chart of the record; adjoining roofs become the two walls of the groove.
// All objects, including the actual stylus, use one eye and compete by ray depth.
float3 entrance(float2 uv,float t,float pix,float3 ages,OPTICS_INPUT) {
    float3 streetEye,streetAxis;float2 streetLens;cityPose(t,streetEye,streetAxis,streetLens);
    // Once fully inside, the road camera follows the existing smooth descent without an edit.
    if(t>=23.4f) {
        float3 streetRay=viewRay(streetEye,streetEye+streetAxis,uv,streetLens.x,streetLens.y);
        return traceCity(streetEye,streetRay,t,pix,ages,0.0f);
    }
    const float scale=.0075f, anchor=-6.25f;
    float3 contact=float3(1.905f,0,.389f);
    float3 outward=normalize(contact),radial=-outward,tangent=float3(outward.z,0,-outward.x),up=float3(0,1,0);
    float radius=length(contact);
    float approach=rise(8.5f,14.3f,t), flatten=rise(13.7f,18.0f,t);
    float3 pickupEye,pickupLook;pickupPose(t,pickupEye,pickupLook);

    float3 eye=streetEye+float3(10.2f*(1.0f-rise(11.0f,17.2f,t)),
                                 9.5f*(1.0f-rise(11.5f,21.7f,t)),
                                -18.0f*(1.0f-rise(11.0f,21.7f,t)));
    float3 focus=float3(0,.48f,5.0f);
    float3 axis=normalize(mix(normalize(focus-eye),streetAxis,rise(13.0f,22.4f,t)));
    float3 worldEye=contact+scale*(radial*eye.x+up*eye.y+tangent*(eye.z-anchor));
    float3 worldAxis=radial*axis.x+up*axis.y+tangent*axis.z;
    float3 ro=mix(pickupEye,worldEye,approach);
    float3 aim=normalize(mix(normalize(pickupLook-pickupEye),worldAxis,approach));
    float3 rd=viewRay(ro,ro+aim,uv,mix(.385f,streetLens.x,approach),mix(.025f,streetLens.y,approach));
    float ground=-ro.y/rd.y;
    float exposure=rise(12.5f,21.4f,t), lift=mix(.072f,1.0f,rise(12.25f,20.75f,t));
    float stretch=mix(3.9f,1.0f,rise(12.5f,18.9f,t));
    float width=mix(1.45f,5.15f,rise(10.0f,14.0f,t))+58.85f*rise(13.25f,20.0f,t);
    // For the close skyline every pixel uses the camera's common tangent basis.
    // The distant ground intersection is only needed while reading the curved microgroove.
    float reference=ground>0.0f?min(ground,.095f)*(1.0f-rise(12.6f,16.1f,t)):0.0f;
    float3 ref=ro+rd*reference, delta=ref-contact;
    float r=max(.001f,length(ref.xz)),angle=atan2(dot(ref,tangent),dot(ref,outward));
    float2 n=ref.xz/r,along=float2(n.y,-n.x);
    float x=mix(radius-r-angle*.0037f,dot(delta,radial),flatten);
    float z=mix(angle*radius,dot(delta,tangent),flatten);
    float3 drift=mix(float3(-dot(rd.xz,n)-.0037f*dot(rd.xz,along)/r,rd.y,dot(rd.xz,along)*radius/r),
                     float3(dot(rd,radial),rd.y,dot(rd,tangent)),flatten);
    drift.y/=lift;drift.z/=stretch;
    float speed=length(drift)/scale;
    float3 dir=normalize(drift);
    float3 localRef=float3(x/scale,ref.y/(scale*lift),anchor+z/(scale*stretch));
    float3 localEye=localRef-dir*(reference*speed);
    float low=localEye.y>10.5f && dir.y<-.0001f?(10.5f-localEye.y)/dir.y:0.0f;
    float3 origin=localEye+low*dir;
    if(t>=21.6f) {
        return traceCity(origin,dir,t,pix,ages,0.0f);
    }
    Hit surface=turntableGeometry(ro,rd,t);
    // The stylus is completely opaque until 18.9 s. Clip the city ray just
    // behind it so a hidden building cannot trigger shading or a long traversal.
    float maxDepth=52.0f;
    if(t<=18.9f && surface.material>2) {
        float stop=(surface.d+.000055f)*speed-low+.004f;
        if(stop<=0.0f) return turntableColor(ro,rd,t,pix,ages,surface,atlas,atlasActive);
        maxDepth=min(maxDepth,stop);
    }
    // Discard rays outside the entire ribbon before traversing any city blocks.
    if(t<16.0f && (origin.y>10.55f || (ground>0.0f && dir.y<-.0001f &&
       abs(origin.x)>width+2.0f && abs(origin.x-dir.x*origin.y/dir.y)>width+2.0f &&
       origin.x*(origin.x-dir.x*origin.y/dir.y)>0.0f))) return turntableColor(ro,rd,t,pix,ages,surface,atlas,atlasActive);
    BlockHit h;float cityFloor;
    float3 bronze=intersectCity(origin,dir,t,ages,0.0f,maxDepth,h,cityFloor);
    if(maxDepth<52.0f && h.kind==0 && !(cityFloor>.0001f && cityFloor<=maxDepth))
        return turntableColor(ro,rd,t,pix,ages,surface,atlas,atlasActive);
    bool air=h.kind==0 && !(cityFloor>.0001f && cityFloor<52.0f);
    float3 p=origin+dir*h.d;
    float ribbon=1.0f-rise(width*.32f,width,abs(p.x));
    float localEngraving=.045f+.955f*exp(-abs(p.z-anchor)*.058f);
    ribbon*=mix(localEngraving,1.0f,rise(11.8f,17.3f,t));
    ribbon=mix(ribbon,1.0f,rise(17.0f,21.3f,t));
    float coverage=rise(8.5f,11.8f,t)*ribbon;
    if(air) coverage*=rise(13.8f,18.8f,t);
    float occlusion=surface.material>2 && surface.d+.000055f<(h.d+low)/speed?1.0f:0.0f;
    coverage*=1.0f-occlusion*(1.0f-rise(18.9f,21.6f,t));
    if(coverage<=0.0f) return turntableColor(ro,rd,t,pix,ages,surface,atlas,atlasActive);
    float3 downtown=exposure>0.0f?cityHitColor(origin,dir,t,pix,ages,0.0f,h,cityFloor,bronze):float3(0);
    if(exposure>=1.0f && coverage>=1.0f) return downtown;
    float3 plate=turntableColor(ro,rd,t,pix,ages,surface,atlas,atlasActive);
    float3 relief=plate;
    if(h.kind>0) {
        float roof=h.kind==8?.48f:max(h.n.y,0.0f);
        float metal=h.kind==8?.56f:.13f+.53f*roof+.23f*max(0.0f,h.n.x);
        float3 lacquer=surface.material==1?plate:float3(.042f,.052f,.062f);
        float3 normal=h.kind==8?up:normalize(radial*h.n.x+up*(h.n.y/lift)+tangent*(h.n.z/stretch));
        float3 reflection=studio(reflect(rd,normal));
        float atmosphere=exp(-h.d*.048f);
        float cornice=h.kind==8?.55f:band(p.y-(h.c.y+h.halfsize.y),.048f,.032f);
        float3 casting=lacquer*(.48f+.48f*metal)+float3(.009f,.013f,.019f)*metal+
                       reflection*(.021f+.13f*metal)+float3(.75f,.37f,.096f)*cornice*.43f;
        relief=mix(lacquer,casting,(.39f+.61f*atmosphere)*(.56f+.44f*rise(11.5f,15.8f,t)));
    } else if(!air) {
        relief=plate*(.65f-.39f*band(p.x,.24f,.12f))+float3(1.3f,.51f,.09f)*band(abs(p.x)-.205f,.012f,.051f);
    }
    // The first bass impact launches a single amber wave down the avenue.
    // Its delay grows with distance; the buildings themselves carry it to the horizon.
    float wave=exp(-sq((t-16.0f-max(0.0f,p.z-anchor)*.057f)*3.6f));
    float lamp=exp(-abs(p.x)*.62f)*wave*rise(15.68f,15.98f,t)*(1.0f-rise(18.4f,20.0f,t));
    float3 cityLight=mix(relief,downtown,exposure)+float3(1.38f,.53f,.099f)*lamp*(air?.09f:.70f);
    return mix(plate,cityLight,coverage);
}

// The city is the tangent-space relief of this exact track. We curve its Cartesian
// blocks into radial and angular coordinates, then shrink their physical height.
// A roof, a bridge and finally a window thus survive as the same engraved ridge.
float3 reveal(float2 uv,float pix,float t,float3 ages,OPTICS_INPUT) {
    const float scale=.0075f;
    const float anchor=61.0f;
    const float radius=1.94431f;
    float3 contact=float3(1.905f,0,.389f);
    float3 radial=normalize(contact), tangent=float3(-radial.z,0,radial.x);
    float3 cr,cd; cityCamera(uv,min(t,64.0f),cr,cd);
    float3 up=float3(0,1,0);
    float3 nearEye=contact+scale*(radial*cr.x+up*cr.y+tangent*(cr.z-anchor));
    float3 nearRay=radial*cd.x+up*cd.y+tangent*cd.z;
    float retreat=rise(66.0f,74.0f,t), orbit=rise(68.0f,80.0f,t);
    float3 center=mix(contact+tangent*.016f,float3(-.23f,-.05f,-.03f),rise(.11f,.97f,retreat));
    float3 nearOffset=radial*(-.057f)+up*.174f-tangent*.199f;
    float3 farOffset=float3(-.78f+.89f*orbit,8.98f,3.50f-.58f*orbit);
    // Orbit around the radial side rather than cross the overhead singularity.
    float3 orbitDir=mix(normalize(nearOffset),normalize(farOffset),retreat)-radial*(sin(retreat*3.14159f)*.53f);
    float3 farEye=center+normalize(orbitDir)*exp(mix(log(length(nearOffset)),log(length(farOffset)),retreat));
    float3 farRay=viewRay(farEye,center,uv,mix(.42f,.432f,retreat),-.05f*retreat);
    float takeover=rise(61.8f,65.9f,t);
    float3 ro=mix(nearEye,farEye,takeover),rd=normalize(mix(nearRay,farRay,takeover));
    Hit surface=turntableGeometry(ro,rd,t);
    if(t>=72.6f) return turntableColor(ro,rd,t,pix,ages,surface,atlas,atlasActive);
    float transfer=rise(60.1f,65.3f,t);
    float heightScale=mix(1.0f,.072f,rise(62.2f,68.1f,t));
    float g=-ro.y/rd.y;
    if(g<0.0f || abs(rd.y)<.003f) {
        float3 plate=turntableColor(ro,rd,t,pix,ages,surface,atlas,atlasActive);
        if(transfer>.999f) return plate;
        float3 skyCity=t<=64.0f?traceCity(cr,cd,t,pix,ages,1.0f,true):city(uv,t,pix,ages);
        return mix(skyCity,plate,transfer);
    }
    // At shallow angles linearize the polar chart near the camera; projecting a
    // tangent basis from the remote horizon would bend nearby object silhouettes.
    float reference=mix(min(g,.075f),g,rise(62.6f,66.0f,t));
    float3 ref=ro+rd*reference, flat=ref-contact;
    float flatX=dot(flat,radial),flatZ=dot(flat,tangent);
    float r=max(.001f,length(ref.xz)), angle=atan2(flatZ,dot(ref,radial));
    float lat=r-radius-angle*.0037f, arc=angle*radius;
    float2 n=ref.xz/r, side=float2(-n.y,n.x);
    float stretch=1.0f+2.9f*rise(64.4f,69.1f,t);
    float3 drift=mix(float3(dot(rd,radial),rd.y,dot(rd,tangent)),
                       float3(dot(n,rd.xz)-.0037f*dot(side,rd.xz)/r,rd.y,dot(side,rd.xz)*radius/r),transfer);
    drift.y/=heightScale;
    drift.z/=stretch;
    float speed=length(drift)/scale;
    float3 localDir=normalize(drift);
    float3 localRef=float3(mix(flatX,lat,transfer)/scale,ref.y/(heightScale*scale),
                           anchor+mix(flatZ,arc,transfer)/(scale*stretch));
    float3 localEye=localRef-localDir*(reference*speed);
    float3 localFoot=localEye-localDir*(localEye.y/localDir.y);
    float airWeight=(1.0f-rise(61.1f,63.7f,t))*(1.0f-rise(.055f,.26f,-rd.y));
    float trackWidth=mix(68.0f,9.0f,rise(61.0f,67.0f,t));
    float ribbon=(1.0f-rise(trackWidth*.77f,trackWidth,abs(localFoot.x)))*transfer+(1.0f-transfer);
    float resolution=1.0f-rise(.13f,.59f,g*pix/scale);
    ribbon*=mix(1.0f,resolution,transfer);
    if(ribbon<.002f) {
        float3 plate=turntableColor(ro,rd,t,pix,ages,surface,atlas,atlasActive);
        if(airWeight>.001f) plate=mix(plate,traceCity(cr,cd,t,pix,ages,1.0f,true),airWeight);
        return plate;
    }
    float clip=localEye.y>10.5f && localDir.y<-.0001f?(10.5f-localEye.y)/localDir.y:0.0f;
    localEye+=localDir*clip;
    BlockHit h; float cityFloor;
    float transition=rise(61.5f,67.2f,t);
    float maxDepth=52.0f;
    if(transfer>=1.0f && surface.material>2) {
        float stop=(surface.d+.00008f)*speed-clip+.004f;
        if(stop<=0.0f) return turntableColor(ro,rd,t,pix,ages,surface,atlas,atlasActive);
        maxDepth=min(maxDepth,stop);
    }
    float3 bronze=intersectCity(localEye,localDir,t,ages,1.0f,maxDepth,h,cityFloor,true);
    if(maxDepth<52.0f && h.kind==0 && !(cityFloor>.0001f && cityFloor<=maxDepth))
        return turntableColor(ro,rd,t,pix,ages,surface,atlas,atlasActive);
    float depth=(h.d+clip)/speed;
    float foreground=surface.material>2 && surface.d+.00008f<depth?1.0f:0.0f;
    if(foreground>0.0f && transfer>=1.0f) return turntableColor(ro,rd,t,pix,ages,surface,atlas,atlasActive);
    float3 downtown=transition<1.0f?cityHitColor(localEye,localDir,t,pix,ages,1.0f,h,cityFloor,bronze):float3(0);
    if(foreground==0.0f && ribbon==1.0f && transition==0.0f) return downtown;
    float3 plate=turntableColor(ro,rd,t,pix,ages,surface,atlas,atlasActive);
    // The silver relief reflects the street at its own curved coordinates.
    // Only the uncovered horizon and the foreground need the straight city ray.
    float3 reliefPlate=plate;
    if(airWeight>.001f) {
        reliefPlate=mix(plate,downtown,airWeight);
        if(ribbon<1.0f || foreground>0.0f)
            plate=mix(plate,traceCity(cr,cd,t,pix,ages,1.0f,true),airWeight);
    }
    if(foreground>0.0f) return mix(downtown,plate,transfer);
    float3 p=localEye+h.d*localDir;
    if(h.kind>0) {
        float roof=h.kind==8?.48f:max(0.0f,h.n.y);
        float relief=h.kind==8?.56f:.23f+.63f*roof+.20f*max(0.0f,h.n.x);
        float3 silver=reliefPlate*(.36f+relief)+float3(.28f,.32f,.36f)*relief;
        float crown=h.kind==8?.55f:band(p.y-(h.c.y+h.halfsize.y),.048f,.032f);
        silver+=float3(1.44f,.56f,.12f)*crown*.45f;
        downtown=mix(downtown,silver,transition);
    } else {
        float avenue=band(localFoot.x,.24f,.12f);
        float3 pavement=reliefPlate*(.65f-.39f*avenue)+float3(1.3f,.51f,.09f)*band(abs(localFoot.x)-.205f,.012f,.051f);
        downtown=mix(downtown,pavement,transition);
    }
    float settle=1.0f-rise(68.6f,72.6f,t);
    float3 col=mix(plate,downtown,ribbon*settle);
    float lifted=rise(63.98f,64.30f,t)*(1.0f-rise(65.78f,66.03f,t));
    return col*(1.0f-.57f*lifted);
}
float segment(float2 p,float2 a,float2 b) {
    float2 ab=b-a;
    return length(p-a-ab*clamp(dot(p-a,ab)/dot(ab,ab),0.0f,1.0f));
}
// A six-letter monoline wordmark. Unit coordinates run from the baseline to the cap height.
float glyph(float2 p,int id) {
    float2 q=p-float2(.32f,.50f);
    float2 z=abs(q)-float2(.236f,.409f);
    float loop=abs(length(max(z,0.0f))+min(max(z.x,z.y),0.0f)-.088f);
    if(id==3) return loop;
    if(id==1 || id==4) return p.y<.52f?loop:
        min(segment(p,float2(0,.49f),float2(0,1)),segment(p,float2(.64f,.49f),float2(.64f,1)));
    if(id==5) return min(segment(p,float2(-.03f,1),float2(.67f,1)),segment(p,float2(.32f,0),float2(.32f,1)));
    if(id==2) return min(segment(p,float2(0,0),float2(0,1)),min(segment(p,float2(0,1),float2(.64f,0)),segment(p,float2(.64f,0),float2(.64f,1))));
    float arc=min(segment(p,float2(0,1),float2(.49f,1)),segment(p,float2(.49f,1),float2(.64f,.88f)));
    arc=min(arc,segment(p,float2(.64f,.88f),float2(.64f,.64f)));
    arc=min(arc,segment(p,float2(.64f,.64f),float2(.52f,.52f)));
    arc=min(arc,segment(p,float2(.52f,.52f),float2(.01f,.52f)));
    return min(arc,min(segment(p,float2(0,0),float2(0,1)),segment(p,float2(.32f,.52f),float2(.66f,0))));
}
float wordmark(float2 p,float aa) {
    int letter=int(floor((p.x+.12f)/.97f));
    if(letter<0 || letter>5 || p.y<-.15f || p.y>1.15f) return 0.0f;
    p.x-=float(letter)*.97f;
    return 1.0f-rise(.043f-aa,.043f+aa,glyph(p,letter));
}
float3 displayLinear(float3 signal) {
    return select(pow((signal+.055f)/1.055f,float3(2.4f)),signal/12.92f,signal<=float3(.04045f));
}
float3 picture(float2 pixel,float2 size,float t,float3 ages,OPTICS_INPUT,float headroom=0.0f) {
    float filmHeight=min(size.y,size.x/2.25f);
    float2 uv=(pixel-size*.5f)*(2.0f/filmHeight);
    uv.y=-uv.y;
    if(abs(uv.y)>1.0f || abs(uv.x)>2.25f) return headroom>0.0f?displayLinear(float3(.009f,.011f,.014f)):float3(.009f,.011f,.014f);
    float pix=1.0f/filmHeight;
    float3 col;
    if(t<8.5f) col=openingShot(uv,t,pix,ages,atlas,atlasActive);
    else if(t<27.5f) col=entrance(uv,t,pix,ages,atlas,atlasActive);
    else if(t<60.1f) col=city(uv,t,pix,ages);
    else col=reveal(uv,pix,t,ages,atlas,atlasActive);
    float vig=clamp(1.05f-.075f*sq(uv.x*.65f)-.13f*sq(uv.y),.66f,1.0f);
    col=max(col*vig,0.0f);
    float3 incident=col;
    col=(col*(2.27f*col+.032f))/(col*(2.13f*col+.56f)+.135f);
    col=pow(clamp(col,0.0f,1.0f),float3(.454545f));
    float opening=rise(2.0f,3.2f,t)*(1.0f-rise(8.4f,10.5f,t));
    float ending=rise(73.0f,75.2f,t)*(1.0f-rise(78.6f,79.5f,t));
    float titleCoverage=0.0f;
    if(opening+ending>.001f) {
        float scale=.119f;
        float mask=wordmark((uv-float2(-1.99f,-.77f))/scale,pix/scale);
        titleCoverage=mask*max(opening,ending)*.94f;
        col=mix(col,float3(.91f,.87f,.77f),titleCoverage);
    }
    float grain=hash21(pixel+floor(t*24.0f)*float2(3.11f,7.73f))-.5f;
    col+=grain*(.010f+.012f*(1.0f-col));
    float envelope=rise(0.0f,.38f,t)*(1.0f-rise(79.10f,80.0f,t));
    float3 sdr=clamp(col*envelope,0.0f,1.0f);
    if(headroom<=0.0f) return sdr;
    float3 linear=displayLinear(sdr);
    float peak=max(incident.x,max(incident.y,incident.z));
    float shoulder=max(0.0f,peak-.84f);
    float available=max(0.0f,headroom-1.0f);
    float extra=available*(1.0f-exp(-shoulder*.56f))*(1.0f-titleCoverage)*envelope;
    return linear+extra*(incident/max(peak,.001f));
}
#if !defined(__METAL_VERSION__) && !defined(RUNOUT_PREVIEW_OPTICS)
float3 picture(float2 pixel,float2 size,float t,float3 ages) {
    return picture(pixel,size,t,ages,0.0f,0.0f);
}
#endif
struct ScreenVertex { float4 position [[position]]; };
vertex ScreenVertex vmain(uint index [[vertex_id]]) {
    float2 corner=float2(float((index<<1)&2u),float(index&2u));
    ScreenVertex v; v.position=float4(corner*2.0f-1.0f,0,1); return v;
}
fragment float4 fmain(ScreenVertex v [[stage_in]],constant float4 *frame [[buffer(0)]],texture2d<float> atlas [[texture(0)]]) {
    return float4(picture(v.position.xy,frame[0].xy,frame[0].z,frame[1].xyz,atlas,frame[0].w,frame[1].w),1);
}
