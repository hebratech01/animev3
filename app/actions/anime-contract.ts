"use server";
import {redirect} from "next/navigation";
import {revalidatePath} from "next/cache";
import {createClient} from "@/lib/supabase/server";
import {getCurrentAccount} from "@/lib/auth/account";
import {uuid} from "@/lib/anime/playback";
export type ContractState={error?:string};
export async function contractAction(_previous:ContractState,form:FormData):Promise<ContractState>{
 const a=await getCurrentAccount();if(!a||!["administrator","licensor","production_contractor"].includes(a.role))return {error:"Not authorized."};
 const str=(k:string)=>String(form.get(k)??"").trim(),kind=str("kind"),id=str("commitment"),key=str("key"),termination=str("termination");
 if(!uuid.test(id)||!uuid.test(key))return {error:"Invalid operation."};
 const client=await createClient(true);let r;
 if(kind==="propose")r=await client.rpc("anime_termination_propose",{p_commitment:id,p_reason:str("reason"),p_key:key});
 else if(kind==="respond"&&uuid.test(termination)&&/^[0-9a-f]{64}$/.test(str("hash")))r=await client.rpc("anime_termination_respond",{p_termination:termination,p_hash:str("hash"),p_action:str("action")});
 else if(a.role==="administrator"&&kind==="request"&&uuid.test(termination))r=await client.rpc("anime_termination_request",{p_termination:termination});
 else if(a.role==="administrator"&&kind==="complete")r=await client.rpc("anime_contract_complete",{p_commitment:id,p_kind:str("completion"),p_findings:str("reason"),p_key:key});
 if(!r)return {error:"Invalid action."};
 if(r.error)return {error:r.error.message==="peer capability unavailable"?"Headquarters termination coordination is not enabled. The original agreement remains binding.":["22023","55000","42501","40001"].includes(r.error.code??"")?r.error.message:"Unable to confirm the action. Reopen the agreement."};
 revalidatePath("/account/contracts/"+id);revalidatePath("/account/payments");redirect("/account/contracts/"+id);
}
