export type WatchContext={revision:number;position_ms:number;dismissed:boolean;next_episode:string|null};
export type Saved={work_id:string;saved:boolean;revision:number;title:string;visible:boolean;cover_id:string|null};
export type Progress={episode_id:string;work_id:string;revision:number;position_ms:number;dismissed:boolean;title:string;episode_title:string;updated_at:string;state:string;resume:boolean|null};
export type History={session_id:string;episode_id:string;work_id:string;title:string;episode_title:string;last_at:string;qualified:boolean};
export type Personal={saved:Saved[];progress:Progress[];history:History[]};
export type Begun={session:string;revision:number;position_ms:number;duration_ms:number};
export type Sample={revision:number;position_ms:number;observed:boolean;covered_ms:number;qualified:boolean};
export function positionLabel(ms:number){const n=Math.max(0,Math.floor(ms/1000));return Math.floor(n/60)+":"+String(n%60).padStart(2,"0");}
export async function watchCommand<T>(body:Record<string,unknown>):Promise<T>{
 const request={...body,key:body.key??crypto.randomUUID()};
 let response:Response|undefined;
 for(let i=0;i<2;i++){
  try{response=await fetch("/account/watchlist/command",{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify(request),cache:"no-store"});break;}catch{if(i===1)throw new Error("Connection interrupted. Reopen to verify the saved state.");}
 }
 if(!response)throw new Error("Unable to confirm action.");
 const data=await response.json();if(!response.ok)throw new Error(data.error??"Unable to confirm action.");return data as T;
}
