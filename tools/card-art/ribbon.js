// The Chili C as one twisted ribbon, drawn in WebGL. mode 0 = light on dark, 1 = light on cream, 2 = solid metal.
const VS=`attribute vec2 a;uniform float uPhase,uTw,uW,uA0,uSweep,uR,uAsp;uniform vec2 uC;varying vec3 vN;varying float vS,vT,vE;varying vec3 vP;
vec3 pos(float s,float t){float an=radians(uA0-uSweep*s);float r=uR*(1.-.10*s);vec2 d=vec2(cos(an),-sin(an));
 float taper=pow(smoothstep(0.,.34,s),.62)*pow(1.-smoothstep(.55,1.02,s),.75);float w=uW*(.03+.97*taper);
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
 float silk=.93+.07*n1(vT*46.)+.05*n1(vT*150.);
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
function ribbon(W,H,o){if(!gl)init();const K=2;glc.width=W*K;glc.height=H*K;gl.viewport(0,0,W*K,H*K);gl.clearColor(0,0,0,0);gl.clear(16640);
 const u=n=>gl.getUniformLocation(prog,n);gl.uniform1f(u('uPhase'),o.phase);gl.uniform1f(u('uTw'),o.twists);gl.uniform1f(u('uW'),o.width);gl.uniform1f(u('uA0'),o.a0);gl.uniform1f(u('uSweep'),o.sweep);gl.uniform1f(u('uR'),o.r);gl.uniform1f(u('uAsp'),W/H);gl.uniform2f(u('uC'),o.cx,o.cy*H/W);
 gl.uniform1f(u('uL'),o.light||0);gl.uniform1i(u('mode'),o.mode);['c0','c1','c2'].forEach((k,i)=>gl.uniform3fv(u(k),H3(o.front[i])));['b0','b1'].forEach((k,i)=>gl.uniform3fv(u(k),H3(o.back[i])));
 if(o.mode==2){gl.enable(gl.DEPTH_TEST);gl.disable(gl.BLEND)}else{gl.disable(gl.DEPTH_TEST);gl.enable(gl.BLEND);o.mode==1?gl.blendFunc(gl.ONE,gl.ONE_MINUS_SRC_ALPHA):gl.blendFunc(gl.ONE,gl.ONE_MINUS_SRC_ALPHA)}
 gl.drawArrays(gl.TRIANGLES,0,count);const c=document.createElement('canvas');c.width=W;c.height=H;const x=c.getContext('2d');x.imageSmoothingQuality='high';x.drawImage(glc,0,0,W,H);return c;}
// The whole card art: plate, pool of light, ribbon, glow, dither. W x H in pixels.
function cardArt(f,W,H,o={}){const c=document.createElement('canvas');c.width=W;c.height=H;const x=c.getContext('2d');const light=f.mode==1;
 const cy=o.cy??.405,cx=o.cx??.5;
 x.fillStyle=f.plate[1];x.fillRect(0,0,W,H);
 let g=x.createRadialGradient(cx*W,cy*H,0,cx*W,cy*H,W*1.05);g.addColorStop(0,f.plate[0]);g.addColorStop(1,f.plate[1]+'00');x.fillStyle=g;x.fillRect(0,0,W,H);
 if(f.satin){const sg=x.createLinearGradient(0,0,W,H);f.satin.forEach((c,i)=>sg.addColorStop(i/(f.satin.length-1),c));x.fillStyle=sg;x.fillRect(0,0,W,H);let q=11;const R=()=>(q=q*16807%2147483647)/2147483647;for(let k=0;k<H*22;k++){const L=W*(.35+R()*.7);x.fillStyle=R()>.5?`rgba(255,250,244,${R()*.016})`:`rgba(70,25,12,${R()*.015})`;x.fillRect(R()*W*1.6-W*.6,R()*H|0,L,1)}}
 const rb=ribbon(W,H,Object.assign({},{phase:.8,twists:2.05,width:.215,a0:46,sweep:-278,r:.325,cx:cx+.035,cy},f,o,{cx:cx+.072,cy}));
 if(f.mode==0){x.globalCompositeOperation='screen';x.filter=`blur(${W*.11}px)`;x.globalAlpha=.55*(f.glow??1);x.drawImage(rb,0,0);x.filter=`blur(${W*.028}px)`;x.globalAlpha=.38*(f.glow??1);x.drawImage(rb,0,0);}
 else{x.globalCompositeOperation='multiply';x.filter=`blur(${W*.035}px) ${f.satin?'brightness(.35)':light?'':'brightness(0)'}`;x.globalAlpha=light?.38:f.satin?.6:.75;x.drawImage(rb,0,H*.018);}
 x.filter='none';x.globalAlpha=1;x.globalCompositeOperation='source-over';x.drawImage(rb,0,0);
 if(o.grain===0)return c;const im=x.getImageData(0,0,W,H),d=im.data;let s=7;for(let i=0;i<d.length;i+=4){s=(s*16807)%2147483647;const n=(s/2147483647-.5)*2.6;d[i]+=n;d[i+1]+=n;d[i+2]+=n}x.putImageData(im,0,0);return c;}
