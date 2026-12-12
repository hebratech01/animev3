import Link from "next/link";
import {redirect} from "next/navigation";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
import {type Personal,positionLabel} from "@/lib/anime/continuity";
import {localDateTime} from "@/lib/anime/negotiation";
import {Cover} from "../browse/discovery-assets";
import {SaveTitle,Dismiss} from "./personal-buttons";
export const dynamic="force-dynamic";
export default async function Watchlist({searchParams}:{searchParams:Promise<{view?:string}>}){
 const a=await getCurrentAccount();if(a?.role!=="subscriber")redirect("/account");const v=(await searchParams).view;const view=v==="history"||v==="continue"?v:"saved";
 const client=await createClient(true);const {data,error}=await client.rpc("anime_personal_anime",{p_work:null});if(error||!data)throw new Error("Unable to load personal anime");const n=data as Personal;
 const progress=n.progress.filter(p=>!p.dismissed&&p.position_ms>0);
 return <main className="anime-browse space-y-4"><Link href="/account" className="text-sm underline">Back to account</Link><h1 className="text-xl font-semibold">Watchlist</h1>
 <nav className="flex flex-wrap gap-2" aria-label="Personal viewing">{[["saved","Saved"],["continue","Continue watching"],["history","History"]].map(([k,label])=><Link key={k} href={"/account/watchlist?view="+k} aria-current={view===k?"page":undefined} className={view===k?"primary-button":"secondary-button"}>{label}</Link>)}</nav>
 {view==="saved"?<section className="space-y-3">{!n.saved.length&&<p className="text-sm">No saved titles. <Link className="underline" href="/account/browse">Browse anime</Link></p>}{n.saved.map(w=><article key={w.work_id} className="management-card flex items-start gap-3"><div className="w-20 shrink-0"><Cover id={w.cover_id} title={w.title}/></div><div className="min-w-0 space-y-2">{w.visible?<Link className="font-semibold break-words underline" href={"/account/browse/"+w.work_id}>{w.title}</Link>:<p>{w.title}</p>}<SaveTitle key={w.revision} id={w.work_id} saved={w.saved} revision={w.revision}/></div></article>)}</section>:view==="continue"?<section className="space-y-3">{!progress.length&&<p className="text-sm">Nothing to continue watching.</p>}{progress.map(p=><article className="management-card space-y-2" key={p.episode_id}><h2 className="font-medium break-words">{p.title} · {p.episode_title}</h2><p className="text-sm">Saved position {positionLabel(p.position_ms)}</p>{p.resume?<Link className="primary-button inline-flex" href={"/account/watch/"+p.episode_id}>Resume</Link>:p.state==="available"?<Link className="secondary-button inline-flex" href={"/account/watch/"+p.episode_id}>Open episode</Link>:<p className="text-sm">Not currently available to watch.</p>}<Dismiss key={p.revision} id={p.episode_id} revision={p.revision}/></article>)}</section>:<section className="space-y-3">{!n.history.length&&<p className="text-sm">No viewing history.</p>}{n.history.map(h=><article className="management-card space-y-1" key={h.session_id}><h2 className="font-medium break-words">{h.title} · {h.episode_title}</h2><p className="text-sm">{localDateTime(h.last_at)}</p>{h.title!=="Unavailable title"&&<Link className="text-sm underline" href={"/account/browse/"+h.work_id+"#episode-"+h.episode_id}>Open episode details</Link>}</article>)}</section>}</main>;
}
