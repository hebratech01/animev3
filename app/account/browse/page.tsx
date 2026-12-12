import Link from "next/link";
import {redirect} from "next/navigation";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
export const dynamic="force-dynamic";
type Episode={id:string;work_id:string;title:string;kind:string;season:string|null;episode:string;episode_title:string;synopsis:string};
export default async function Browse(){const a=await getCurrentAccount();if(!a||a.role!=="subscriber")redirect("/account");const client=await createClient(true);const {data,error}=await client.rpc("anime_released_catalog");if(error)throw new Error("Unable to load available anime");const rows=(data??[]) as Episode[];const works=[...new Set(rows.map(r=>r.work_id))];return <main className="account-frame space-y-4"><Link href="/account" className="text-sm underline">Back to account</Link><h1 className="text-xl font-semibold">Browse</h1>{!rows.length&&<p className="text-sm">No anime is currently available.</p>}{works.map(id=>{const items=rows.filter(r=>r.work_id===id);return <section className="management-card space-y-2" key={id}><h2 className="font-semibold">{items[0].title}</h2>{items.map(e=><article className="border-t pt-2 text-sm" key={e.id}><h3 className="font-medium">{e.season?e.season+" · ":""}{e.episode} · {e.episode_title}</h3><p className="whitespace-pre-wrap break-words">{e.synopsis}</p></article>)}</section>})}</main>;}
