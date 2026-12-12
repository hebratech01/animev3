import {randomUUID} from "node:crypto";
import {money,localDateTime,type Quote} from "@/lib/anime/negotiation";
import {RightsReviewForm,AcquisitionButton} from "./acquisition-forms";
export type AcquisitionStatus={
 intent:null|{id:string;quote_no:number;amount_minor:string;state:string;valid_until:string;grant_expires_at:string|null;grant_received:boolean;grant_current:boolean|null;terminal_acknowledged:boolean;no_grant_reason:string|null};
 reviews:{id:string;quote_no:number;line_no:number;decision:"verified"|"rejected";evidence_reference:string;findings:string;reviewed_at:string}[];
 commitment:null|{id:string;bound_at:string;amount_minor:string};transport_ready:boolean;
};
const label:Record<string,string>={prepared:"Authority request prepared",sent:"Awaiting Headquarters authority",cancel_requested:"Cancellation awaiting reconciliation",bound:"Bound",never_bound:"Not bound"};
export function AcquisitionSection({data,inquiry,quote,quoteNo,agreed,isAdmin,supplierRole}:{data:AcquisitionStatus;inquiry:string;quote?:Quote;quoteNo?:number;agreed:boolean;isAdmin:boolean;supplierRole:string}){
 const i=data.intent,c=data.commitment;
 if(!i&&!agreed)return null;
 const reviews=quote?.lines.map((_,idx)=>data.reviews.filter(r=>r.quote_no===quoteNo&&r.line_no===idx+1).at(-1))??[];
 const verified=reviews.length>0&&reviews.every(r=>r?.decision==="verified");
 const locked=!!i&&["prepared","sent","cancel_requested","bound"].includes(i.state);
 const base={inquiry,quote:quoteNo,intent:i?.id};
 return <section className="management-card space-y-4"><h2 className="font-semibold">{c?(supplierRole==="licensor"?"Licensing agreement":"Production order"):"Rights and acquisition authority"}</h2>
 {c?<div className="space-y-1"><p className="font-medium">Binding recorded</p><p className="text-sm">Reference: {c.id}</p><p className="text-sm">Agreed total: {money(Number(c.amount_minor))}</p><p className="text-sm">Bound {localDateTime(c.bound_at)}</p>{isAdmin&&<p className="text-sm">{i?.terminal_acknowledged?"Headquarters outcome acknowledged":"Headquarters outcome awaiting acknowledgement"}</p>}</div>:<>
 {isAdmin&&agreed&&quote&&<div className="space-y-3"><p className="text-sm">Review each exact episode against actual rights documents before requesting authority.</p>{quote.lines.map((l,idx)=>{const r=reviews[idx];return <details className="rounded-lg border p-3" key={quoteNo+"-"+idx+"-"+(r?.id??"new")}><summary className="cursor-pointer font-medium text-sm break-words">{l.work} · {l.season} · {l.episode} · {l.version} — {r?.decision==="verified"?"Verified":r?.decision==="rejected"?"Rejected":"Review needed"}</summary><div className="space-y-2 mt-3"><p className="text-sm">Claimed holder: {l.rights_holder}</p><p className="text-sm break-words">Claimed evidence: {l.rights_evidence}</p>{r&&<div className="text-sm break-words"><p>Reviewed: {r.evidence_reference}</p><p>{r.findings}</p></div>}<RightsReviewForm {...base} operationKey={randomUUID()} line={idx+1} reference={r?.evidence_reference??l.rights_evidence} findings={r?.findings}/></div></details>;})}</div>}
 {i&&<div className="space-y-1 rounded-lg border p-3"><p className="font-medium">{i.no_grant_reason==="declined"?"Headquarters declined — no commitment":i.no_grant_reason==="cancelled"?"Cancellation confirmed — no commitment":label[i.state]??i.state}</p><p className="text-sm">Exact amount: {money(Number(i.amount_minor))}</p>{i.grant_received&&i.grant_expires_at&&<p className="text-sm">Authority expiry: {localDateTime(i.grant_expires_at)}</p>}{i.state==="never_bound"&&i.grant_received&&!i.terminal_acknowledged&&<p className="text-sm">Previous hold awaits reconciliation.</p>}</div>}
 {isAdmin?<div className="space-y-2">
 {!locked&&agreed&&<AcquisitionButton {...base} operationKey={randomUUID()} kind="prepare" label="Prepare authority request" disabled={!verified||!!(i?.grant_received&&!i.terminal_acknowledged)}/>}
 {i?.state==="prepared"&&<><AcquisitionButton {...base} operationKey={randomUUID()} kind="send" label="Request Headquarters authority" disabled={!data.transport_ready||!verified||!quote?.payment_schedule}/>{!quote?.payment_schedule&&<p className="text-sm">Negotiate an explicit payment schedule before requesting authority.</p>}{!data.transport_ready&&<p className="text-sm">Headquarters Anime authority connection is not available. No request has been sent.</p>}<AcquisitionButton {...base} operationKey={randomUUID()} kind="cancel" secondary label="Cancel preparation"/></>}
 {i?.state==="sent"&&<><AcquisitionButton {...base} operationKey={randomUUID()} kind="bind" label={supplierRole==="licensor"?"Bind licensing agreement":"Issue production order"} disabled={!i.grant_current||!verified||!agreed}/><AcquisitionButton {...base} operationKey={randomUUID()} kind={i.grant_received?"never_bound":"cancel"} secondary label="Cancel acquisition"/></>}
 {i?.state==="cancel_requested"&&i.grant_received&&<AcquisitionButton {...base} operationKey={randomUUID()} kind="never_bound" secondary label="Confirm no commitment was made"/>}
 {i?.state==="cancel_requested"&&!i.grant_received&&<><p className="text-sm">Awaiting authenticated authority outcome before releasing the hold.</p><AcquisitionButton {...base} operationKey={randomUUID()} kind="cancel" secondary label="Retry cancellation request"/></>}
 </div>:<p className="text-sm">Awaiting rights review and applicable commercial authorization. Preliminary terms do not authorize delivery.</p>}
 </>}
 </section>;
}
