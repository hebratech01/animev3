import Link from "next/link";
import {notFound,redirect} from "next/navigation";
import {randomUUID} from "node:crypto";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
import {uuid} from "@/lib/anime/playback";
import {money,localDateTime,type EpisodeLine} from "@/lib/anime/negotiation";
import {supportLink} from "@/lib/anime/support";
import {ContractForm,Evidence} from "./contract-form";
export const dynamic="force-dynamic";
type Status={contract_minor:number;surviving_minor:number;contracted_lines:number;accepted_lines:number;terminated_lines:number;earned_minor:number;due_minor:number;paid_minor:number;open_cases:number;structured_terms:boolean;supply_financial_ready:boolean;rights_until:string|null;rights_elapsed:boolean};
type Termination={id:string;state:string;proposer:string;proposer_role:string;hash:string;reason:string;remaining:{line_no:number;amount_minor:number}[];release_minor:number;surviving_minor:number;current:boolean|null;decision:{decision:string;reason:string}|null};
type RecordData={actor:string;status:Status;termination_eligible:boolean;terminations:Termination[];completion:{kind:string;at:string;findings:string}[]};
const label:Record<string,string>={proposed:"Proposed",agreed:"Mutually agreed — not effective",requested:"Awaiting Headquarters",effective:"Effective termination",declined:"Declined",withdrawn:"Withdrawn",stale:"Evidence changed — not effective"};
export default async function ContractPage({params}:{params:Promise<{id:string}>}){
 const a=await getCurrentAccount();if(!a||!["administrator","licensor","production_contractor"].includes(a.role))redirect("/account");
 const {id}=await params;if(!uuid.test(id))notFound();
 const client=await createClient(true);const [r,d]=await Promise.all([client.rpc("anime_contract_status",{p_commitment:id}),client.rpc("anime_deliveries",{p_commitment:id})]);
 if(r.error?.code==="42501"||d.error?.code==="42501")notFound();if(r.error||d.error||!r.data||!d.data)throw new Error("Unable to load agreement status.");
 const n=r.data as RecordData,s=n.status,delivery=d.data as {inquiry_id:string;lines:EpisodeLine[]},admin=a.role==="administrator",completed=n.completion.some(x=>x.kind==="supply_financial"),closed=n.completion.some(x=>x.kind==="closed");
 const base={commitment:id};
 return <main className="account-frame space-y-4"><Link className="text-sm underline" href={"/account/requests/"+delivery.inquiry_id}>Back to agreement</Link><h1 className="text-xl font-semibold">Agreement obligations</h1>
 <section className="management-card space-y-3"><h2 className="font-semibold">{!s.supply_financial_ready?"Outstanding obligations":closed&&s.rights_elapsed?"Closed — recorded":completed?"Supply and financial completion recorded":"Ready for completion review"}</h2>
 <dl className="grid grid-cols-2 gap-3 text-sm"><div><dt>Accepted episodes</dt><dd>{s.accepted_lines} / {s.contracted_lines}</dd></div><div><dt>Terminated episodes</dt><dd>{s.terminated_lines}</dd></div><div><dt>Original commitment</dt><dd>{money(s.contract_minor)}</dd></div><div><dt>Surviving commitment</dt><dd>{money(s.surviving_minor)}</dd></div><div><dt>Earned compensation</dt><dd>{money(s.earned_minor)}</dd></div><div><dt>Due and unpaid</dt><dd>{money(s.due_minor-s.paid_minor)}</dd></div><div><dt>Confirmed settlement</dt><dd>{money(s.paid_minor)}</dd></div><div><dt>Open supplier concerns</dt><dd>{s.open_cases}</dd></div></dl>
 <p className="text-sm">{s.rights_elapsed?"Recorded rights windows have elapsed.":"Rights obligations continue through "+s.rights_until+" (end exclusive)."}</p>{!s.structured_terms&&<p className="text-sm">Accepted payment terms lack a structured trigger; automatic financial completion is unavailable.</p>}
 {completed&&!s.supply_financial_ready&&<p className="text-sm">New unresolved evidence exists after recorded completion.</p>}
 {n.completion.map(x=><div className="border-t pt-2 text-sm space-y-1" key={x.kind}><p className="font-medium">{x.kind==="closed"?"Formal closure":"Supply and financial completion"} · {localDateTime(x.at)}</p><p className="whitespace-pre-wrap break-words">{x.findings}</p></div>)}
 {admin&&s.supply_financial_ready&&!completed&&<ContractForm {...base} operationKey={randomUUID()} kind="complete" hidden={{completion:"supply_financial"}} label="Record supply and financial completion"><Evidence label="Verified acceptance, settlement and concern resolution"/></ContractForm>}
 {admin&&s.supply_financial_ready&&completed&&s.rights_elapsed&&!closed&&<ContractForm {...base} operationKey={randomUUID()} kind="complete" hidden={{completion:"closed"}} label="Record final closure"><Evidence label="Verified remaining rights and contractual obligations resolved"/></ContractForm>}
 <div className="flex flex-wrap gap-3"><Link className="text-sm underline" href={"/account/deliveries/"+id}>Delivery history</Link><Link className="text-sm underline" href="/account/payments">Payments</Link><Link className="text-sm underline" href={supportLink("inquiry",delivery.inquiry_id)}>Report discrepancy</Link></div></section>
 <section className="management-card space-y-3"><h2 className="font-semibold">Termination of remaining supply</h2>
 {n.termination_eligible&&<details><summary className="cursor-pointer text-sm">Propose mutual termination</summary><div className="mt-2 space-y-2"><p className="text-sm">Only remaining unaccepted per-episode supply with no advances is supported. Existing accepted rights and compensation remain unchanged. Headquarters authorization is required.</p><ContractForm {...base} operationKey={randomUUID()} kind="propose" label="Propose termination"><Evidence label="Actual negotiated reason"/></ContractForm></div></details>}
 {!n.termination_eligible&&!n.terminations.length&&<p className="text-sm">No eligible remaining scope. Agreements with advances or other compensation terms require a separate authorized adjustment.</p>}
 {n.terminations.map(t=>{const opposite=admin!==(t.proposer_role==="administrator"),fields={termination:t.id,hash:t.hash};return <article key={t.id} className="border-t pt-3 space-y-2"><h3 className="font-medium">{label[t.state]??t.state}</h3><p className="text-sm whitespace-pre-wrap break-words">{t.reason}</p><p className="text-sm">Proposed reduction {money(t.release_minor)} · surviving compensation {money(t.surviving_minor)}</p>{t.remaining.map(x=>{const line=delivery.lines[x.line_no-1];return <p key={x.line_no} className="text-sm break-words">{line?line.work+" · "+line.season+" · "+line.episode:"Line "+x.line_no} · {money(x.amount_minor)}</p>;})}{t.decision&&<p className="text-sm whitespace-pre-wrap break-words">{t.decision.reason}</p>}
 {t.state==="proposed"&&opposite&&t.current&&<ContractForm {...base} operationKey={randomUUID()} kind="respond" hidden={{...fields,action:"agree"}} label="Agree to exact termination scope"/>}
 {t.state==="proposed"&&opposite&&<ContractForm {...base} operationKey={randomUUID()} kind="respond" hidden={{...fields,action:"decline"}} label="Decline proposal"/>}
 {["proposed","agreed"].includes(t.state)&&t.proposer===n.actor&&<ContractForm {...base} operationKey={randomUUID()} kind="respond" hidden={{...fields,action:"withdraw"}} label="Withdraw proposal"/>}
 {t.state==="agreed"&&admin&&t.current&&<ContractForm {...base} operationKey={randomUUID()} kind="request" hidden={fields} label="Request Headquarters decision"/>}
 {!t.current&&["proposed","agreed","requested"].includes(t.state)&&<p className="text-sm">Current scope changed; no termination is effective.</p>}</article>;})}</section></main>;
}
