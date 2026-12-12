import Link from "next/link";
import {notFound,redirect} from "next/navigation";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
import {rpcFilters,emptyFilters,parseFilters,filterParams,availabilityLabel,facetLabel,type Discovery} from "@/lib/anime/discovery";
import {localDateTime} from "@/lib/anime/negotiation";
import {Cover,PromotionalClip} from "../discovery-assets";
export const dynamic="force-dynamic";
export default async function TitlePage({params,searchParams}:{params:Promise<{id:string}>;searchParams:Promise<{back?:string}>}){
 const a=await getCurrentAccount();if(a?.role!=="subscriber")redirect("/account");
 const {id}=await params;if(!/^[0-9a-f-]{36}$/i.test(id))notFound();
 const {back}=await searchParams;const query=filterParams(parseFilters(new URLSearchParams(typeof back==="string"?back:"")));
 const client=await createClient(true);const {data,error}=await client.rpc("anime_discovery",rpcFilters(emptyFilters,id));if(error)throw new Error("Unable to load anime");
 const n=data as Discovery;if(!n.episodes.length)notFound();const first=n.episodes[0];const cover=n.episodes.find(e=>e.cover_id)?.cover_id??null;
 return <main className="anime-browse space-y-4"><Link className="text-sm underline" href={"/account/browse"+(query?"?"+query:"")+"#work-"+id}>Back to Browse</Link>
 <section className="anime-title-head"><Cover id={cover} title={first.title}/><div className="space-y-2"><h1 className="text-2xl font-semibold break-words">{first.title}</h1><p className="text-sm">{facetLabel[first.kind]??first.kind}{first.series_status!=="unknown"?" · "+(facetLabel[first.series_status]??first.series_status):""}</p>{first.aliases.length>0&&<p className="text-sm">Also known as: {first.aliases.join(", ")}</p>}{first.genres.length>0&&<p className="text-sm">{first.genres.join(" · ")}</p>}</div></section>
 <section className="space-y-3"><h2 className="font-semibold">Episodes</h2><label className="block"><span className="field-label">Jump to episode</span></label><nav className="flex flex-wrap gap-2" aria-label="Jump to episode">{n.episodes.map(e=><a key={e.episode_id} className="anime-chip" href={"#episode-"+e.episode_id}>{e.season?e.season+" · ":""}{e.episode}</a>)}</nav>
 {n.episodes.map(e=><article key={e.episode_id} id={"episode-"+e.episode_id} className="management-card space-y-3 scroll-mt-3"><div className="anime-episode-head"><Cover key={e.cover_id??"none"} id={e.cover_id} title={e.episode_title} wide/><div className="min-w-0 space-y-1"><h3 className="font-semibold break-words">{e.season?e.season+" · ":""}{e.episode} · {e.episode_title}</h3><p className="text-sm font-medium">{availabilityLabel[e.availability]??"Unavailable"}</p>{e.starts_at&&<p className="text-sm">{localDateTime(e.starts_at)} PHT</p>}</div></div><p className="text-sm whitespace-pre-wrap break-words">{e.synopsis}</p>{e.audio_languages.length>0&&<p className="text-sm">Audio: {e.audio_languages.join(", ")}</p>}{e.subtitle_languages.length>0&&<p className="text-sm">Subtitles: {e.subtitle_languages.join(", ")}</p>}{e.availability==="released"&&<p className="text-sm">Playback access is not yet available.</p>}{e.preview_id&&<PromotionalClip id={e.preview_id}/>}</article>)}</section></main>;
}
