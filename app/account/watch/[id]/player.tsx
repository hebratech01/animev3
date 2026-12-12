"use client";
import {useEffect,useRef,useState} from "react";
import Link from "next/link";
import {mediaPath,playbackMessages,type Playback} from "@/lib/anime/playback";
import {watchCommand,positionLabel,type Begun,type Sample,type WatchContext} from "@/lib/anime/continuity";
export default function Player({initial,context}:{initial:Playback;context:WatchContext}){
 const [session,setSession]=useState<Begun|null>(null),[attempt,setAttempt]=useState(0),[notice,setNotice]=useState(""),[busy,setBusy]=useState(false),[blocked,setBlocked]=useState(false),[syncFailed,setSyncFailed]=useState(false);
 const video=useRef<HTMLVideoElement>(null),current=useRef<Begun|null>(null),revision=useRef(context.revision),writer=useRef(""),position=useRef(context.position_ms),baseline=useRef(0),baselineAt=useRef(0),broken=useRef(true),discontinuity=useRef(0),pending=useRef(false),stopped=useRef(false),mounted=useRef(true),retried=useRef(false),wantPlay=useRef(false);
 const episode=initial.episode_id!,version=initial.version_id!,asset=initial.video_id!;
 function invalidate(){broken.current=true;discontinuity.current++;baselineAt.current=performance.now();}
 function halt(message:string,sync=false){stopped.current=true;video.current?.pause();if(mounted.current){setNotice(message);setBlocked(!sync);setSyncFailed(sync);}}
 async function verify(){try{const r=await fetch("/account/watch/"+episode+"/status",{cache:"no-store"});const d=await r.json() as Playback;
 if(!r.ok||d.state!=="available"){halt(playbackMessages[d.state]??"Playback authorization could not be confirmed.");return false;}
 if(d.version_id!==version||d.video_id!==asset||d.duration_seconds!==initial.duration_seconds){halt("The media version changed. Reopen this episode.");return false;}return true;
 }catch{halt("Connection interrupted. Reopen the episode to verify access.");return false;}}
 async function begin(restart:boolean){
  if(pending.current||stopped.current)return;pending.current=true;setBusy(true);setNotice("");
  video.current?.pause();invalidate();
  try{
   if(!writer.current)writer.current=crypto.randomUUID();
   const d=await watchCommand<Begun>({kind:"begin",episode,version,asset,writer:writer.current,restart,expected:revision.current});
   if(!mounted.current)return;
   current.current=d;revision.current=d.revision;position.current=d.position_ms;baseline.current=d.position_ms;baselineAt.current=performance.now();broken.current=true;wantPlay.current=true;retried.current=false;setSession(d);setAttempt(x=>x+1);
  }catch(e){halt(e instanceof Error?e.message:"Unable to start viewing.",true);}finally{pending.current=false;if(mounted.current)setBusy(false);}
 }
 async function sample(allowObservation:boolean){
  const el=video.current,s=current.current;if(!el||!s||pending.current||stopped.current||!Number.isFinite(el.currentTime))return;
  const pos=Math.max(0,Math.min(s.duration_ms,Math.round(el.currentTime*1000))),rate=el.playbackRate,delta=pos-baseline.current,now=performance.now(),elapsed=now-baselineAt.current;
  if(pos===baseline.current&&!allowObservation)return;
  let active=0;
  const covered=Array.from({length:el.played.length},(_,i)=>[el.played.start(i)*1000,el.played.end(i)*1000]).some(([start,end])=>start<=baseline.current+150&&end>=pos-150);
  if(allowObservation&&!broken.current&&!el.paused&&!el.seeking&&!el.ended&&el.readyState>=2&&document.visibilityState==="visible"&&rate>=.25&&rate<=2&&covered&&delta>0&&elapsed<=19000){
   const estimate=delta/rate;if(estimate<=elapsed+250&&estimate>=1000)active=Math.floor(Math.min(15000,estimate,elapsed));
  }
  const seq=discontinuity.current;
  pending.current=true;
  try{const d=await watchCommand<Sample>({kind:"sample",session:s.session,writer:writer.current,expected:revision.current,position:pos,active_ms:active,rate:rate>=.25&&rate<=2?rate:1});
   if(!mounted.current)return;
   revision.current=d.revision;position.current=d.position_ms;baseline.current=d.position_ms;baselineAt.current=now;broken.current=seq!==discontinuity.current||el.paused||el.seeking||document.visibilityState!=="visible";
  }catch(e){halt(e instanceof Error?e.message:"Progress could not be synchronized.",true);}finally{pending.current=false;}
 }
 useEffect(()=>{
  mounted.current=true;
  const timer=window.setInterval(()=>{if(video.current&&!video.current.paused&&document.visibilityState==="visible")void sample(true);},8000);
  const access=window.setInterval(()=>{if(current.current&&!stopped.current)void verify();},30000);
  const visibility=()=>{invalidate();if(document.visibilityState==="hidden")void sample(false);else if(current.current&&!stopped.current)void verify();};
  document.addEventListener("visibilitychange",visibility);
  return()=>{mounted.current=false;clearInterval(timer);clearInterval(access);document.removeEventListener("visibilitychange",visibility);};
 },[episode]);
 return <section className="space-y-3">
 {!session&&!blocked&&!syncFailed?<div className="aspect-video rounded-lg bg-neutral-900 text-white grid place-items-center p-4"><div className="space-y-3 text-center"><button type="button" className="primary-button" disabled={busy} onClick={()=>void begin(false)}>{busy?"Opening…":context.position_ms>0?"Resume at "+positionLabel(context.position_ms):"Watch episode"}</button>{context.position_ms>0&&<div><button type="button" className="text-sm underline" disabled={busy} onClick={()=>void begin(true)}>Restart from beginning</button></div>}</div></div>:session&&!blocked&&!syncFailed?<video key={attempt} ref={video} className="w-full rounded-lg bg-black aspect-video" controls playsInline preload="metadata" aria-label={initial.title??"Episode player"} src={mediaPath(episode,version,asset)+"?attempt="+attempt}
 onLoadedMetadata={e=>{const el=e.currentTarget;const pos=position.current/1000;if(pos>0&&pos<el.duration)el.currentTime=pos;invalidate();if(wantPlay.current)void el.play().catch(()=>{});}}
 onPlaying={()=>{wantPlay.current=true;invalidate();void verify();}} onPause={()=>{wantPlay.current=false;invalidate();void sample(false);}} onSeeking={invalidate} onSeeked={()=>{invalidate();void sample(false);}} onWaiting={invalidate} onRateChange={invalidate} onEnded={()=>{invalidate();void sample(false);}}
 onError={()=>{invalidate();if(!retried.current&&!stopped.current){retried.current=true;void verify().then(ok=>{if(ok&&mounted.current){setAttempt(x=>x+1);}});}else halt("Video could not be loaded. Reopen playback.");}}>
 {(initial.captions??[]).map(c=><track key={c.id} kind="subtitles" label={c.label} srcLang={c.language} src={mediaPath(episode,version,c.id)+"?attempt="+attempt}/>)}
 Your browser does not support this video format.</video>:<div className="aspect-video rounded-lg bg-neutral-900 text-white grid place-items-center p-4 text-center">Playback stopped.</div>}
 {notice&&<p role="alert" className="text-sm">{notice}</p>}
 <div className="flex flex-wrap gap-2">{session&&!blocked&&!syncFailed&&<button type="button" className="secondary-button" disabled={busy} onClick={()=>void begin(true)}>Restart</button>}{(blocked||syncFailed)&&<button type="button" className="secondary-button" onClick={()=>window.location.reload()}>Reopen episode</button>}{context.next_episode&&!blocked&&!syncFailed&&<Link className="secondary-button" href={"/account/watch/"+context.next_episode} onClick={()=>{invalidate();void sample(false);}}>Next episode</Link>}</div>
 </section>;
}
