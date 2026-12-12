"use server";
import {redirect} from "next/navigation";
import {revalidatePath} from "next/cache";
import {createClient} from "@/lib/supabase/server";
import {getCurrentAccount} from "@/lib/auth/account";
export type CatalogState={error?:string};
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export async function catalogAction(_prev:CatalogState,form:FormData):Promise<CatalogState>{
 const a=await getCurrentAccount();if(!a||a.role!=="administrator")return {error:"Not authorized."};
 const str=(k:string)=>String(form.get(k)??"").trim();
 const key=str("key"),kind=str("kind"),version=str("version");
 if(!uuid.test(key))return {error:"Invalid operation."};
 const client=await createClient(true);
 let error:{code?:string;message:string}|null;
 if(kind==="work")({error}=await client.rpc("anime_catalog_work",{p_key:key,p_reference:str("reference"),p_title:str("title"),p_kind:str("work_kind")}));
 else if(kind==="correct_work"&&uuid.test(str("work")))({error}=await client.rpc("anime_catalog_correct_work",{p_work:str("work"),p_title:str("title"),p_aliases:str("aliases").split("\n").map(v=>v.trim()).filter(Boolean),p_creator:str("creator"),p_evidence:str("evidence"),p_key:key,p_expected:Number(str("expected"))}));
 else if(kind==="correct_display"&&uuid.test(version))({error}=await client.rpc("anime_catalog_correct_display",{p_version:version,p_title:str("title"),p_synopsis:str("synopsis"),p_evidence:str("evidence"),p_key:key,p_expected:Number(str("expected"))}));
 else if(kind==="playback"&&uuid.test(version)&&uuid.test(str("video"))&&str("attest")==="yes"){
 const captions=Array.from(form.entries()).filter(([k,v])=>k.startsWith("caption:")&&String(v).trim()).map(([k,v])=>({id:k.slice(8),language:String(v).trim(),label:str("label:"+k.slice(8))}));
 ({error}=await client.rpc("anime_playback_profile",{p_version:version,p_video:str("video"),p_duration:Number(str("duration")),p_captions:captions,p_findings:str("findings"),p_key:key,p_expected:Number(str("expected"))}));
 }
 else if(kind==="discovery"&&uuid.test(version)&&uuid.test(str("right"))&&str("attest")==="yes"){
 const list=(k:string)=>[...new Set(str(k).split("\n").map(v=>v.trim()).filter(Boolean))];
 ({error}=await client.rpc("anime_discovery_approve",{p_version:version,p_right:str("right"),p_genres:list("genres"),p_audio:list("audio"),p_subtitles:list("subtitles"),p_status:str("status"),p_cover:str("cover")||null,p_preview:str("preview")||null,p_visible:str("visibility")==="visible",p_evidence:str("evidence"),p_key:key,p_expected:Number(str("expected"))}));
 }
 else if(kind==="map"&&uuid.test(str("delivery"))&&uuid.test(str("work")))({error}=await client.rpc("anime_catalog_map",{p_delivery:str("delivery"),p_work:str("work"),p_season_order:str("season_order")?Number(str("season_order")):null,p_season_label:str("season_label"),p_episode_order:Number(str("episode_order")),p_episode_label:str("episode_label"),p_evidence:str("evidence"),p_key:key}));
 else if(kind==="right"&&uuid.test(version)&&uuid.test(str("source"))&&str("attest")==="yes")({error}=await client.rpc("anime_catalog_right",{p_version:version,p_source_version:str("source"),p_evidence:str("evidence"),p_key:key}));
 else if(kind==="revoke"&&uuid.test(str("right")))({error}=await client.rpc("anime_catalog_revoke",{p_right:str("right"),p_reason:str("reason"),p_key:key}));
 else if(kind==="readiness"&&uuid.test(version)&&["yes","no"].includes(str("ready"))&& (str("ready")==="no"||str("attest")==="yes"))({error}=await client.rpc("anime_catalog_readiness",{p_version:version,p_ready:str("ready")==="yes",p_findings:str("findings"),p_key:key}));
 else if((kind==="schedule"||kind==="withdraw")&&uuid.test(version)){
  const start=kind==="withdraw"||str("start")==="now"?null:str("start")+":00+08:00";
  if(start!==null&&!Number.isFinite(Date.parse(start)))return {error:"Choose an actual release date and time."};
  ({error}=await client.rpc("anime_catalog_release",{p_version:version,p_start:start,p_withdraw:kind==="withdraw",p_reason:str("reason"),p_key:key,p_expected:Number(str("expected"))}));
 }else return {error:"Complete the required fields and confirmations."};
 if(error)return {error:["22023","42501","40001","23505"].includes(error.code??"")?error.message:"Unable to confirm action. Reopen the catalog and retry."};
 revalidatePath("/account/anime");revalidatePath("/account/browse");
 redirect("/account/anime");
}
