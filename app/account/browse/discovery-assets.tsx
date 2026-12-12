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
