import {NextResponse} from "next/server";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
export const dynamic="force-dynamic";
const headers={"Cache-Control":"private, no-store"};
export async function GET(_req:Request,{params}:{params:Promise<{id:string}>}){
 const a=await getCurrentAccount();if(a?.role!=="subscriber")return new NextResponse(null,{status:403,headers});
 const {id}=await params;if(!/^[0-9a-f-]{36}$/i.test(id))return new NextResponse(null,{status:404,headers});
 const client=await createClient(true);const {data:path,error}=await client.rpc("anime_discovery_asset",{p_asset:id});
 if(error||typeof path!=="string")return new NextResponse(null,{status:404,headers});
 const signed=await client.storage.from("anime-supply").createSignedUrl(path,60);
 if(signed.error||!signed.data)return new NextResponse(null,{status:404,headers});
 return NextResponse.redirect(signed.data.signedUrl,{status:307,headers});
}
