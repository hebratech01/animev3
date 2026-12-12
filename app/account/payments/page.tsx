import Link from "next/link";
import {redirect} from "next/navigation";
import {randomUUID} from "node:crypto";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
import {money,localDateTime} from "@/lib/anime/negotiation";
import {supportLink} from "@/lib/anime/support";
import {PaymentForm} from "./payment-form";
export const dynamic="force-dynamic";
type Obligation={id:string;line:number;kind:string;amount_minor:number;trigger_at:string;settlement_id:string|null;confirmed_at:string|null;reference:string|null};
type Contract={id:string;inquiry_id:string;subject:string;supplier:string|null;amount_minor:number;schedule:null|{trigger:string;advance_by_line:number[]};terms:string;earned:number;obligations:Obligation[]};
export default async function Payments(){
 const account=await getCurrentAccount();if(!account||!["administrator","licensor","production_contractor"].includes(account.role))redirect("/account");
 const client=await createClient(true);const {data,error}=await client.rpc("anime_supplier_payments");if(error||!data)throw new Error("Unable to load supplier payments.");
 const n=data as {enabled:boolean;contracts:Contract[]};const admin=account.role==="administrator";
 return <main className="account-frame space-y-4"><Link href="/account" className="text-sm underline">Back to account</Link><h1 className="text-xl font-semibold">{admin?"Supplier payments":"Payments"}</h1>
 {admin&&!n.enabled&&<p className="text-sm">Classroom supplier payments are not enabled.</p>}
 {!n.contracts.length&&<p className="text-sm">No binding supplier agreements yet.</p>}
 {n.contracts.map(c=>{const due=c.obligations.reduce((t,o)=>t+(o.confirmed_at?0:o.amount_minor),0),paid=c.obligations.reduce((t,o)=>t+(o.confirmed_at?o.amount_minor:0),0),advance=c.obligations.filter(o=>o.kind==="advance"&&o.confirmed_at).reduce((t,o)=>t+o.amount_minor,0);
 return <section key={c.id} className="management-card space-y-3"><h2 className="font-semibold break-words"><Link href={"/account/requests/"+c.inquiry_id} className="underline">{c.subject}</Link></h2>{c.supplier&&<p className="text-sm">{c.supplier}</p>}
 <dl className="grid grid-cols-2 gap-3 text-sm"><div><dt>Contract amount</dt><dd className="font-semibold">{money(c.amount_minor)}</dd></div><div><dt>Earned compensation</dt><dd className="font-semibold">{money(c.earned)}</dd></div><div><dt>Due and unpaid</dt><dd className="font-semibold">{money(due)}</dd></div><div><dt>Confirmed settlement</dt><dd className="font-semibold">{money(paid)}</dd></div>{advance>0&&<div><dt>Confirmed advances</dt><dd>{money(advance)}</dd></div>}</dl>
 {!c.schedule?<p className="text-sm">Payment trigger is not structured in the agreement. Review the negotiated terms before recognizing obligations.</p>:<p className="text-sm">{c.schedule.trigger==="all_accepted"?"Balance due after all contracted episodes are accepted.":"Balance due for each accepted episode."}</p>}
 <details><summary className="cursor-pointer text-sm font-medium">Accepted payment terms</summary><p className="mt-2 text-sm whitespace-pre-wrap break-words">{c.terms}</p></details>
 {!c.obligations.length&&c.schedule&&<p className="text-sm">No payment obligation has been triggered.</p>}
 {c.obligations.map(o=><article key={o.id} className="border-t pt-3 space-y-2"><h3 className="font-medium">Episode line {o.line} · {o.kind==="advance"?"Advance":"Balance"} · {money(o.amount_minor)}</h3><p className="text-sm">{o.confirmed_at?"Confirmed":o.settlement_id?"Awaiting confirmation":"Due"} · {localDateTime(o.confirmed_at??o.trigger_at)}</p>{o.reference&&<p className="text-xs break-all">{o.reference}</p>}{admin&&!o.confirmed_at&&<PaymentForm operationKey={randomUUID()} id={o.settlement_id??o.id} kind={o.settlement_id?"confirm":"request"} enabled={n.enabled}/>}</article>)}
 <div className="flex flex-wrap gap-3"><Link className="text-sm underline" href={"/account/contracts/"+c.id}>Agreement obligations</Link><Link className="text-sm underline" href={supportLink("inquiry",c.inquiry_id)}>Report a settlement discrepancy</Link></div>
 </section>;})}</main>;
}
