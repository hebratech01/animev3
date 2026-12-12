import {NextResponse} from "next/server";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
import {getConfig} from "@/lib/supabase/config";
import {uuid} from "@/lib/anime/playback";
export const dynamic="force-dynamic";
const headers={"Cache-Control":"private, no-store","X-Content-Type-Options":"nosniff"};
export async function GET(_req:Request,{params}:{params:Promise<{id:string;version:string;asset:string}>}){
 const a=await getCurrentAccount();if(a?.role!=="subscriber")return new NextResponse(null,{status:403,headers});
 const {id,version,asset}=await params;if(![id,version,asset].every(v=>uuid.test(v)))return new NextResponse(null,{status:404,headers});
 const client=await createClient(true);
 const {data,error}=await client.functions.invoke("anime-playback-sign",{body:{episode:id,version,asset}});
 if(error||!data||typeof data.url!=="string")return new NextResponse(null,{status:403,headers});
 let url:URL;try{url=new URL(data.url);}catch{return new NextResponse(null,{status:503,headers});}
 if(url.origin!==getConfig().url||!url.pathname.startsWith("/storage/v1/object/sign/anime-supply/"))return new NextResponse(null,{status:503,headers});
 if(data.mime==="text/vtt"){
  // Same-origin captions: no unrestricted storage or third-party URL.
  const r=await fetch(url,{cache:"no-store",redirect:"error"}).catch(()=>null);
  if(!r?.ok)return new NextResponse(null,{status:503,headers});
  return new NextResponse(r.body,{status:200,headers:{...headers,"Content-Type":"text/vtt; charset=utf-8"}});
 }
 if(!["video/mp4","video/webm"].includes(data.mime))return new NextResponse(null,{status:403,headers});
 // Native range requests are forwarded by the browser to the short-lived provider URL.
 return NextResponse.redirect(url,{status:307,headers});
}
