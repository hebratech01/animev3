import Link from "next/link";
import {notFound,redirect} from "next/navigation";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
import {uuid,playbackMessages,type Playback} from "@/lib/anime/playback";
import Player from "./player";
export const dynamic="force-dynamic";
export default async function Watch({params}:{params:Promise<{id:string}>}){
 const a=await getCurrentAccount();if(a?.role!=="subscriber")redirect("/account");
 const {id}=await params;if(!uuid.test(id))notFound();
 const client=await createClient(true);const {data,error}=await client.rpc("anime_playback_manifest",{p_episode:id});if(error)throw new Error("Unable to verify playback");
 const m=data as Playback;
 return <main className="anime-browse space-y-4"><Link href={m.work_id?"/account/browse/"+m.work_id+"#episode-"+id:"/account/browse"} className="text-sm underline">Back to anime</Link>
 {m.state==="available"?<><h1 className="text-xl font-semibold break-words">{m.work_title}</h1><p className="text-sm break-words">{m.title}</p><Player initial={m}/></>:<section className="management-card space-y-3"><h1 className="font-semibold">Playback</h1><p>{playbackMessages[m.state]??"Playback unavailable."}</p>{m.state==="subscription_required"&&<Link href="/account/subscriptions" className="secondary-button inline-flex">Subscription</Link>}</section>}</main>;
}
