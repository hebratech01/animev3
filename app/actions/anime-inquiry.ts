"use server";
import {redirect} from "next/navigation";
import {revalidatePath} from "next/cache";
import {createClient} from "@/lib/supabase/server";
import {getCurrentAccount} from "@/lib/auth/account";

export type InquiryState={error?:string};
export async function openInquiry(_previous:InquiryState,form:FormData):Promise<InquiryState>{
 const a=await getCurrentAccount();
 if(!a||a.role!=="administrator")return {error:"You are not authorized to send requests."};
 const supplier=String(form.get("supplier")??"");
 const key=String(form.get("key")??"");
 const subject=String(form.get("subject")??"").trim();
 const scope=String(form.get("scope")??"").trim();
 if(!supplier||!key||!subject||subject.length>160||!scope||scope.length>6000)return {error:"Choose a supplier and enter the requested anime and scope."};
 const client=await createClient(true);
 const {error}=await client.rpc("anime_open_inquiry",{p_supplier:supplier,p_key:key,p_subject:subject,p_scope:scope});
 if(error)return {error:"Unable to send the request. Your details are retained; retry or check the existing requests."};
 revalidatePath("/account/requests");
 redirect("/account/requests?sent=1");
}
