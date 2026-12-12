import {NextRequest,NextResponse} from "next/server";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
import {uuid} from "@/lib/anime/playback";
export const dynamic="force-dynamic";
const headers={"Cache-Control":"private, no-store"};
const reply=(body:unknown,status=200)=>NextResponse.json(body,{status,headers});
const id=(v:unknown):v is string=>typeof v==="string"&&uuid.test(v);
const integer=(v:unknown):v is number=>typeof v==="number"&&Number.isSafeInteger(v)&&v>=0;
export async function POST(req:NextRequest){
 if(req.headers.get("origin")!==req.nextUrl.origin)return reply({error:"Invalid request origin."},403);
 const a=await getCurrentAccount();if(a?.role!=="subscriber")return reply({error:"Not authorized."},403);
 let d:Record<string,unknown>;try{d=await req.json();}catch{return reply({error:"Invalid request."},400);}
 if(!d||!id(d.key)||!integer(d.expected))return reply({error:"Invalid operation."},400);
 const client=await createClient(true);
 let result;
 if(d.kind==="save"&&id(d.work)&&typeof d.saved==="boolean")result=await client.rpc("anime_watchlist_set",{p_work:d.work,p_saved:d.saved,p_expected:d.expected,p_key:d.key});
 else if(d.kind==="dismiss"&&id(d.episode))result=await client.rpc("anime_watch_dismiss",{p_episode:d.episode,p_expected:d.expected,p_key:d.key});
 else if(d.kind==="begin"&&id(d.episode)&&id(d.version)&&id(d.asset)&&id(d.writer)&&typeof d.restart==="boolean")result=await client.rpc("anime_watch_begin",{p_episode:d.episode,p_version:d.version,p_asset:d.asset,p_writer:d.writer,p_restart:d.restart,p_expected:d.expected,p_key:d.key});
 else if(d.kind==="sample"&&id(d.session)&&id(d.writer)&&integer(d.position)&&integer(d.active_ms)&&typeof d.rate==="number"&&Number.isFinite(d.rate))result=await client.rpc("anime_watch_sample",{p_session:d.session,p_writer:d.writer,p_expected:d.expected,p_position:d.position,p_active_ms:d.active_ms,p_rate:d.rate,p_key:d.key});
 else return reply({error:"Invalid operation."},400);
 if(result.error){const c=result.error.code;return reply({error:c==="40001"?"Viewing state changed in another session. Reopen the episode to sync.":c==="55000"?"Playback is currently unavailable.":c==="42501"?"Not authorized.":c==="22023"?result.error.message:"Unable to confirm action. Reopen to check its status."},c==="40001"?409:c==="42501"?403:400);}
 return reply(result.data);
}
