"use client";
import {useActionState,useState} from "react";
import {acquisitionAction,type AcquisitionState} from "@/app/actions/anime-acquisition";
type Common={inquiry:string;operationKey:string;quote?:number;intent?:string};
function Hidden({inquiry,operationKey,quote,intent,kind}:Common&{kind:string}){
 const [key]=useState(operationKey);
 return <><input type="hidden" name="inquiry" value={inquiry}/><input type="hidden" name="key" value={key}/><input type="hidden" name="quote" value={quote??""}/><input type="hidden" name="intent" value={intent??""}/><input type="hidden" name="kind" value={kind}/></>;
}
export function RightsReviewForm(props:Common&{line:number;reference?:string;findings?:string}){
 const [state,action,pending]=useActionState(acquisitionAction,{} as AcquisitionState);
 const [decision,setDecision]=useState("");const [reference,setReference]=useState(props.reference??"");const [findings,setFindings]=useState(props.findings??"");
 return <form action={action} className="space-y-2" aria-busy={pending}>
 <Hidden {...props} kind="review"/><input type="hidden" name="line" value={props.line}/>
 <label className="field-label" htmlFor={"evidence-"+props.line}>Reviewed evidence reference</label><input id={"evidence-"+props.line} name="evidence" className="field" value={reference} onChange={e=>setReference(e.target.value)} required maxLength={2000}/>
 <label className="field-label" htmlFor={"findings-"+props.line}>Findings: holder, scope, territory, dates, permissions and restrictions</label><textarea id={"findings-"+props.line} name="findings" className="field" value={findings} onChange={e=>setFindings(e.target.value)} required maxLength={4000} rows={3}/>
 <label className="field-label" htmlFor={"decision-"+props.line}>Review decision</label><select id={"decision-"+props.line} name="decision" className="field" value={decision} onChange={e=>setDecision(e.target.value)} required><option value="">Choose decision</option><option value="verified">Verified against actual evidence</option><option value="rejected">Insufficient or conflicting evidence</option></select>
 <button className="secondary-button" disabled={pending}>{pending?"Recording…":"Record rights review"}</button>{state.error&&<p role="alert" className="text-sm text-red-700">{state.error}</p>}
 </form>;
}
export function AcquisitionButton(props:Common&{kind:string;label:string;disabled?:boolean;secondary?:boolean}){
 const [state,action,pending]=useActionState(acquisitionAction,{} as AcquisitionState);
 return <form action={action} className="space-y-1"><Hidden {...props}/><button className={props.secondary?"secondary-button":"primary-button"} disabled={pending||props.disabled}>{pending?"Saving…":props.label}</button>{state.error&&<p className="text-sm text-red-700" role="alert">{state.error}</p>}</form>;
}
