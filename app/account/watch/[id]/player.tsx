"use client";
import {useEffect,useRef,useState} from "react";
import Link from "next/link";
import {mediaPath,playbackMessages,type Playback} from "@/lib/anime/playback";
export default function Player({initial}:{initial:Playback}){
 const [manifest,setManifest]=useState(initial);const [attempt,setAttempt]=useState(0);const [notice,setNotice]=useState("");const [checking,setChecking]=useState(false);
 const video=useRef<HTMLVideoElement>(null);const position=useRef(0);const playing=useRef(false);const latest=useRef(initial);const generation=useRef(0);const automatic=useRef(false);
 const episode=initial.episode_id!;
 async function check(reload=false){
  const n=++generation.current;
  if(reload)setChecking(true);
  try{
   const response=await fetch("/account/watch/"+episode+"/status",{cache:"no-store"});
   const data=await response.json() as Playback;
   if(n!==generation.current)return;
   if(!response.ok||data.state!=="available"){
    video.current?.pause();setManifest({state:data.state??"unavailable"});latest.current={state:data.state??"unavailable"};setNotice(playbackMessages[data.state]??"Playback authorization could not be confirmed.");return;
   }
   if(data.version_id!==latest.current.version_id){position.current=0;playing.current=false;reload=true;}
   else if(reload&&video.current){const current=video.current.currentTime;if(Number.isFinite(current)&&current>0)position.current=current;playing.current=!video.current.paused||playing.current;}
   latest.current=data;setManifest(data);setNotice("");if(reload)setAttempt(x=>x+1);
  }catch{if(n!==generation.current)return;video.current?.pause();latest.current={state:"unavailable"};setManifest({state:"unavailable"});setNotice("Connection interrupted. Retry to verify access.");}
  finally{if(n===generation.current)setChecking(false);}
 }
 useEffect(()=>{const interval=window.setInterval(()=>{void check();},30000);const visibility=()=>{if(document.visibilityState==="visible")void check();};document.addEventListener("visibilitychange",visibility);return()=>{clearInterval(interval);document.removeEventListener("visibilitychange",visibility);generation.current++;};},[episode]);
 const available=manifest.state==="available"&&manifest.version_id&&manifest.video_id;
 return <section className="space-y-3">
 {available?<video key={manifest.version_id+"-"+attempt} ref={video} className="w-full rounded-lg bg-black aspect-video" controls playsInline preload="metadata" aria-label={manifest.title??"Episode player"} src={mediaPath(episode,manifest.version_id!,manifest.video_id!)+"?attempt="+attempt}
 onPlay={()=>{playing.current=true;void check();}} onPause={()=>{playing.current=false;}} onTimeUpdate={e=>{position.current=e.currentTarget.currentTime;}} onLoadedMetadata={e=>{const el=e.currentTarget;if(position.current>0&&position.current<el.duration)el.currentTime=position.current;if(playing.current)void el.play().catch(()=>{});}}
 onError={()=>{if(!automatic.current){automatic.current=true;void check(true);}else setNotice("Video could not be loaded. Retry playback.");}}>
 {(manifest.captions??[]).map(c=><track key={c.id} kind="subtitles" label={c.label} srcLang={c.language} src={mediaPath(episode,manifest.version_id!,c.id)+"?attempt="+attempt}/>)}
 Your browser does not support this video format.</video>:<div className="aspect-video rounded-lg bg-neutral-900 text-white grid place-items-center p-5 text-center">{playbackMessages[manifest.state]??"Playback unavailable."}</div>}
 {notice&&<p role="alert" className="text-sm">{notice}</p>}
 <div className="flex flex-wrap gap-2">{(notice||!available)&&<button className="secondary-button" disabled={checking} onClick={()=>{automatic.current=false;void check(true);}}>{checking?"Checking…":"Retry playback"}</button>}{manifest.state==="subscription_required"&&<Link href="/account/subscriptions" className="secondary-button">Subscription</Link>}</div>
 </section>;
}
