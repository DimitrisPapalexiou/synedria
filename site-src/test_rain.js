const fs=require('fs');
const html=fs.readFileSync(require('path').join(__dirname,'..','site','index.html'),'utf8');
const a=html.indexOf('var rain = (function'), b=html.indexOf('})();',a)+5;
const code=html.slice(a,b);
let calls=0,fills=new Set(),clears=0,rafs=[],listeners={};
const ctx={clearRect(){clears++},fillText(){calls++},setTransform(){},set fillStyle(v){fills.add(v)},set font(v){},set textBaseline(v){}};
const cv={getContext:()=>ctx,style:{},width:0,height:0};
const doc={hidden:false,getElementById:()=>cv,documentElement:{getAttribute:()=>'dark'},addEventListener:(e,f)=>listeners[e]=f};
const win={devicePixelRatio:2,addEventListener(){}};
const run=new Function('document','window','innerWidth','innerHeight','reduced','requestAnimationFrame','cancelAnimationFrame','clearTimeout','setTimeout',code+';return rain;');
function make(w,reduced){calls=0;clears=0;rafs=[];return run(doc,win,w,800,reduced,f=>{rafs.push(f);return rafs.length},()=>{rafs=[]},()=>{},f=>0)}
let r=make(1280,false); r.enable(true);
console.log('desktop: cols/initial draw fillText calls',calls,'clears',clears,'raf queued',rafs.length,'canvas px',cv.width,'x',cv.height);
let t=0,frames=0;const before=clears;
for(let i=0;i<100;i++){const f=rafs.shift();t+=16.7;if(f)f(t);}   // 100 display frames at 60 Hz
console.log('100 display frames (1.67 s at 60Hz): draws=',clears-before,'-> approx fps',((clears-before)/1.67).toFixed(1));
doc.hidden=true;listeners.visibilitychange();console.log('hidden -> raf queue',rafs.length);
doc.hidden=false;listeners.visibilitychange();console.log('visible -> raf queue',rafs.length);
r.enable(false);console.log('off -> raf queue',rafs.length,'display',cv.style.display);
r=make(390,false);r.enable(true);const fm=calls;console.log('mobile 390: fillText per frame',fm,'(desktop',make(1280,false)&&0,')');
r=make(1280,true);rafs=[];r.enable(true);console.log('reduced motion: raf queued',rafs.length,'static draw calls',calls);
let d=make(1280,false);d.enable(true);const c1=calls;console.log('desktop fillText per frame',c1,'colors',[...fills].length>0);
