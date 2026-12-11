"use server";
import {redirect} from "next/navigation";
import {revalidatePath} from "next/cache";
import {createClient} from "@/lib/supabase/server";
import {getCurrentAccount} from "@/lib/auth/account";
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export type DeliveryState={error?:string};
const message=(error:{code?:string;message:string})=>["22023","42501","40001"].includes(error.code??"")?error.message:"Unable to confirm action. Reopen the delivery and retry.";
export async function deliveryAction(_prev:DeliveryState,form:FormData):Promise<DeliveryState>{
 const a=await getCurrentAccount();if(!a||!["administrator","licensor","production_contractor"].includes(a.role))return {error:"Not authorized."};
 const commitment=String(form.get("commitment")??""),delivery=String(form.get("delivery")??""),key=String(form.get("key")??""),kind=String(form.get("kind")??"");
 if(!uuid.test(commitment)||!uuid.test(key))return {error:"Invalid delivery reference."};
 const client=await createClient(true);
 let error:{code?:string;message:string}|null;
 if(kind==="begin"&&a.role!=="administrator")({error}=await client.rpc("anime_begin_delivery",{p_commitment:commitment,p_line:Number(form.get("line")),p_key:key}));
 else if(uuid.test(delivery)&&a.role!=="administrator"&&(kind==="save"||kind==="submit")){
  const metadata=Object.fromEntries(["episode_title","synopsis","track_manifest","delivery_notes"].map(k=>[k,String(form.get(k)??"").trim()]));
  if(kind==="save")({error}=await client.rpc("anime_save_delivery_draft",{p_delivery:delivery,p_metadata:metadata}));
  else ({error}=await client.rpc("anime_submit_delivery",{p_delivery:delivery,p_key:key,p_metadata:metadata}));
 }else if(uuid.test(delivery)&&a.role==="administrator"&&kind==="inspect")({error}=await client.rpc("anime_inspect_delivery",{p_delivery:delivery,p_key:key,p_decision:String(form.get("decision")??""),p_findings:String(form.get("findings")??"").trim()}));
 else return {error:"Invalid action."};
 if(error)return {error:message(error)};
 revalidatePath("/account/deliveries/"+commitment);
 redirect("/account/deliveries/"+commitment);
}
export async function stageUpload(input:{delivery:string;key:string;kind:string;label:string;mime:string;bytes:number}):Promise<{path:string;token:string}|{error:string}>{
 const a=await getCurrentAccount();if(!a||!["licensor","production_contractor"].includes(a.role))return {error:"Not authorized."};
 if(!uuid.test(input.delivery)||!uuid.test(input.key)||!Number.isSafeInteger(input.bytes))return {error:"Invalid asset."};
 const client=await createClient(true);
 const {data,error}=await client.rpc("anime_stage_asset",{p_delivery:input.delivery,p_key:input.key,p_kind:input.kind,p_label:input.label,p_mime:input.mime,p_bytes:input.bytes});
 if(error||!data?.path)return {error:error?message(error):"Could not reserve file."};
 const signed=await client.storage.from("anime-supply").createSignedUploadUrl(data.path,{upsert:false});
 if(signed.error||!signed.data)return {error:"Unable to authorize upload. Refresh to check the reserved file."};
 return {path:data.path,token:signed.data.token};
}
export async function previewAsset(path:string):Promise<{url:string}|{error:string}>{
 const a=await getCurrentAccount();if(!a||!["administrator","licensor","production_contractor"].includes(a.role))return {error:"Not authorized."};
 if(!/^[0-9a-f-]{36}\/[0-9a-f-]{36}\.(mp4|webm|jpg|png|webp|mp3|m4a|ogg|wav|vtt)$/i.test(path))return {error:"Invalid asset."};
 const client=await createClient(true);
 const {data,error}=await client.storage.from("anime-supply").createSignedUrl(path,300);
 if(error||!data)return {error:"Preview unavailable. Check that the file was uploaded and you have access."};
 return {url:data.signedUrl};
}
