"use client";
import {useActionState,useState} from "react";
import {supplierPayment,type PaymentState} from "@/app/actions/anime-supplier-payments";
export function PaymentForm({id,operationKey,kind,enabled}:{id:string;operationKey:string;kind:"request"|"confirm";enabled:boolean}){
 const [state,action,pending]=useActionState(supplierPayment,{} as PaymentState);const [key]=useState(operationKey);
 return <form action={action} className="space-y-2"><input type="hidden" name="id" value={id}/><input type="hidden" name="key" value={key}/><input type="hidden" name="kind" value={kind}/><fieldset disabled={pending||!enabled} className="space-y-2">{kind==="confirm"&&<label className="flex gap-2 text-sm"><input type="checkbox" name="confirm" value="yes" required/>Confirm classroom-only settlement; no real funds are transferred.</label>}<button className="secondary-button" disabled={pending||!enabled}>{pending?"Recording…":kind==="request"?"Prepare settlement":"Confirm classroom settlement"}</button></fieldset>{state.error&&<p role="alert" className="text-sm text-red-700">{state.error}</p>}</form>;
}
