"use server";
import {redirect} from "next/navigation";
import {revalidatePath} from "next/cache";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
import {uuid} from "@/lib/anime/playback";
export type SupportState={error?:string};
export async function supportAction(_state:SupportState,form:FormData):Promise<SupportState>{
 const actor=await getCurrentAccount();if(!actor)return {error:"Sign in to continue."};
 const str=(k:string)=>String(form.get(k)??"").trim();
 const kind=str("kind"),caseId=str("case"),key=str("key"),proposal=str("proposal"),context=str("context");
 const client=await createClient(true);let result;let target=caseId;
 if(kind==="open"&&uuid.test(key)&&(!context||uuid.test(context))){
  result=await client.rpc("anime_support_open",{p_kind:str("context_kind"),p_context:context||null,p_subject:str("subject"),p_message:str("message"),p_key:key});
  if(!result.error)target=result.data?.id;
 }else if(kind==="change"&&uuid.test(caseId)&&uuid.test(key)){
  result=await client.rpc("anime_support_change",{p_case:caseId,p_action:str("action"),p_message:str("message"),p_expected:Number(str("expected")),p_key:key,p_root:str("root")||null});
 }else if(actor.role==="administrator"&&uuid.test(caseId)){
  if(kind==="recover"&&uuid.test(key))result=await client.rpc("anime_case_recover",{p_case:caseId,p_expected:Number(str("expected")),p_key:key});
  else if(kind==="propose"&&uuid.test(key)&&uuid.test(str("money")))result=await client.rpc("anime_refund_propose",{p_case:caseId,p_money:str("money"),p_policy:str("policy"),p_reason:str("message"),p_expected:Number(str("expected")),p_key:key});
  else if(kind==="assess"&&uuid.test(proposal)&&uuid.test(str("delegation")))result=await client.rpc("anime_refund_assess",{p_proposal:proposal,p_delegation:str("delegation"),p_findings:str("message")});
  else if(kind==="request"&&uuid.test(proposal))result=await client.rpc("anime_refund_request",{p_proposal:proposal});
  else if(kind==="withdraw"&&uuid.test(proposal))result=await client.rpc("anime_refund_withdraw",{p_proposal:proposal,p_reason:str("message")});
  else if(kind==="execute"&&uuid.test(proposal))result=await client.rpc("anime_refund_execute",{p_proposal:proposal});
  else if(kind==="confirm"&&uuid.test(str("execution"))&&str("attest")==="yes")result=await client.rpc("anime_refund_confirm",{p_execution:str("execution"),p_confirm:true});
 }
 if(!result)return {error:"Complete the required fields."};
 if(result.error){const code=result.error.code;return {error:code==="40001"?"Case or evidence changed. Reopen the case before continuing.":code==="42501"?"This action is not authorized.":code==="P0001"&&result.error.message==="peer capability unavailable"?"Headquarters refund coordination is not enabled. Keep the case open.":["22023","55000","23505"].includes(code??"")?result.error.message:"Unable to confirm the action. Reopen the case and check its status."};}
 revalidatePath("/account/support");revalidatePath("/account/subscriptions");redirect(uuid.test(target)?"/account/support/"+target:"/account/support");
}
