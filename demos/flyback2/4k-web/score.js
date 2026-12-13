// AXLE in miniature. At 24 kHz a sixteenth is exactly 2400 samples.
function score(a) {
  let audio=a.createBuffer(2,1920000,24000), l=audio.getChannelData(0), r=audio.getChannelData(1),
      tap=new Float32Array(14400), s=Math.sin, e=Math.exp, noise=1
  for(let i=0;i<1920000;i++){
    let k=i/2400|0,j=k&3,b=k>>2,t=i%9600/24000,u=i%2400/24000,
        live=b<112||b>=136, drop=b>=136, gap=b>=134&&b<136,
        w=(noise=noise*16807%2147483647)/1073741824-1,
        v=live?t:i%(b<128?4800:b<132?2400:1200)/24000,
        f=Math.min(1,u*320,10-100*u), p=u*(k%32==31?388:259)+.9,
        // A pitch sweep, three short E1 notes and a noisy backbeat.
        drums=live?1.3*s(274*t+16-16*e(-57*t))*e(-8*t)
          +(j&&b>=8&&b<199?(j==2?.86:.62)*f*e(-7*u)*s(p+e(-21*u)*s(2*p)):0)
          +w*e((j==2?-24:-80)*u)*(j==2?.35:.14):0
    if(live?b>=16&&b%2&&b<199:b>=120)
      drums+=(w*.58+.36*s(1250*v))*e(-35*v)
    // Alternating FM stabs and a 3/16 ping-pong echo.
    let q=u*1035*2**(([0,7,3,10,0,12,7,3,0,3,7,14,12,10,7,2][b&15]+(j==2?12:0))/12),
        d=i%14400,
        lead=tap[d]=.39*tap[d]+(b>=4&&b<199&&!gap&&(drop?0xc94a:b<64?0x4249:0x9492)>>(k&15)&1?
          .38*f*e(-14*u)*s(q+2*e(-28*u)*s(q*2.01)):0),
        // The hovering fifth swells for eight beats before the kick cuts out.
        wash=(b<64?.04:b<104||drop?.11:b<112?.11+.024*(b-104):.3)
          *s(7.854*t)*(s(i*.0431)+s(i*.0647)+s(i*.0433)),
        // The three bridge hits cross in the opposite direction on return.
        z=u*[6208,4142,1035,0][j],
        bell=b==16||b==184?f*e(-15*u)*s(z+3*e(-30*u)*s(2.41*z)):0,
        pan=drop?j:2-j,
        amp=gap?0:.68*Math.min(1,i/64,(1919999-i)/9600,b==133?40-100*t:1)
    l[i]=amp*Math.tanh(drums+wash+lead+bell*pan*.45)
    r[i]=amp*Math.tanh(drums+wash+.5*lead+.65*tap[(d+7200)%14400]+bell*(2-pan)*.45)
  }
  return audio
}
