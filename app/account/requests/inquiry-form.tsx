"use client";
import {useActionState,useState} from "react";
import {openInquiry,type InquiryState} from "@/app/actions/anime-inquiry";
type Supplier={id:string;display_name:string;role:string};
export default function InquiryForm({suppliers,operationKey}:{suppliers:Supplier[];operationKey:string}){
 const [state,action,pending]=useActionState(openInquiry,{} as InquiryState);
 const [supplier,setSupplier]=useState("");
 const [subject,setSubject]=useState("");
 const [scope,setScope]=useState("");
 return <form action={action} className="space-y-3" aria-busy={pending}>
 <input type="hidden" name="key" value={operationKey}/>
 <label htmlFor="supplier" className="field-label">Supplier</label>
 <select id="supplier" name="supplier" className="field" required value={supplier} onChange={e=>setSupplier(e.target.value)} disabled={pending}><option value="">Select supplier</option>{suppliers.map(s=><option key={s.id} value={s.id}>{s.display_name} — {s.role==="licensor"?"Licensor":"Production Contractor"}</option>)}</select>
 <label htmlFor="subject" className="field-label">Anime or requested work</label>
 <input id="subject" name="subject" className="field" value={subject} onChange={e=>setSubject(e.target.value)} maxLength={160} required readOnly={pending}/>
 <label htmlFor="scope" className="field-label">Requested scope</label>
 <textarea id="scope" name="scope" className="field" rows={5} maxLength={6000} value={scope} onChange={e=>setScope(e.target.value)} required readOnly={pending}/>
 {state.error&&<p role="alert" className="text-sm text-red-700">{state.error}</p>}
 <button className="primary-button" disabled={pending||suppliers.length===0}>{pending?"Sending…":"Send request"}</button>
 </form>;
}
