"use client";
import {useState} from "react";
export function Cover({id,title,wide=false}:{id:string|null;title:string;wide?:boolean}){
 const [failed,setFailed]=useState(false);
 return <div className={wide?"anime-thumb anime-thumb-wide":"anime-thumb"}>{id&&!failed?<img src={"/account/browse/media/"+id} alt={title} loading="lazy" onError={()=>setFailed(true)}/>:<span>Cover unavailable</span>}</div>;
}
export function PromotionalClip({id}:{id:string}){
 const [show,setShow]=useState(false);const [failed,setFailed]=useState(false);const [attempt,setAttempt]=useState(0);
 return <div className="space-y-2">{!show?<button className="secondary-button" onClick={()=>setShow(true)}>Watch preview</button>:<><video key={attempt} src={"/account/browse/media/"+id+"?attempt="+attempt} controls playsInline preload="metadata" className="w-full rounded-lg bg-black" onError={()=>setFailed(true)}/>{failed&&<div role="alert" className="text-sm">Preview unavailable. <button className="underline" onClick={()=>{setFailed(false);setAttempt(x=>x+1);}}>Retry</button></div>}<button className="text-sm underline" onClick={()=>{setShow(false);setFailed(false);}}>Close preview</button></>}</div>;
}

export function EpisodeJump({episodes}:{episodes:{episode_id:string;season:string|null;episode:string}[]}){const [selected,setSelected]=useState("");return <label className="block max-w-sm space-y-1"><span className="field-label">Jump to episode</span><select className="field" value={selected} onChange={e=>{setSelected(e.target.value);if(e.target.value){window.history.replaceState(window.history.state,"","#episode-"+e.target.value);document.getElementById("episode-"+e.target.value)?.scrollIntoView({block:"start"});}}}><option value="">Select episode</option>{episodes.map(e=><option key={e.episode_id} value={e.episode_id}>{e.season?e.season+" · ":""}{e.episode}</option>)}</select></label>;}
