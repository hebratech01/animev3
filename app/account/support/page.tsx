import Link from "next/link";
import {redirect} from "next/navigation";
import {randomUUID} from "node:crypto";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
import {uuid} from "@/lib/anime/playback";
import {caseLabel,contextLabel,type SupportWorkspace} from "@/lib/anime/support";
import {localDateTime} from "@/lib/anime/negotiation";
import {SupportForm,Note,TextField} from "./forms";
export const dynamic="force-dynamic";
export default async function Support({searchParams}:{searchParams:Promise<{kind?:string;context?:string;view?:string}>}){
 const actor=await getCurrentAccount();if(!actor)redirect("/account");
 const q=await searchParams,kind=q.kind??"general",context=q.context??"";
 const scoped=kind!=="general"&&Object.hasOwn(contextLabel,kind)&&uuid.test(context);
 const client=await createClient(true);const {data,error}=await client.rpc("anime_support_workspace",{p_case:null});if(error||!data)throw new Error("Unable to load support");
 const w=data as SupportWorkspace,admin=w.role==="administrator",view=q.view==="resolved"?"resolved":"open",rows=w.cases.filter(c=>view==="resolved"?c.state==="resolved":c.state!=="resolved");
 const existing=scoped?w.cases.filter(c=>c.context_kind===kind&&c.context_id===context&&c.state!=="resolved"):[];
 return <main className="account-frame space-y-4"><Link href="/account" className="text-sm underline">Back to account</Link><h1 className="text-xl font-semibold">{admin?"Support work queue":"Support"}</h1>
 {(!admin||scoped)&&<details className="management-card" open={scoped&&!existing.length}><summary className="cursor-pointer font-medium">{scoped?"Report "+contextLabel[kind].toLowerCase()+" concern":"Open a general concern"}</summary><div className="mt-3 space-y-2">{existing.map(c=><p key={c.id} className="text-sm"><Link className="underline" href={"/account/support/"+c.id}>{c.subject} · {caseLabel[c.state]}</Link></p>)}<SupportForm operationKey={randomUUID()} kind="open" hidden={{context_kind:scoped?kind:"general",context:scoped?context:""}} label="Submit concern"><TextField name="subject" label="Issue"/><Note label="What happened? Include relevant non-sensitive details. Do not share passwords or payment credentials."/></SupportForm></div></details>}
 <nav className="flex gap-2" aria-label="Cases"><Link className={view==="open"?"primary-button":"secondary-button"} href="/account/support">Open cases</Link><Link className={view==="resolved"?"primary-button":"secondary-button"} href="/account/support?view=resolved">Resolved</Link></nav>
 <section className="space-y-3">{!rows.length&&<p className="text-sm">No {view==="resolved"?"resolved":"open"} cases.</p>}{rows.map(c=><Link key={c.id} className="management-card block space-y-1" href={"/account/support/"+c.id}><h2 className="font-medium break-words">{c.subject}</h2><p className="text-sm">{contextLabel[c.context_kind]} · {caseLabel[c.state]}</p>{admin&&c.participant&&<p className="text-sm break-words">{c.participant}{c.mine?" · Assigned to you":""}</p>}<p className="text-xs text-neutral-600">{localDateTime(c.updated_at)}</p></Link>)}</section></main>;
}
