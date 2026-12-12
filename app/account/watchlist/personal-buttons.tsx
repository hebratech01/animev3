"use client";
import {useState} from "react";
import {useRouter} from "next/navigation";
import {watchCommand} from "@/lib/anime/continuity";
export function SaveTitle({id,saved,revision}:{id:string;saved:boolean;revision:number}){
 const router=useRouter();const [busy,setBusy]=useState(false);const [error,setError]=useState("");
 async function act(){setBusy(true);setError("");try{await watchCommand({kind:"save",work:id,saved:!saved,expected:revision});router.refresh();}catch(e){setError(e instanceof Error?e.message:"Unable to save.");}finally{setBusy(false);}}
 return <div className="space-y-1"><button className="secondary-button" type="button" aria-pressed={saved} disabled={busy} onClick={act}>{busy?"Saving…":saved?"Remove from Watchlist":"Add to Watchlist"}</button>{error&&<p role="alert" className="text-sm">{error} <button onClick={()=>router.refresh()} className="underline">Refresh</button></p>}</div>;
}
export function Dismiss({id,revision}:{id:string;revision:number}){const router=useRouter();const [busy,setBusy]=useState(false);const [error,setError]=useState("");async function act(){setBusy(true);setError("");try{await watchCommand({kind:"dismiss",episode:id,expected:revision});router.refresh();}catch(e){setError(e instanceof Error?e.message:"Unable to dismiss.");}finally{setBusy(false);}}return <div><button type="button" className="text-sm underline" disabled={busy} onClick={act}>{busy?"Saving…":"Dismiss from Continue"}</button>{error&&<p role="alert" className="text-sm">{error} <button onClick={()=>router.refresh()} className="underline">Refresh</button></p>}</div>;}
