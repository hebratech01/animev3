import {NextResponse} from "next/server";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
import {uuid} from "@/lib/anime/playback";
export const dynamic="force-dynamic";
const headers={"Cache-Control":"private, no-store"};
export async function GET(_req:Request,{params}:{params:Promise<{id:string}>}){
 const a=await getCurrentAccount();if(a?.role!=="subscriber")return NextResponse.json({state:"not_authorized"},{status:403,headers});
 const {id}=await params;if(!uuid.test(id))return NextResponse.json({state:"unavailable"},{status:404,headers});
 const client=await createClient(true);const {data,error}=await client.rpc("anime_playback_manifest",{p_episode:id});
 return error?NextResponse.json({state:"unavailable"},{status:503,headers}):NextResponse.json(data,{headers});
}
