export type Filters={q:string;genres:string[];languages:string[];status:string[];kind:string[];availability:string[];sort:"title"|"reverse";page:number};
export type WorkCard={work_id:string;title:string;kind:string;cover_id:string|null;has_release:boolean;has_schedule:boolean;first_episode:string};
export type Episode={episode_id:string;work_id:string;title:string;aliases:string[];kind:string;season:string|null;episode:string;episode_title:string;synopsis:string;genres:string[];audio_languages:string[];subtitle_languages:string[];series_status:string;availability:string;starts_at:string|null;cover_id:string|null;preview_id:string|null};
export type Discovery={total:number;items:WorkCard[];episodes:Episode[];facets:{genres:string[];languages:string[];statuses:string[];kinds:string[];availability:string[]}};
export const emptyFilters:Filters={q:"",genres:[],languages:[],status:[],kind:[],availability:[],sort:"title",page:1};
export const filterKeys=["genres","languages","status","kind","availability"] as const;
export type FilterKey=typeof filterKeys[number];
export function parseFilters(p:URLSearchParams):Filters{
 const list=(k:FilterKey)=>[...new Set(p.getAll(k).map(s=>s.trim()).filter(s=>s&&s.length<=100))].slice(0,20);
 return {q:(p.get("q")??"").slice(0,200),genres:list("genres"),languages:list("languages"),status:list("status").filter(s=>["ongoing","completed","unknown"].includes(s)),kind:list("kind").filter(s=>["series","film","special"].includes(s)),availability:list("availability").filter(s=>["released","coming_soon","unreleased","unavailable"].includes(s)),sort:p.get("sort")==="reverse"?"reverse":"title",page:Math.min(10000,Math.max(1,Math.floor(Number(p.get("page"))||1)))};
}
export function filterParams(f:Filters){const p=new URLSearchParams();if(f.q)p.set("q",f.q);for(const k of filterKeys)for(const v of f[k])p.append(k,v);if(f.sort!=="title")p.set("sort",f.sort);if(f.page!==1)p.set("page",String(f.page));return p.toString();}
export const rpcFilters=(f:Filters,work:string|null=null)=>({p_q:f.q,p_genres:f.genres,p_languages:f.languages,p_status:f.status,p_kind:f.kind,p_availability:f.availability,p_sort:f.sort,p_page:f.page,p_work:work});
export const availabilityLabel:Record<string,string>={released:"Released",coming_soon:"Coming soon",unreleased:"Not released",unavailable:"Unavailable"};
export const facetLabel:Record<string,string>={ongoing:"Ongoing",completed:"Completed",unknown:"Not specified",series:"Series",film:"Film",special:"Special",...availabilityLabel};
export const filterLabel:Record<FilterKey,string>={genres:"Genre",languages:"Language",status:"Series status",kind:"Type",availability:"Availability"};
