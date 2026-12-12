import Link from "next/link";
import {redirect} from "next/navigation";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
import {parseFilters,rpcFilters,type Discovery} from "@/lib/anime/discovery";
import BrowseClient from "./browse-client";
export const dynamic="force-dynamic";
export default async function Browse({searchParams}:{searchParams:Promise<Record<string,string|string[]|undefined>>}){
 const account=await getCurrentAccount();if(account?.role!=="subscriber")redirect("/account");
 const params=new URLSearchParams();
 for(const [k,v] of Object.entries(await searchParams))for(const x of Array.isArray(v)?v:v?[v]:[])params.append(k,x);
 const filters=parseFilters(params);
 const client=await createClient(true);const {data,error}=await client.rpc("anime_discovery",rpcFilters(filters));
 return <main className="anime-browse space-y-4"><Link href="/account" className="text-sm underline">Back to account</Link><h1 className="text-2xl font-semibold">Browse</h1><BrowseClient initial={filters} initialData={error?null:data as Discovery}/></main>;
}
