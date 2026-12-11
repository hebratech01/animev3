import Link from "next/link";
import {redirect} from "next/navigation";
import {randomUUID} from "node:crypto";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
import InquiryForm from "./inquiry-form";
import {stateLabel} from "@/lib/anime/negotiation";
export const dynamic="force-dynamic";
type Inquiry={id:string;supplier:string;supplier_role:string;subject:string;requested_scope:string;created_at:string;status:string;needs_action:boolean};
type Supplier={id:string;display_name:string;role:string;active:boolean};
export default async function Requests({searchParams}:{searchParams:Promise<{sent?:string}>}){
 const a=await getCurrentAccount();
 if(!a||!["administrator","licensor","production_contractor"].includes(a.role))redirect("/account");
 const client=await createClient(true);
 const {data,error}=await client.rpc("anime_inquiries");
 if(error)throw new Error("Unable to load requests");
 const rows=((Array.isArray(data)?data:[]) as Inquiry[]).sort((a,b)=>Number(b.needs_action)-Number(a.needs_action));
 const isAdmin=a.role==="administrator";
 let suppliers:Supplier[]=[];
 if(isAdmin){
  const result=await client.rpc("enrollment_list_accounts");
  if(result.error)throw new Error("Unable to load suppliers");
  suppliers=((Array.isArray(result.data)?result.data:[]) as Supplier[]).filter(s=>s.active&&["licensor","production_contractor"].includes(s.role));
 }
 const params=await searchParams;
 return <main className="account-frame space-y-4">
 <Link href="/account" className="text-sm underline">Back to account</Link>
 <h1 className="text-xl font-semibold">Requests</h1>
 {params.sent==="1"&&isAdmin&&<p role="status" className="text-sm">Request sent.</p>}
 {isAdmin&&<section className="management-card space-y-3"><h2 className="font-semibold">New request</h2>{suppliers.length?<InquiryForm key={randomUUID()} suppliers={suppliers} operationKey={randomUUID()}/>:<p className="text-sm">No active suppliers. <Link className="underline" href="/account/invitations">Invite a supplier</Link>.</p>}</section>}
 <section className="management-card space-y-3"><h2 className="font-semibold">{isAdmin?"Sent requests":"Received requests"}</h2>
 {rows.length===0?<p className="text-sm text-neutral-600">No requests yet.</p>:rows.map(q=><article key={q.id} className="border-t pt-3 space-y-1"><h3 className="font-semibold break-words"><Link className="underline" href={"/account/requests/"+q.id}>{q.subject}</Link></h3>{isAdmin&&<p className="text-sm">{q.supplier} · {q.supplier_role==="licensor"?"Licensor":"Production Contractor"}</p>}<p className="text-sm font-medium">{stateLabel[q.status]??q.status}{q.needs_action?" · Your response needed":""}</p><p className="text-sm whitespace-pre-wrap break-words">{q.requested_scope}</p><p className="text-xs text-neutral-600">{new Date(q.created_at).toLocaleString("en-PH",{timeZone:"Asia/Manila"})}</p></article>)}
 </section></main>;
}
