"use client";
import {useActionState,useState,type ReactNode} from "react";
import {subscriptionAction,type State} from "@/app/actions/anime-subscription";
export function SubscriptionForm({operationKey,kind,hidden={},label,children,disabled=false}:{operationKey:string;kind:string;hidden?:Record<string,string|number>;label:string;children?:ReactNode;disabled?:boolean}){
 const [state,action,pending]=useActionState(subscriptionAction,{} as State);const [key]=useState(operationKey);
 return <form action={action} className="space-y-2"><input type="hidden" name="key" value={key}/><input type="hidden" name="kind" value={kind}/>{Object.entries(hidden).map(([k,v])=><input key={k} type="hidden" name={k} value={v}/>)}<fieldset className="space-y-2" disabled={pending||disabled}>{children}<button className="primary-button" disabled={pending||disabled}>{pending?"Recording…":label}</button></fieldset>{state.error&&<p role="alert" className="text-sm text-red-700">{state.error}</p>}</form>;
}
export function Field({name,label,type="text",optional=false,multiline=false}:{name:string;label:string;type?:string;optional?:boolean;multiline?:boolean}){
 const [value,setValue]=useState("");
 return <label className="block space-y-1"><span className="field-label">{label}</span>{multiline?<textarea name={name} className="field" rows={3} value={value} onChange={e=>setValue(e.target.value)} maxLength={8000} required={!optional}/>:<input name={name} className="field" type={type} inputMode={name==="price"?"decimal":undefined} value={value} onChange={e=>setValue(e.target.value)} required={!optional}/>}</label>;
}
export function Confirm({children}:{children:ReactNode}){return <label className="flex items-start gap-2 text-sm"><input type="checkbox" name="attest" value="yes" required className="mt-1"/><span>{children}</span></label>;}
