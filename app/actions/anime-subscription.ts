"use server";
import {redirect} from "next/navigation";
import {revalidatePath} from "next/cache";
import {createClient} from "@/lib/supabase/server";
import {getCurrentAccount} from "@/lib/auth/account";
export type State={error?:string};
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export async function subscriptionAction(_state:State,form:FormData):Promise<State>{
 const account=await getCurrentAccount();
 if(!account||!["administrator","subscriber"].includes(account.role))return {error:"Not authorized."};
 const str=(k:string)=>String(form.get(k)??"").trim(),kind=str("kind"),key=str("key"),version=str("version"),bill=str("bill");
 const client=await createClient(true);
 let error:{code?:string;message:string}|null;
 if(account.role==="administrator"&&kind==="draft"&&uuid.test(key)){
  const price=str("price");
  if(!/^\d{1,10}(\.\d{1,2})?$/.test(price))return {error:"Enter an exact positive PHP amount with at most two decimal places."};
  const [whole,fraction=""]=price.split("."),minor=Number(whole)*100+Number(fraction.padEnd(2,"0"));
  const start=str("start")+":00+08:00",end=str("end")?str("end")+":00+08:00":null;
  if(!Number.isSafeInteger(minor)||minor<=0||!Number.isFinite(Date.parse(start))||(end&&!Number.isFinite(Date.parse(end))))return {error:"Complete the price and effective window."};
  ({error}=await client.rpc("anime_plan_draft",{p_name:str("name"),p_minor:minor,p_benefits:str("benefits"),p_terms:str("terms"),p_start:start,p_end:end,p_key:key}));
 }else if(account.role==="administrator"&&kind==="publish"&&uuid.test(version)&&uuid.test(key)&&str("attest")==="yes")({error}=await client.rpc("anime_plan_publish",{p_version:version,p_evidence:str("evidence"),p_key:key}));
 else if(account.role==="administrator"&&kind==="recover"&&uuid.test(bill))({error}=await client.rpc("anime_subscription_recover",{p_bill:bill}));
 else if(account.role==="subscriber"&&kind==="accept"&&uuid.test(version)&&uuid.test(key)&&str("attest")==="yes")({error}=await client.rpc("anime_subscription_accept",{p_version:version,p_amount:Number(str("amount")),p_key:key}));
 else if(account.role==="subscriber"&&kind==="pay"&&uuid.test(bill)&&str("attest")==="yes")({error}=await client.rpc("anime_subscription_classroom_pay",{p_bill:bill,p_confirm:true}));
 else if(account.role==="subscriber"&&kind==="cancel"&&uuid.test(bill))({error}=await client.rpc("anime_subscription_cancel",{p_bill:bill}));
 else return {error:"Complete the required fields and confirmations."};
 if(error)return {error:error.code==="40001"?"Plan changed. Reopen Subscription and review the current terms.":["22023","42501","55000","23505"].includes(error.code??"")?error.message:"Unable to confirm the action. Reopen Subscription to check its status."};
 revalidatePath("/account/subscriptions");revalidatePath("/account/browse");
 redirect("/account/subscriptions");
}
