// Injected into both receiver languages. The server supplies the display policy and
// real speed target; animation only touches the speed nodes, never the video or map.
const speedDisplay=(()=>{
 let motion=null,paint=null,timer=null;
 const cancel=()=>{if(timer!==null){clearTimeout(timer);timer=null}};
 const reset=()=>{cancel();motion=null;paint=null};
 const elapsed=(m,now)=>Math.max(0,now-m.start);
 const value=(m,time)=>time>=m.duration?m.target:
  m.from+(m.target-m.from)*(Math.floor(time/m.spec.stepMS)*m.spec.stepMS/m.duration);
 const fraction=(kph,spec)=>{
  const v=Math.min(spec.maximumKPH,Math.max(0,kph)),ticks=spec.ticksKPH;
  if(!ticks)return v/spec.maximumKPH;
  let i=1;
  while(i<ticks.length-1&&v>ticks[i])i++;
  return Math.round((i-1+(v-ticks[i-1])/(ticks[i]-ticks[i-1]))*1000/(ticks.length-1))/1000;
 };
 function frame(){
  if(!motion||!paint||document.hidden)return;
  const m=motion;
  if(m.spec.instant===true){paint(m.text,m.ratio);return}
  const t=elapsed(m,performance.now()),done=t>=m.duration;
  const kph=value(m,t);
  paint(done?m.text:String(Math.round(kph*m.spec.unitFactor)),done?m.ratio:fraction(kph,m.spec));
  if(!done&&timer===null){
   const next=Math.min(m.duration,(Math.floor(t/m.spec.stepMS)+1)*m.spec.stepMS);
   timer=setTimeout(()=>{timer=null;frame()},Math.max(1,Math.ceil(next-t)));
  }
 }
 function track(spec,source,text,ratio,received){
  if(spec?.instant===true){
   cancel();motion={spec,text,ratio};
   frame();return true;
  }
  if(!spec||!Number.isFinite(spec.kph)||!(spec.maximumKPH>0)||!(spec.stepMS>0)){
   reset();return false;
  }
  const key=[source,spec.maximumKPH,spec.unitFactor,spec.stepMS].join('|');
  const now=performance.now(),target=spec.kph;
  const prior=motion&&motion.key===key&&received-motion.received<spec.staleMS?motion:null;
  if(prior&&prior.target===target){
   prior.text=text;prior.ratio=ratio;prior.received=received;
  }else{
   cancel();
   const from=prior?value(prior,elapsed(prior,now)):target;
   const reduce=window.matchMedia&&window.matchMedia('(prefers-reduced-motion: reduce)').matches;
   const snap=reduce||target<=spec.stop||Math.abs(target-from)<spec.minChange||
    Math.max(from,prior?prior.target:from)-target>=spec.quickDrop;
   motion={spec,key,target,from,text,ratio,received,start:now,
    duration:snap?0:target<from?spec.dropDurationMS:spec.durationMS};
  }
  frame();return true;
 }
 function bind(root,sportWriter=null,force=false){
  if(!motion||(!force&&paint))return;
  if(sportWriter){paint=sportWriter(root);frame();return}
  const digits=root.querySelector('[data-speed-value]');
  const fill=root.querySelector('[data-speed-bar]'),arc=root.querySelector('[data-speed-arc]');
  const rail=root.querySelector('[data-speed-rail]');
  if(!digits){paint=null;return}
  const fit=digits.getAttribute('data-speed-fit');
  const limits=fit?fit.split(',').map(Number):null;
  let previousRatio=null;
  paint=(text,ratio)=>{
   if(digits.textContent!==text){
    digits.textContent=text;
    if(limits)digits.style.fontSize=Math.min(limits[0],limits[1]/Math.max(1,text.length*.64)).toFixed(2)+'px';
   }
   if(previousRatio===ratio)return;
   previousRatio=ratio;
   if(fill){const percent=(ratio*100).toFixed(1)+'%';if(fill.style.width!==percent)fill.style.width=percent}
   if(arc)arc.style.setProperty('--p',(ratio*270).toFixed(1)+'deg');
   if(rail)rail.setAttribute('stroke-dasharray',ratio+' 1');
  };
  frame();
 }
 function updateInstant(text,ratio){
  if(!motion||motion.spec.instant!==true)return;
  motion.text=text;motion.ratio=ratio;frame();
 }
 return {track,bind,reset,updateInstant};
})();
