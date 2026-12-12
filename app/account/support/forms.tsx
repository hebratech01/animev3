"use client";
import {useActionState,useState,type ReactNode} from "react";
import {supportAction,type SupportState} from "@/app/actions/anime-support";
export function SupportForm({operationKey,kind,hidden={},label,children,disabled=false}:{operationKey:string;kind:string;hidden?:Record<string,string|number>;label:string;children?:ReactNode;disabled?:boolean}){
 const [state,action,pending]=useActionState(supportAction,{} as SupportState);const [key]=useState(operationKey);
 return <form action={action} className="space-y-2"><input type="hidden" name="key" value={key}/><input type="hidden" name="kind" value={kind}/>{Object.entries(hidden).map(([k,v])=><input type="hidden" key={k} name={k} value={v}/>)}<fieldset className="space-y-2" disabled={pending||disabled}>{children}<button type="submit" className="secondary-button" disabled={pending||disabled}>{pending?"Recording…":label}</button></fieldset>{state.error&&<p role="alert" className="text-sm text-red-700">{state.error}</p>}</form>;
}
export function Note({name="message",label,max=4000}:{name?:string;label:string;max?:number}){const [value,setValue]=useState("");return <label className="block space-y-1"><span className="field-label">{label}</span><textarea name={name} className="field" rows={3} maxLength={max} value={value} onChange={e=>setValue(e.target.value)} required/></label>;}
export function TextField({name,label}:{name:string;label:string}){const [value,setValue]=useState("");return <label className="block space-y-1"><span className="field-label">{label}</span><input name={name} className="field" value={value} onChange={e=>setValue(e.target.value)} required maxLength={200}/></label>;}
