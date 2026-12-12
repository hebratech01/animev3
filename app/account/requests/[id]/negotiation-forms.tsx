"use client";
import {useActionState,useState} from "react";
import {negotiate,type NegotiationState} from "@/app/actions/anime-negotiation";
import {lineFields,money,type EpisodeLine,type Quote} from "@/lib/anime/negotiation";
type Base={inquiry:string;expected:number;operationKey:string};
type DraftLine=Omit<EpisodeLine,"amount_minor">&{amount:string;advance:string};
function blank(work:string):DraftLine{return {work,season:"",episode:"",version:"",rights_holder:"",rights_evidence:"",territory:"PH",rights_from:"",rights_until:"",distribution:"",preview:"",restrictions:"",deliverables:"",audio:"",subtitles:"",delivery_due:"",amount:"",advance:"0"};}
function toMinor(s:string):number{if(!/^\d{1,10}(\.\d{1,2})?$/.test(s))return 0;const [whole,fraction=""]=s.split(".");return Number(whole)*100+Number(fraction.padEnd(2,"0"));}
function manilaInput(s:string){const t=new Date(s);return Number.isFinite(t.getTime())?new Date(t.getTime()+8*3600000).toISOString().slice(0,16):"";}
function Hidden({inquiry,expected,operationKey,kind}:Base&{kind:string}){const [stableKey]=useState(operationKey);return <><input type="hidden" name="inquiry" value={inquiry}/><input type="hidden" name="expected" value={expected}/><input type="hidden" name="key" value={stableKey}/><input type="hidden" name="kind" value={kind}/></>;}
export function QuoteForm(props:Base&{previous?:Quote;subject:string;label:string}){
 const [state,action,pending]=useActionState(negotiate,{} as NegotiationState);
 const [lines,setLines]=useState<DraftLine[]>(()=>props.previous?.lines.map(({amount_minor,...line},i)=>({...line,amount:(amount_minor/100).toFixed(2),advance:((props.previous?.payment_schedule?.advance_by_line[i]??0)/100).toFixed(2)}))??[blank(props.subject)]);
 const [method,setMethod]=useState<Quote["method"]>(props.previous?.method??"fixed_fee");
 const [valid,setValid]=useState(props.previous?manilaInput(props.previous.valid_until):"");
 const [trigger,setTrigger]=useState<"each_accepted"|"all_accepted"| "">(props.previous?.payment_schedule?.trigger??"");
 const [payment,setPayment]=useState(props.previous?.payment_terms??"");
 const payload:Quote={currency:"PHP",method,valid_until:valid?valid+":00+08:00":"",payment_terms:payment,payment_schedule:trigger?{trigger,advance_by_line:lines.map(l=>toMinor(l.advance))}:undefined,lines:lines.map(({amount,advance:_advance,...line})=>({...line,amount_minor:toMinor(amount)}))};
 const update=(i:number,key:keyof DraftLine,value:string)=>setLines(old=>old.map((line,j)=>j===i?{...line,[key]:value}:line));
 const total=payload.lines.reduce((s,l)=>s+l.amount_minor,0);
 return <form action={action} className="space-y-4" aria-busy={pending}>
 <Hidden {...props} kind="offer"/><input type="hidden" name="payload" value={JSON.stringify(payload)}/>
 <div className="grid gap-3 sm:grid-cols-2">
 <div><label htmlFor="method" className="field-label">Compensation method</label><select id="method" className="field" value={method} onChange={e=>setMethod(e.target.value as Quote["method"])}><option value="fixed_fee">Fixed fee (allocated by episode)</option><option value="per_accepted_episode">Per accepted episode</option></select></div>
 <div><label htmlFor="valid" className="field-label">Quotation valid until (Manila time)</label><input id="valid" type="datetime-local" className="field" value={valid} onChange={e=>setValid(e.target.value)} required/></div>
 </div>
 <div><label htmlFor="trigger" className="field-label">Negotiated balance due trigger</label><select required id="trigger" className="field" value={trigger} onChange={e=>setTrigger(e.target.value as typeof trigger)}><option value="">Choose agreed trigger</option><option value="each_accepted">Each accepted episode</option><option value="all_accepted">All contracted episodes accepted</option></select></div>
 <div><label htmlFor="payment" className="field-label">Exact compensation and payment terms</label><textarea id="payment" className="field" value={payment} onChange={e=>setPayment(e.target.value)} maxLength={4000} rows={3} required/></div>
 {lines.map((line,i)=><fieldset key={i} className="rounded-lg border p-3 space-y-3"><legend className="px-1 font-semibold">Episode {i+1}</legend>
 <div className="grid gap-3 sm:grid-cols-2">{lineFields.map(f=><div key={f.key} className={f.wide?"sm:col-span-2":""}><label className="field-label" htmlFor={i+"-"+f.key}>{f.label}</label>{f.wide?<textarea id={i+"-"+f.key} rows={2} className="field" value={line[f.key]} onChange={e=>update(i,f.key,e.target.value)} required maxLength={2000}/>:<input id={i+"-"+f.key} type={f.type??"text"} className="field" value={line[f.key]} onChange={e=>update(i,f.key,e.target.value)} required maxLength={2000}/>}</div>)}
 <div><label className="field-label" htmlFor={i+"-amount"}>Episode amount (PHP)</label><input id={i+"-amount"} type="text" inputMode="decimal" pattern="[0-9]{1,10}(\\.[0-9]{1,2})?" className="field" value={line.amount} onChange={e=>update(i,"amount",e.target.value)} required/></div><div><label className="field-label" htmlFor={i+"-advance"}>Advance due at binding (PHP, 0 if none)</label><input id={i+"-advance"} className="field" inputMode="decimal" value={line.advance} onChange={e=>update(i,"advance",e.target.value)} required/></div><div><p className="field-label">Territory</p><p className="text-sm">Philippines</p></div></div>
 {lines.length>1&&<button type="button" className="secondary-button" onClick={()=>setLines(old=>old.filter((_,j)=>i!==j))}>Remove episode</button>}
 </fieldset>)}
 <div className="flex flex-wrap gap-2"><button type="button" className="secondary-button" disabled={lines.length>=200||pending} onClick={()=>setLines(old=>[...old,{...old[old.length-1],episode:"",amount:"",advance:"0"}])}>Add episode</button></div>
 <div className="border-t pt-3 flex flex-wrap items-center justify-between gap-3"><p className="font-semibold">Proposed total: {money(total)}</p><button className="primary-button" disabled={pending||!trigger||total<=0||payload.lines.some(l=>l.amount_minor<=0)||lines.some(l=>!/^\d{1,10}(\.\d{1,2})?$/.test(l.advance)||toMinor(l.advance)>toMinor(l.amount))}>{pending?"Sending…":props.label}</button></div>
 {state.error&&<p role="alert" className="text-sm text-red-700">{state.error}</p>}
 </form>;
}
export function DecisionForm(props:Base&{kind:"agree"|"decline"|"withdraw";label:string}){
 const [state,action,pending]=useActionState(negotiate,{} as NegotiationState);const [reason,setReason]=useState("");
 return <form action={action} className="space-y-2"><Hidden {...props}/>
 {props.kind!=="agree"&&<textarea name="reason" className="field" aria-label="Reason (optional)" placeholder="Reason (optional)" rows={2} value={reason} onChange={e=>setReason(e.target.value)} maxLength={2000}/>}
 <button className={props.kind==="agree"?"primary-button":"secondary-button"} disabled={pending}>{pending?"Saving…":props.label}</button>
 {state.error&&<p role="alert" className="text-sm text-red-700">{state.error}</p>}
 </form>;
}
export function MessageForm(props:Base){
 const [state,action,pending]=useActionState(negotiate,{} as NegotiationState);const [message,setMessage]=useState("");
 return <form action={action} className="space-y-2"><Hidden {...props} kind="message"/><label className="field-label" htmlFor="message">Message</label><textarea id="message" name="text" className="field" value={message} onChange={e=>setMessage(e.target.value)} required maxLength={4000} rows={3}/><button className="secondary-button" disabled={pending}>{pending?"Sending…":"Send message"}</button>{state.error&&<p role="alert" className="text-sm text-red-700">{state.error}</p>}</form>;
}
