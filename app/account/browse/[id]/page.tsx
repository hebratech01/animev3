import Link from "next/link";
import {supportLink} from "@/lib/anime/support";
import {notFound,redirect} from "next/navigation";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
import {rpcFilters,emptyFilters,parseFilters,filterParams,availabilityLabel,facetLabel,type Discovery} from "@/lib/anime/discovery";
import {localDateTime} from "@/lib/anime/negotiation";
import {SaveTitle} from "../../watchlist/personal-buttons";
import {type Personal,positionLabel} from "@/lib/anime/continuity";
import {Cover,PromotionalClip,EpisodeJump} from "../discovery-assets";
export const dynamic="force-dynamic";
export default async function TitlePage({params,searchParams}:{params:Promise<{id:string}>;searchParams:Promise<{back?:string}>}){
 const a=await getCurrentAccount();if(a?.role!=="subscriber")redirect("/account");
 const {id}=await params;if(!/^[0-9a-f-]{36}$/i.test(id))notFound();
 const {back}=await searchParams;const query=filterParams(parseFilters(new URLSearchParams(typeof back==="string"?back:"")));
 const client=await createClient(true);const {data,error}=await client.rpc("anime_discovery",rpcFilters(emptyFilters,id));if(error)throw new Error("Unable to load anime");
 const subscription=await client.rpc("anime_subscription_status");
 if(subscription.error)throw new Error("Unable to verify subscription state");
 const paid=subscription.data as {active:boolean;plan:unknown;payment_enabled:boolean};
 const playback=await client.rpc("anime_playback_states",{p_work:id});if(playback.error)throw new Error("Unable to verify playback availability");const states=(playback.data??{}) as Record<string,string>;
 const personal=await client.rpc("anime_personal_anime",{p_work:id});if(personal.error)throw new Error("Unable to load saved state");const own=personal.data as Personal;const saved=own.saved.find(w=>w.work_id===id);
 const n=data as Discovery;if(!n.episodes.length)notFound();const first=n.episodes[0];const cover=n.episodes.find(e=>e.cover_id)?.cover_id??null;
 return <main className="anime-browse space-y-4"><Link className="text-sm underline" href={"/account/browse"+(query?"?"+query:"")+"#work-"+id}>Back to Browse</Link>
 <section className="anime-title-head"><Cover id={cover} title={first.title}/><div className="space-y-2"><h1 className="text-2xl font-semibold break-words">{first.title}</h1><p className="text-sm">{facetLabel[first.kind]??first.kind}{first.series_status!=="unknown"?" · "+(facetLabel[first.series_status]??first.series_status):""}</p>{first.aliases.length>0&&<p className="text-sm">Also known as: {first.aliases.join(", ")}</p>}{first.genres.length>0&&<p className="text-sm">{first.genres.join(" · ")}</p>}<SaveTitle key={saved?.revision??0} id={id} saved={saved?.saved??false} revision={saved?.revision??0}/></div></section>
 <section className="space-y-3"><h2 className="font-semibold">Episodes</h2><EpisodeJump episodes={n.episodes.map(e=>({episode_id:e.episode_id,season:e.season,episode:e.episode}))}/>
 {n.episodes.map(e=><article key={e.episode_id} id={"episode-"+e.episode_id} className="management-card space-y-3 scroll-mt-3"><div className="anime-episode-head"><Cover key={e.cover_id??"none"} id={e.cover_id} title={e.episode_title} wide/><div className="min-w-0 space-y-1"><h3 className="font-semibold break-words">{e.season?e.season+" · ":""}{e.episode} · {e.episode_title}</h3><p className="text-sm font-medium">{availabilityLabel[e.availability]??"Unavailable"}</p>{e.starts_at&&<p className="text-sm">{localDateTime(e.starts_at)} PHT</p>}</div></div><p className="text-sm whitespace-pre-wrap break-words">{e.synopsis}</p>{e.audio_languages.length>0&&<p className="text-sm">Audio: {e.audio_languages.join(", ")}</p>}{e.subtitle_languages.length>0&&<p className="text-sm">Subtitles: {e.subtitle_languages.join(", ")}</p>}{e.availability==="released"&&(states[e.episode_id]==="available"?<Link className="primary-button inline-flex" href={"/account/watch/"+e.episode_id}>{own.progress.find(p=>p.episode_id===e.episode_id&&p.resume)? "Resume at "+positionLabel(own.progress.find(p=>p.episode_id===e.episode_id&&p.resume)!.position_ms):"Watch episode"}</Link>:states[e.episode_id]==="subscription_required"&&paid.plan&&paid.payment_enabled?<Link className="secondary-button inline-flex" href="/account/subscriptions">Subscribe to watch</Link>:<p className="text-sm">Playback is currently unavailable.</p>)}{e.preview_id&&<PromotionalClip id={e.preview_id}/>}<Link className="text-sm underline" href={supportLink("episode",e.episode_id)}>Report an issue</Link></article>)}</section></main>;
}
