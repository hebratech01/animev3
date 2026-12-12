"use client";
import {useActionState,useState} from "react";
import {catalogAction,type CatalogState} from "@/app/actions/anime-catalog";
import type {ReactNode} from "react";
export function ActionForm({operationKey,kind,hidden={},label,children}:{operationKey:string;kind:string;hidden?:Record<string,string|number>;label:string;children:ReactNode}){
 const [state,action,pending]=useActionState(catalogAction,{} as CatalogState);
 const [key]=useState(operationKey);
 return <form action={action} className="space-y-2"><input type="hidden" name="key" value={key}/><input type="hidden" name="kind" value={kind}/>{Object.entries(hidden).map(([k,v])=><input key={k} type="hidden" name={k} value={v}/>)}<fieldset disabled={pending} className="space-y-2">{children}<button className="primary-button" disabled={pending}>{pending?"Saving…":label}</button></fieldset>{state.error&&<p role="alert" className="text-sm text-red-700">{state.error}</p>}</form>;
}
export function Field({name,label,initial="",type="text",optional=false}:{name:string;label:string;initial?:string;type?:string;optional?:boolean}){
 const [value,setValue]=useState(initial);
 return <label className="block space-y-1"><span className="field-label">{label}</span><input className="field" name={name} type={type} value={value} onChange={e=>setValue(e.target.value)} required={!optional} min={type==="number"?1:undefined} maxLength={500}/></label>;
}
export function Notes({name,label}:{name:string;label:string}){const [value,setValue]=useState("");return <label className="block space-y-1"><span className="field-label">{label}</span><textarea className="field" name={name} rows={3} maxLength={4000} value={value} onChange={e=>setValue(e.target.value)} required/></label>;}
export function ScheduleFields({nowAt}:{nowAt:string}){const [now,setNow]=useState(false);const [stableNow]=useState(nowAt);return <><label className="flex gap-2 text-sm items-center"><input type="checkbox" checked={now} onChange={e=>setNow(e.target.checked)}/>Release now</label>{now?<><input type="hidden" name="start" value="now"/><input type="hidden" name="now_at" value={stableNow}/></>:<Field name="start" label="Scheduled time (Manila)" type="datetime-local"/>}</>;}
