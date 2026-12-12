"use server";
import {redirect} from "next/navigation";
import {revalidatePath} from "next/cache";
import {createClient} from "@/lib/supabase/server";
import {getCurrentAccount} from "@/lib/auth/account";
import {uuid} from "@/lib/anime/playback";
export type PaymentState={error?:string};
export async function supplierPayment(_prev:PaymentState,form:FormData):Promise<PaymentState>{
 const a=await getCurrentAccount();if(a?.role!=="administrator")return {error:"Not authorized."};
 const k=String(form.get("kind")??""),id=String(form.get("id")??""),key=String(form.get("key")??"");
 if(!uuid.test(id)||!uuid.test(key))return {error:"Invalid operation."};
 const client=await createClient(true);
 const r=k==="request"?await client.rpc("anime_supplier_settlement_request",{p_obligation:id,p_key:key}):k==="confirm"&&form.get("confirm")==="yes"?await client.rpc("anime_supplier_settlement_confirm",{p_settlement:id,p_confirm:true}):null;
 if(!r)return {error:"Explicit confirmation is required."};
 if(r.error)return {error:["22023","55000","42501","23505"].includes(r.error.code??"")?r.error.message:"Unable to confirm action. Reopen the payment record."};
 revalidatePath("/account/payments");redirect("/account/payments");
}
