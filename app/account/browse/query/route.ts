import {NextRequest,NextResponse} from "next/server";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
import {parseFilters,rpcFilters} from "@/lib/anime/discovery";
export const dynamic="force-dynamic";
const headers={"Cache-Control":"private, no-store"};
export async function GET(req:NextRequest){
 const a=await getCurrentAccount();if(a?.role!=="subscriber")return NextResponse.json({error:"Not authorized"},{status:403,headers});
 const client=await createClient(true);const {data,error}=await client.rpc("anime_discovery",rpcFilters(parseFilters(req.nextUrl.searchParams)));
 return error?NextResponse.json({error:"Unable to load anime"},{status:503,headers}):NextResponse.json(data,{headers});
}
