"use server";
import {redirect} from "next/navigation";
import {revalidatePath} from "next/cache";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
export type AcquisitionState={error?:string};
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export async function acquisitionAction(_prev:AcquisitionState,form:FormData):Promise<AcquisitionState>{
 const account=await getCurrentAccount();
 if(!account||account.role!=="administrator")return {error:"You are not authorized."};
 const inquiry=String(form.get("inquiry")??""),key=String(form.get("key")??""),kind=String(form.get("kind")??""),intent=String(form.get("intent")??"");
 const quote=Number(form.get("quote")),line=Number(form.get("line"));
 if(!uuid.test(inquiry)||!uuid.test(key))return {error:"Invalid request."};
 const client=await createClient(true);
 let error:{code?:string;message:string}|null;
 if(kind==="review"&&Number.isSafeInteger(quote)&&quote>0&&Number.isSafeInteger(line)&&line>0){
  const decision=String(form.get("decision")??""),evidence=String(form.get("evidence")??"").trim(),findings=String(form.get("findings")??"").trim();
  if(!["verified","rejected"].includes(decision)||!evidence||!findings)return {error:"Record the actual evidence and your findings."};
  ({error}=await client.rpc("anime_review_rights",{p_inquiry:inquiry,p_quote:quote,p_line:line,p_key:key,p_decision:decision,p_evidence:evidence,p_findings:findings}));
 }else if(kind==="prepare"&&Number.isSafeInteger(quote)&&quote>0)({error}=await client.rpc("anime_prepare_acquisition",{p_inquiry:inquiry,p_quote:quote,p_key:key}));
 else if(uuid.test(intent)&&kind==="send")({error}=await client.rpc("anime_send_acquisition",{p_intent:intent}));
 else if(uuid.test(intent)&&kind==="cancel")({error}=await client.rpc("anime_cancel_acquisition",{p_intent:intent}));
 else if(uuid.test(intent)&&(kind==="bind"||kind==="never_bound"))({error}=await client.rpc("anime_resolve_acquisition",{p_intent:intent,p_bind:kind==="bind"}));
 else return {error:"Invalid action."};
 if(error){
  if(error.code==="40001")return {error:"Terms or rights changed. Review the latest evidence."};
  if(["22023","55000","42501"].includes(error.code??""))return {error:error.message};
  return {error:"Unable to confirm the action. Retry or reopen this request to check its status."};
 }
 revalidatePath("/account/requests");
 revalidatePath("/account/requests/"+inquiry);
 redirect("/account/requests/"+inquiry);
}
