"use client";
import {useActionState,useState,type ReactNode} from "react";
import {contractAction,type ContractState} from "@/app/actions/anime-contract";
export function ContractForm({operationKey,commitment,kind,hidden={},label,children}:{operationKey:string;commitment:string;kind:string;hidden?:Record<string,string>;label:string;children?:ReactNode}){
 const [state,action,pending]=useActionState(contractAction,{} as ContractState);const [key]=useState(operationKey);
 return <form action={action} className="space-y-2"><input type="hidden" name="key" value={key}/><input type="hidden" name="commitment" value={commitment}/><input type="hidden" name="kind" value={kind}/>{Object.entries(hidden).map(([k,v])=><input type="hidden" key={k} name={k} value={v}/>)}<fieldset disabled={pending} className="space-y-2">{children}<button className="secondary-button" disabled={pending}>{pending?"Recording…":label}</button></fieldset>{state.error&&<p role="alert" className="text-sm text-red-700">{state.error}</p>}</form>;
}
export function Evidence({label}:{label:string}){const [value,setValue]=useState("");return <label className="block space-y-1"><span className="field-label">{label}</span><textarea className="field" name="reason" rows={3} maxLength={4000} required value={value} onChange={e=>setValue(e.target.value)}/></label>;}
