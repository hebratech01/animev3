import {createClient} from "npm:@supabase/supabase-js@2.118.0";
const expected="https://apbffzvkvwgsttykjeea.supabase.co";
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const headers={"Content-Type":"application/json","Cache-Control":"private, no-store"};
const reply=(status:number,body:unknown)=>new Response(JSON.stringify(body),{status,headers});
function key(name:string,legacy:string){try{const raw=Deno.env.get(name);if(raw){const k=JSON.parse(raw)?.default;if(typeof k==="string"&&k)return k;}}catch{/* no secret output */}return Deno.env.get(legacy)??"";}
Deno.serve(async req=>{
 if(req.method!=="POST")return reply(405,{error:"Method not allowed"});
 try{
  if(Deno.env.get("SUPABASE_URL")!==expected)return reply(503,{error:"Playback unavailable"});
  const auth=req.headers.get("Authorization")??"";
  if(!/^Bearer [^\s]+$/.test(auth))return reply(401,{error:"Not authorized"});
  const userKey=key("SUPABASE_PUBLISHABLE_KEYS","SUPABASE_ANON_KEY"),secret=key("SUPABASE_SECRET_KEYS","SUPABASE_SERVICE_ROLE_KEY");
  if(!userKey||!secret)return reply(503,{error:"Playback unavailable"});
  const token=auth.slice(7),user=createClient(expected,userKey,{auth:{persistSession:false,autoRefreshToken:false},global:{headers:{Authorization:auth}}});
  const verified=await user.auth.getUser(token);
  if(verified.error||!verified.data.user)return reply(401,{error:"Not authorized"});
  const input=await req.json();
  if(!input||!["episode","version","asset"].every(k=>typeof input[k]==="string"&&uuid.test(input[k])))return reply(400,{error:"Invalid media reference"});
  const result=await user.rpc("anime_playback_asset",{p_episode:input.episode,p_version:input.version,p_asset:input.asset});
  const d=result.data;
  if(result.error||d?.state!=="available")return reply(403,{error:"Playback unavailable"});
  if(typeof d.path!=="string"||!/^[-0-9a-f]{36}\/[-0-9a-f]{36}\.(mp4|webm|vtt)$/i.test(d.path)||!["video/mp4","video/webm","text/vtt"].includes(d.mime))return reply(403,{error:"Playback unavailable"});
  const ttl=Math.min(60,Number(d.ttl),Math.floor((Date.parse(d.expires_at)-Date.now())/1000)-2);
  if(!Number.isInteger(ttl)||ttl<2)return reply(403,{error:"Playback unavailable"});
  const service=createClient(expected,secret,{auth:{persistSession:false,autoRefreshToken:false}});
  const signed=await service.storage.from("anime-supply").createSignedUrl(d.path,ttl);
  if(signed.error||!signed.data?.signedUrl)return reply(503,{error:"Playback unavailable"});
  return reply(200,{url:signed.data.signedUrl,mime:d.mime});
 }catch{return reply(503,{error:"Playback unavailable"});}
});