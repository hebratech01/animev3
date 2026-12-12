import Link from "next/link";
import {supportLink} from "@/lib/anime/support";
import {notFound,redirect} from "next/navigation";
import {randomUUID} from "node:crypto";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
import {lineFields,localDateTime,money,stateLabel,type Negotiation,type Quote,type NegotiationEvent} from "@/lib/anime/negotiation";
import {QuoteForm,DecisionForm,MessageForm} from "./negotiation-forms";
import {AcquisitionSection,type AcquisitionStatus} from "./acquisition-section";
export const dynamic="force-dynamic";
function QuoteDetails({quote}:{quote:Quote}){
 return <div className="space-y-3"><dl className="grid gap-2 sm:grid-cols-2 text-sm">
 <div><dt className="text-neutral-600">Compensation</dt><dd>{quote.method==="fixed_fee"?"Fixed fee (allocated by episode)":"Per accepted episode"}</dd></div>
 <div><dt className="text-neutral-600">Valid until</dt><dd>{localDateTime(quote.valid_until)}</dd></div>
 <div className="sm:col-span-2"><dt className="text-neutral-600">Payment terms</dt><dd className="whitespace-pre-wrap break-words">{quote.payment_terms}</dd></div>
 {quote.payment_schedule&&<div><dt className="text-neutral-600">Balance trigger</dt><dd>{quote.payment_schedule.trigger==="all_accepted"?"All episodes accepted":"Each episode accepted"}</dd></div>}
 </dl>
 {quote.lines.map((line,i)=><section key={i} className="rounded-lg border p-3 space-y-2"><h3 className="font-semibold break-words">{line.work} · {line.season} · {line.episode} · {line.version}</h3><dl className="grid gap-2 sm:grid-cols-2 text-sm">
 {lineFields.filter(f=>!["work","season","episode","version"].includes(f.key)).map(f=><div key={f.key} className={f.wide?"sm:col-span-2":""}><dt className="text-neutral-600">{f.label}</dt><dd className="whitespace-pre-wrap break-words">{line[f.key]}</dd></div>)}
 <div><dt className="text-neutral-600">Territory</dt><dd>Philippines</dd></div><div><dt className="text-neutral-600">Episode amount</dt><dd>{money(line.amount_minor)}</dd></div>{quote.payment_schedule&&<div><dt className="text-neutral-600">Advance at binding</dt><dd>{money(quote.payment_schedule.advance_by_line[i])}</dd></div>}</dl></section>)}
 <p className="font-semibold text-right">Proposed total: {money(quote.lines.reduce((s,l)=>s+l.amount_minor,0))}</p>
 </div>;
}
function QuoteComparison({before,after}:{before:Quote;after:Quote}){
 const changes:{label:string;before:string;after:string}[]=[];
 const add=(label:string,a:string,b:string)=>{if(a!==b)changes.push({label,before:a,after:b});};
 add("Compensation method",before.method==="fixed_fee"?"Fixed fee":"Per accepted episode",after.method==="fixed_fee"?"Fixed fee":"Per accepted episode");
 add("Validity",localDateTime(before.valid_until),localDateTime(after.valid_until));
 add("Payment terms",before.payment_terms,after.payment_terms);
 add("Balance trigger",before.payment_schedule?.trigger??"Not structured",after.payment_schedule?.trigger??"Not structured");
 add("Advance allocation",before.payment_schedule?.advance_by_line.map(money).join(" / ")??"Not structured",after.payment_schedule?.advance_by_line.map(money).join(" / ")??"Not structured");
 const identity=(l:Quote["lines"][number])=>JSON.stringify([l.work,l.season,l.episode,l.version].map(v=>v.trim().toLowerCase()));
 const label=(l:Quote["lines"][number])=>[l.work,l.season,l.episode,l.version].join(" · ");
 const old=new Map(before.lines.map(l=>[identity(l),l]));
 const next=new Map(after.lines.map(l=>[identity(l),l]));
 for(const [key,l] of old){
  const revised=next.get(key);
  if(!revised){add(label(l),"Included","Removed");continue;}
  for(const f of lineFields)add(label(l)+" · "+f.label,l[f.key],revised[f.key]);
  add(label(l)+" · Episode amount",money(l.amount_minor),money(revised.amount_minor));
 }
 for(const [key,l] of next)if(!old.has(key))add(label(l),"Not included","Added · "+money(l.amount_minor));
 add("Proposed total",money(before.lines.reduce((n,l)=>n+l.amount_minor,0)),money(after.lines.reduce((n,l)=>n+l.amount_minor,0)));
 return <details className="rounded-lg border p-3"><summary className="cursor-pointer font-medium text-sm">Changes from previous proposal ({changes.length})</summary><div className="mt-3 space-y-3">{changes.length===0?<p className="text-sm">No changed terms.</p>:changes.map((c,i)=><div key={i} className="border-t pt-2 text-sm"><p className="font-medium break-words">{c.label}</p><div className="grid gap-2 sm:grid-cols-2"><div><p className="text-xs text-neutral-600">Previous</p><p className="whitespace-pre-wrap break-words">{c.before}</p></div><div><p className="text-xs text-neutral-600">Proposed</p><p className="whitespace-pre-wrap break-words">{c.after}</p></div></div></div>)}</div></details>;
}
export default async function RequestDetail({params}:{params:Promise<{id:string}>}){
 const account=await getCurrentAccount();
 if(!account||!["administrator","licensor","production_contractor"].includes(account.role))redirect("/account");
 const {id}=await params;
 if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id))notFound();
 const client=await createClient(true);
 const {data,error}=await client.rpc("anime_negotiation",{p_inquiry:id});
 if(error?.code==="42501")notFound();
 if(error||!data)throw new Error("Unable to load negotiation");
 const n=data as Negotiation;
 const acquisitionResult=await client.rpc("anime_acquisition_status",{p_inquiry:id});
 if(acquisitionResult.error||!acquisitionResult.data)throw new Error("Unable to load acquisition");
 const acquisition=acquisitionResult.data as AcquisitionStatus;
 const locked=!!acquisition.intent&&["prepared","sent","cancel_requested","bound"].includes(acquisition.intent.state);
 const offers=n.events.filter(e=>e.kind==="offer");
 const latest=offers[offers.length-1];
 const previous=latest?.payload as Quote|undefined;
 const opposite=latest&&latest.actor_role!==account.role;
 const open=n.status==="open",offered=n.status==="offer",expired=n.status==="expired";
 const base={inquiry:id,expected:n.state_no};
 const eventLabel=(e:NegotiationEvent)=>e.kind==="offer"?"Proposal #"+e.event_no:e.kind==="agree"?"Preliminary terms agreed · proposal #"+e.quote_no:e.kind==="decline"?"Declined":e.kind==="withdraw"?"Withdrawn":"Message";
 return <main className="account-frame space-y-4">
 <Link href="/account/requests" className="text-sm underline">Back to requests</Link>
 <header className="space-y-2"><h1 className="text-xl font-semibold break-words">{n.inquiry.subject}</h1><p className="text-sm">{n.inquiry.supplier_role==="licensor"?"License negotiation":"Production negotiation"} · {n.inquiry.supplier}</p><p className="text-sm font-semibold">{acquisition.commitment?"Bound":stateLabel[n.status]??n.status}</p><p className="text-sm whitespace-pre-wrap break-words">{n.inquiry.requested_scope}</p></header>
 {latest&&previous&&<section className="management-card space-y-3"><h2 className="font-semibold">Latest proposal #{latest.event_no}</h2><p className="text-sm">Proposed by {latest.actor} · {localDateTime(latest.created_at)}</p><QuoteDetails quote={previous}/>{offers.length>1&&<QuoteComparison before={offers[offers.length-2].payload as Quote} after={previous}/>}
 {!acquisition.commitment&&<p className="text-sm">These are preliminary terms. A binding agreement or order requires verified rights and authorization.</p>}
 {offered&&opposite&&<DecisionForm key={"agree-"+n.state_no} {...base} operationKey={randomUUID()} kind="agree" label="Agree to these preliminary terms"/>}
 {(offered&&opposite||open&&account.role!=="administrator")&&<DecisionForm key={"decline-"+n.state_no} {...base} operationKey={randomUUID()} kind="decline" label="Decline"/>}
 {offered&&!opposite&&<DecisionForm key={"withdraw-"+n.state_no} {...base} operationKey={randomUUID()} kind="withdraw" label="Withdraw proposal"/>}
 </section>}
 {!latest&&open&&<section className="management-card">{account.role==="administrator"?<DecisionForm {...base} operationKey={randomUUID()} kind="withdraw" label="Withdraw request"/>:<DecisionForm {...base} operationKey={randomUUID()} kind="decline" label="Decline request"/>}</section>}
 <AcquisitionSection data={acquisition} inquiry={id} quote={previous} quoteNo={latest?.event_no} agreed={n.status==="terms_agreed"} isAdmin={account.role==="administrator"} supplierRole={n.inquiry.supplier_role}/>
 {acquisition.commitment&&<section className="management-card space-y-2"><h2 className="font-semibold">Contracted episode deliveries</h2><Link className="secondary-button inline-block" href={"/account/deliveries/"+acquisition.commitment.id}>{account.role==="administrator"?"Review deliveries":"Manage deliveries"}</Link><Link className="secondary-button inline-block" href="/account/payments">Payments</Link><Link className="secondary-button inline-block" href={"/account/contracts/"+acquisition.commitment.id}>Agreement obligations</Link></section>}
 {!locked&&<details className="management-card" open={open&&!latest}><summary className="font-semibold cursor-pointer">{latest?(offered&&opposite?"Make counteroffer":expired?"Renew proposal":"Revise terms"):"Prepare quotation"}</summary><div className="mt-3"><QuoteForm key={"quote-"+n.state_no} {...base} operationKey={randomUUID()} previous={previous} subject={n.inquiry.subject} label={latest?(offered&&opposite?"Send counteroffer":"Send revised quotation"):"Send quotation"}/></div></details>}
 <section className="management-card space-y-3"><h2 className="font-semibold">Discussion and revision history</h2>
 {n.events.length===0&&<p className="text-sm text-neutral-600">No negotiation activity yet.</p>}
 {n.events.map(e=><article className="border-t pt-3 space-y-1" key={e.event_no}><p className="font-semibold text-sm">{eventLabel(e)}</p><p className="text-xs text-neutral-600">{e.actor} · {localDateTime(e.created_at)}</p>{e.kind==="offer"?<details className="text-sm"><summary className="cursor-pointer">View exact proposed terms</summary><div className="mt-2"><QuoteDetails quote={e.payload as Quote}/></div></details>:<p className="text-sm whitespace-pre-wrap break-words">{(e.payload as {text?:string;reason?:string}).text??(e.payload as {reason?:string}).reason}</p>}</article>)}
 <MessageForm key={"message-"+n.events.length} {...base} operationKey={randomUUID()}/>
 </section><Link className="text-sm underline" href={supportLink("inquiry",id)}>Get help with this request</Link></main>;
}
