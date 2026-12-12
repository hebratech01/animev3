import Link from "next/link";
import {supportLink} from "@/lib/anime/support";
import {notFound,redirect} from "next/navigation";
import {randomUUID} from "node:crypto";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
import {localDateTime,type EpisodeLine} from "@/lib/anime/negotiation";
import {BeginForm,DraftForm,UploadForm,Preview,InspectionForm,ReuseForm,type Metadata,type Asset} from "./delivery-forms";
export const dynamic="force-dynamic";
type Delivery={id:string;line_no:number;revision:number;state:string;metadata:Metadata;submitted_at:string|null;inspection:null|{decision:string;findings:string;created_at:string};assets:Asset[]};
type Data={commitment_id:string;inquiry_id:string;lines:EpisodeLine[];deliveries:Delivery[]};
const states:Record<string,string>={draft:"Draft",submitted:"Awaiting inspection",accepted:"Accepted",correction_required:"Correction required"};
function ReadMetadata({metadata}:{metadata:Metadata}){return <dl className="text-sm space-y-2">{([["episode_title","Episode title"],["synopsis","Synopsis"],["track_manifest","Actual tracks"],["delivery_notes","Delivery notes"]] as const).map(([key,label])=><div key={key}><dt className="text-neutral-600">{label}</dt><dd className="whitespace-pre-wrap break-words">{metadata[key]}</dd></div>)}</dl>;}
export default async function DeliveryPage({params}:{params:Promise<{id:string}>}){
 const a=await getCurrentAccount();
 if(!a||!["administrator","licensor","production_contractor"].includes(a.role))redirect("/account");
 const {id}=await params;if(!/^[0-9a-f-]{36}$/i.test(id))notFound();
 const client=await createClient(true);const {data,error}=await client.rpc("anime_deliveries",{p_commitment:id});
 if(error?.code==="42501")notFound();if(error||!data)throw new Error("Unable to load contractual delivery.");
 const n=data as Data;const admin=a.role==="administrator";
 return <main className="account-frame space-y-4"><Link href={"/account/requests/"+n.inquiry_id} className="text-sm underline">Back to agreement</Link><h1 className="text-xl font-semibold">Episode deliveries</h1>
 {n.lines.map((l,idx)=>{const revisions=n.deliveries.filter(d=>d.line_no===idx+1);const d=revisions.at(-1);const base={commitment:id,delivery:d?.id};const draft=d?.state==="draft";const ready=!!d&&d.assets.some(m=>m.kind==="video"&&m.uploaded)&&d.assets.some(m=>m.kind==="thumbnail"&&m.uploaded)&&d.assets.every(m=>m.uploaded);
 return <section className="management-card space-y-3" key={idx}><div><h2 className="font-semibold break-words">{l.work} · {l.season} · {l.episode}</h2><p className="text-sm break-words">{l.version} · {d?states[d.state]??d.state:"Awaiting delivery"}</p></div>
 <details><summary className="cursor-pointer text-sm font-medium">Agreed deliverables and track requirements</summary><dl className="mt-2 space-y-1 text-sm"><dt className="text-neutral-600">Deliverables</dt><dd className="whitespace-pre-wrap break-words">{l.deliverables}</dd><dt className="text-neutral-600">Audio</dt><dd>{l.audio}</dd><dt className="text-neutral-600">Subtitles</dt><dd>{l.subtitles}</dd><dt className="text-neutral-600">Due date</dt><dd>{l.delivery_due}</dd><dt className="text-neutral-600">Rights scope</dt><dd className="whitespace-pre-wrap break-words">{l.distribution} · {l.restrictions} · {l.rights_from} to {l.rights_until} (exclusive)</dd></dl></details>
 {d&&<div className="space-y-3"><p className="text-sm font-medium">Revision {d.revision}{d.submitted_at?" · "+localDateTime(d.submitted_at):""}</p>
 {d.assets.map(m=><div key={m.id} className="rounded-lg border p-3 space-y-2"><p className="text-sm font-medium break-words">{m.label} · {m.kind}</p><p className="text-xs">{(m.expected_bytes/1048576).toFixed(2)} MiB · {m.uploaded?"Uploaded":"Awaiting upload"}</p>{m.uploaded?<Preview asset={m}/>:!admin&&draft?<UploadForm delivery={d.id} asset={m} existing={d.assets}/>:null}</div>)}
 {!admin&&draft&&<>{revisions.length>1&&<div className="space-y-2"><p className="text-sm font-medium">Unchanged assets from previous revision</p>{revisions[revisions.length-2].assets.filter(m=>m.uploaded&&!d.assets.some(a=>a.kind===m.kind&&(["video","thumbnail"].includes(m.kind)||a.label===m.label))).map(m=><ReuseForm key={m.id} {...base} operationKey={randomUUID()} source={m.id} label={m.label}/>)}</div>}<UploadForm key={"add-"+d.assets.length} delivery={d.id} existing={d.assets}/><DraftForm {...base} operationKey={randomUUID()} metadata={d.metadata} ready={ready}/></>}
 {!draft&&<ReadMetadata metadata={d.metadata}/>}
 {d.inspection&&<div className="rounded-lg border p-3 text-sm"><p className="font-semibold">{states[d.inspection.decision]}</p><p className="whitespace-pre-wrap break-words">{d.inspection.findings}</p></div>}
 {admin&&d.state==="submitted"&&<InspectionForm {...base} operationKey={randomUUID()}/>}<Link className="text-sm underline" href={supportLink("delivery",d.id)}>Report delivery issue</Link>
 </div>}
 {!admin&&(!d||d.state==="correction_required")&&<BeginForm {...base} operationKey={randomUUID()} line={idx+1} label={d?"Prepare corrected episode":"Prepare delivery"}/>}
 {revisions.length>1&&<details><summary className="cursor-pointer text-sm font-medium">Previous revisions</summary><div className="mt-2 space-y-2">{revisions.slice(0,-1).map(old=><div key={old.id} className="border-t pt-2 text-sm"><p>Revision {old.revision} · {states[old.state]}</p><p className="whitespace-pre-wrap break-words">{old.inspection?.findings}</p>{old.assets.filter(m=>m.uploaded).map(m=><div key={m.id} className="mt-2"><p>{m.label}</p><Preview asset={m}/></div>)}</div>)}</div></details>}
 </section>;})}
 </main>;
}
