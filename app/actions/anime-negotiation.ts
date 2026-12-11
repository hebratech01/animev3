"use server";
import {redirect} from "next/navigation";
import {revalidatePath} from "next/cache";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
export type NegotiationState={error?:string};
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export async function negotiate(_previous:NegotiationState,form:FormData):Promise<NegotiationState>{
 const a=await getCurrentAccount();
 if(!a||!["administrator","licensor","production_contractor"].includes(a.role))return {error:"You are not authorized."};
 const inquiry=String(form.get("inquiry")??""),key=String(form.get("key")??""),kind=String(form.get("kind")??""),expected=String(form.get("expected")??"");
 if(!uuid.test(inquiry)||!uuid.test(key)||!["offer","agree","decline","withdraw","message"].includes(kind)||!/^\d+$/.test(expected)||!Number.isSafeInteger(Number(expected)))return {error:"Invalid request. Reopen this negotiation."};
 let payload:unknown;
 try{
  if(kind==="offer"){const raw=String(form.get("payload")??"");if(raw.length>1000000)throw Error();payload=JSON.parse(raw);}
  else if(kind==="message")payload={text:String(form.get("text")??"").trim()};
  else {const reason=String(form.get("reason")??"").trim();payload=reason?{reason}:{};}
 }catch{return {error:"Check the quotation fields."};}
 const client=await createClient(true);
 const {error}=await client.rpc("anime_negotiate",{p_inquiry:inquiry,p_key:key,p_expected:Number(expected),p_kind:kind,p_payload:payload});
 if(error){
  if(error.code==="40001")return {error:"Terms changed. Review the latest revision before continuing."};
  if(error.code==="22023"||error.code==="22007"||error.code==="22008"||error.code==="22003")return {error:error.message};
  if(error.code==="42501")return {error:"This action is not available to your account."};
  return {error:"Unable to confirm the action. Retry with the same details or reopen the request to check its status."};
 }
 revalidatePath("/account/requests");
 revalidatePath("/account/requests/"+inquiry);
 redirect("/account/requests/"+inquiry);
}
