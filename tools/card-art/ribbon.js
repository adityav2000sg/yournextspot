// The Chili C as one twisted ribbon, drawn in WebGL. mode 0 = light on dark, 1 = light on cream, 2 = solid metal.
const VS=`attribute vec2 a;uniform float uPhase,uTw,uW,uA0,uSweep,uR,uAsp;uniform vec2 uC;varying vec3 vN;varying float vS,vT,vE;varying vec3 vP;
vec3 pos(float s,float t){float an=radians(uA0-uSweep*s);float r=uR*(1.-.10*s);vec2 d=vec2(cos(an),-sin(an));
 float taper=pow(smoothstep(0.,.34,s),.62)*pow(1.-smoothstep(.55,1.,s),.75);float w=uW*taper;
 float ph=uPhase+s*3.14159*uTw;return vec3(d*(r+t*w*cos(ph)),t*w*sin(ph)*1.0);}
void main(){float s=a.x,t=a.y;vec3 p=pos(s,t);float e=.002;vec3 ds=pos(min(s+e,1.),t)-pos(max(s-e,0.),t);
 float ph=uPhase+s*3.14159*uTw;float an=radians(uA0-uSweep*s);vec3 dt=vec3(vec2(cos(an),-sin(an))*cos(ph),sin(ph));
 vN=normalize(cross(normalize(ds),dt));vS=s;vT=t*2.;vP=p;vec2 q=uC+p.xy;gl_Position=vec4(q.x*2.-1.,1.-q.y*uAsp*2.,-p.z*.5,1.);}`;
const FS=`precision highp float;varying vec3 vN,vP;varying float vS,vT;uniform vec3 c0,c1,c2,b0,b1;uniform int mode;uniform float uL,uLayer;
float h(float x){return fract(sin(x*91.7)*4375.5);}float n1(float x){float i=floor(x),f=fract(x);f=f*f*(3.-2.*f);return mix(h(i),h(i+1.),f);}
float box(vec2 r,vec2 c,vec2 s,float b){vec2 d=abs(r-c)-s;return smoothstep(b,-b,max(d.x,d.y));}
void main(){vec3 N=normalize(vN);bool fr=N.z>0.;if(!fr)N=-N;float nz=N.z;
 vec3 f=vS<.5?mix(c0,c1,smoothstep(0.,.5,vS)):mix(c1,c2,smoothstep(.5,1.,vS));vec3 bk=mix(b0,b1,vS);
 vec3 base=fr?f:mix(bk,f,.35);vec3 V=vec3(0,0,1);vec3 R=reflect(-V,N);
 float silk=.97+.05*n1(vT*7.);
 float edge=smoothstep(1.,.90,abs(vT));
 float fl=.42*sin(vS*8.4+.6+uL);float fl2=fl-.62;float fl3=fl+.70;
 if(mode==2){float roll=.5+.5*cos(vS*15.+1.2+uL*2.);
  float e=.30+.16*roll+.95*exp(-pow((vT-fl)/.20,2.))*(.55+.45*roll)+.42*exp(-pow((vT-fl2)/.16,2.))+.36*exp(-pow((vT-fl3)/.20,2.))+.30*(1.-nz);
  float F=pow(1.-nz,3.);vec3 col=base*e*silk+vec3(1.,.90,.80)*(max(e-.85,0.)*.55+F*.16);
  col+=(1.-edge)*base*.38;gl_FragColor=vec4(col,1.);return;}
 float fres=pow(1.-nz,2.2);vec2 r=R.xy+vec2(uL,0.);
 float sp=.62*exp(-pow((vT-fl)/.26,2.))*(.6+.4*cos(vS*13.+.8+uL*2.))+.16*exp(-pow((vT-fl3)/.22,2.));
 if(mode==1){vec3 col=mix(base,vec3(1),clamp(sp*.55+fres*.10,0.,.8));col*=mix(.80,1.,nz);float al=clamp(.62+.38*fres+(1.-edge)*.3,0.,1.);gl_FragColor=vec4(col*al*silk,al);return;}
 float body=.26+.62*fres+.26*smoothstep(.2,1.,abs(vT));
 vec3 col=base*(body*silk)*1.55+mix(base,vec3(1.,.96,.90),.62)*(sp+(1.-edge)*.34);
 float al=clamp(.45+.5*fres,0.,1.);gl_FragColor=vec4(col,al);}`;
const H3=h=>[1,3,5].map(i=>parseInt(h.slice(i,i+2),16)/255);
let gl,prog,glc,count;
function init(){glc=document.createElement('canvas');gl=glc.getContext('webgl',{alpha:true,premultipliedAlpha:true,antialias:true,preserveDrawingBuffer:true});
 const sh=(t,s)=>{const x=gl.createShader(t);gl.shaderSource(x,s);gl.compileShader(x);if(!gl.getShaderParameter(x,gl.COMPILE_STATUS))throw gl.getShaderInfoLog(x);return x};
 prog=gl.createProgram();gl.attachShader(prog,sh(gl.VERTEX_SHADER,VS));gl.attachShader(prog,sh(gl.FRAGMENT_SHADER,FS));gl.linkProgram(prog);gl.useProgram(prog);
 const S=700,T=40,v=[],P=(i,j)=>v.push(i/S,j/T-.5);for(let i=0;i<S;i++)for(let j=0;j<T;j++){P(i,j);P(i+1,j);P(i,j+1);P(i+1,j);P(i+1,j+1);P(i,j+1);}
 count=v.length/2;gl.bindBuffer(gl.ARRAY_BUFFER,gl.createBuffer());gl.bufferData(gl.ARRAY_BUFFER,new Float32Array(v),gl.STATIC_DRAW);const a=gl.getAttribLocation(prog,'a');gl.enableVertexAttribArray(a);gl.vertexAttribPointer(a,2,gl.FLOAT,false,0,0);}
function ribbon(W,H,o){if(!gl)init();const K=o.ss||1;glc.width=W*K;glc.height=H*K;gl.viewport(0,0,W*K,H*K);gl.clearColor(0,0,0,0);gl.clear(16640);
 const u=n=>gl.getUniformLocation(prog,n);gl.uniform1f(u('uPhase'),o.phase);gl.uniform1f(u('uTw'),o.twists);gl.uniform1f(u('uW'),o.width);gl.uniform1f(u('uA0'),o.a0);gl.uniform1f(u('uSweep'),o.sweep);gl.uniform1f(u('uR'),o.r);gl.uniform1f(u('uAsp'),W/H);gl.uniform2f(u('uC'),o.cx,o.cy*H/W);
 gl.uniform1f(u('uL'),o.light||0);gl.uniform1i(u('mode'),o.mode);['c0','c1','c2'].forEach((k,i)=>gl.uniform3fv(u(k),H3(o.front[i])));['b0','b1'].forEach((k,i)=>gl.uniform3fv(u(k),H3(o.back[i])));
 if(o.mode==2){gl.enable(gl.DEPTH_TEST);gl.disable(gl.BLEND)}else{gl.disable(gl.DEPTH_TEST);gl.enable(gl.BLEND);o.mode==1?gl.blendFunc(gl.ONE,gl.ONE_MINUS_SRC_ALPHA):gl.blendFunc(gl.ONE,gl.ONE_MINUS_SRC_ALPHA)}
 gl.drawArrays(gl.TRIANGLES,0,count);const c=document.createElement('canvas');c.width=W;c.height=H;const x=c.getContext('2d');x.imageSmoothingQuality='high';x.drawImage(glc,0,0,W,H);return c;}
// The whole card art: plate, pool of light, ribbon, glow. W x H in pixels.
function cardArt(f,W,H,o={}){const c=document.createElement('canvas');c.width=W;c.height=H;const x=c.getContext('2d');const light=f.mode==1;
 const cy=o.cy??.405,cx=o.cx??.5,halo=o.halo??1;
 x.fillStyle=f.plate[1];x.fillRect(0,0,W,H);
 let g=x.createRadialGradient(cx*W,cy*H,0,cx*W,cy*H,W*1.05);g.addColorStop(0,f.plate[0]);g.addColorStop(1,f.plate[1]+'00');x.fillStyle=g;
 // o.flat: the card's plain colour, edge to edge, so the band in an older Wallet pass never shows as a stripe.
 if(!o.flat)x.fillRect(0,0,W,H);
 // Smooth polished metal: light from the top right, and one broad soft sheen. No lines of any kind: they read as scratches.
 if(f.satin&&!o.flat){const [lo,mid,hi,glint]=f.satin.map(H3),lerp=(A,B,k)=>A.map((v,i)=>v+(B[i]-v)*k),st=(a,b,v)=>{v=Math.min(1,Math.max(0,(v-a)/(b-a)));return v*v*(3-2*v)};
  const im=x.createImageData(W,H),d=im.data;let q=0x1E3779B9;const R=()=>{q^=q<<13;q^=q>>>17;q^=q<<5;return(q>>>0)/4294967296};
  for(let j=0,n=0;j<H;j++)for(let i=0;i<W;i++,n+=4){const u=i/W,v=j/W,vv=j/H,t=.5+.62*(u-.5)-.70*(vv-.5);
   let c=t<.5?lerp(lo,mid,st(0,.5,t)):lerp(mid,hi,st(.5,1,t));
   const k=u*.80+v*.60,w=st(.38,.80,k)*(1-st(.80,1.22,k))*.78;c=lerp(c,glint,w*Math.pow(1-.86*vv,1.5));
   for(let m=0;m<3;m++)d[n+m]=Math.floor(c[m]*255+R());d[n+3]=255}
  x.putImageData(im,0,0);}
 // Chili Pro: solid polished metal, the light at the top right. The same sums as the app's going-Pro moment (GoingPro.metal).
 if(f.metal){const [lo,mid,hi,glint]=f.metal.map(H3),lerp=(A,B,k)=>A.map((v,i)=>v+(B[i]-v)*k),st=(a,b,v)=>{v=Math.min(1,Math.max(0,(v-a)/(b-a)));return v*v*(3-2*v)};
  const im=x.createImageData(W,H),d=im.data;let q=0x1E3779B9;const R=()=>{q^=q<<13;q^=q>>>17;q^=q<<5;return(q>>>0)/4294967296};
  for(let j=0,n=0;j<H;j++)for(let i=0;i<W;i++,n+=4){const u=i/W,v=j/H,t=.5+.62*(u-.5)-.70*(v-.5),k=u*.8+v*.84,lx=u-.8,ly=(v-.1)*1.4;
   let c=t<.5?lerp(lo,mid,st(0,.5,t)):lerp(mid,hi,st(.5,1,t));
   c=lerp(c,glint,Math.min(1,.72*Math.exp(-(lx*lx+ly*ly)*2.6)+.34*Math.exp(-((k-.8)**2)*26)*(1-.7*v)));
   for(let m=0;m<3;m++)d[n+m]=Math.floor(c[m]*255+R());d[n+3]=255}
  x.putImageData(im,0,0);}
 // o.foot and o.head: the edge settles into the card's own colour, so the plain part of a Wallet pass carries straight on.
 const settle=(y0,y1)=>{const p=x.createLinearGradient(0,y0,0,y1);for(let i=0;i<=16;i++){const t=i/16;p.addColorStop(t,f.plate[1]+Math.round(255*t*t*(3-2*t)).toString(16).padStart(2,'0'))}x.fillStyle=p;x.fillRect(0,Math.min(y0,y1),W,Math.abs(y1-y0))};
 // o.end: where it must be done, for the poster, whose lower part Wallet covers with its own footer.
 const low=H*(o.end??1),foot=y0=>{settle(y0,low);if(low<H){x.fillStyle=f.plate[1];x.fillRect(0,low-1,W,H-low+1)}};
 if(o.foot)foot(low-H*o.foot);if(o.head)settle(H*o.head,0);
 const rb=ribbon(W,H,Object.assign({},{phase:.8,twists:2.05,width:.215,a0:46,sweep:-278,r:.325,cx:cx+.035,cy},f,o,{cx:cx+.072,cy}));
 if(f.mode==0){x.globalCompositeOperation='screen';x.filter=`blur(${W*.11*halo}px)`;x.globalAlpha=.55*(f.glow??1);x.drawImage(rb,0,0);x.filter=`blur(${W*.028*halo}px)`;x.globalAlpha=.38*(f.glow??1);x.drawImage(rb,0,0);}
 else{x.globalCompositeOperation='multiply';x.filter=`blur(${W*.035*halo}px) ${f.satin||f.dark&&f.metal?'brightness(.35)':light?'':'brightness(0)'}`;x.globalAlpha=light?.38:f.satin||f.dark&&f.metal?.6:.75;x.drawImage(rb,0,H*.018);}
 x.filter='none';x.globalAlpha=1;x.globalCompositeOperation='source-over';
 // Again, so the C's own glow or shadow fades out before the edge instead of stopping at it.
 if(o.foot)foot(low-H*(o.glowFoot??o.foot));if(o.head)settle(H*o.head,0);
 x.drawImage(rb,0,0);
 return c;}
