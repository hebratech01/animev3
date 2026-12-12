"use client";
import {useActionState,useState,useRef} from "react";
import {useRouter} from "next/navigation";
import {createClient} from "@supabase/supabase-js";
import {getConfig} from "@/lib/supabase/config";
import {deliveryAction,stageUpload,previewAsset,type DeliveryState} from "@/app/actions/anime-delivery";
export type Asset={id:string;kind:string;label:string;path:string;expected_bytes:number;expected_mime:string;operation_key:string;uploaded:boolean};
export type Metadata={episode_title?:string;synopsis?:string;track_manifest?:string;delivery_notes?:string};
type Base={commitment:string;operationKey:string;delivery?:string};
function Hidden({commitment,operationKey,delivery}:Base){const [key]=useState(operationKey);return <><input type="hidden" name="commitment" value={commitment}/><input type="hidden" name="key" value={key}/><input type="hidden" name="delivery" value={delivery??""}/></>;}
export function BeginForm(props:Base&{line:number;label:string}){
 const [state,action,pending]=useActionState(deliveryAction,{} as DeliveryState);
 return <form action={action} className="space-y-1"><Hidden {...props}/><input type="hidden" name="kind" value="begin"/><input type="hidden" name="line" value={props.line}/><button className="primary-button" disabled={pending}>{pending?"Opening…":props.label}</button>{state.error&&<p role="alert" className="text-sm text-red-700">{state.error}</p>}</form>;
}
export function DraftForm(props:Base&{metadata:Metadata;ready:boolean}){
 const [state,action,pending]=useActionState(deliveryAction,{} as DeliveryState);
 const [meta,setMeta]=useState<Metadata>(props.metadata);
 const fields:[keyof Metadata,string][]=[["episode_title","Episode title"],["synopsis","Episode synopsis"],["track_manifest","Actual audio and subtitle manifest (embedded / separate, language and mapping)"],["delivery_notes","Delivery notes and supporting evidence references"]];
 return <form action={action} className="space-y-3"><Hidden {...props}/>{fields.map(([key,label])=><div key={key}><label className="field-label" htmlFor={props.delivery+"-"+key}>{label}</label>{key==="episode_title"?<input id={props.delivery+"-"+key} name={key} className="field" maxLength={4000} value={meta[key]??""} onChange={e=>setMeta(o=>({...o,[key]:e.target.value}))}/>:<textarea id={props.delivery+"-"+key} name={key} className="field" maxLength={4000} rows={3} value={meta[key]??""} onChange={e=>setMeta(o=>({...o,[key]:e.target.value}))}/>}</div>)}
 <div className="flex flex-wrap gap-2"><button className="secondary-button" name="kind" value="save" disabled={pending}>Save draft</button><button className="primary-button" name="kind" value="submit" disabled={pending||!props.ready||fields.some(([key])=>!meta[key]?.trim())}>{pending?"Saving…":"Submit episode for inspection"}</button></div>{state.error&&<p role="alert" className="text-sm text-red-700">{state.error}</p>}</form>;
}
const mimes:Record<string,string>={mp4:"video/mp4",webm:"video/webm",jpg:"image/jpeg",jpeg:"image/jpeg",png:"image/png",webp:"image/webp",mp3:"audio/mpeg",m4a:"audio/mp4",ogg:"audio/ogg",wav:"audio/wav",vtt:"text/vtt"};
const accept:Record<string,string>={video:".mp4,.webm",preview:".mp4,.webm",thumbnail:".jpg,.jpeg,.png,.webp",audio:".mp3,.m4a,.ogg,.wav",subtitle:".vtt"};
export function UploadForm({delivery,asset,existing}:{delivery:string;asset?:Asset;existing:Asset[]}){
 const router=useRouter();
 const [kind,setKind]=useState(asset?.kind??(!existing.some(a=>a.kind==="video")?"video":!existing.some(a=>a.kind==="thumbnail")?"thumbnail":"audio"));
 const [label,setLabel]=useState(asset?.label??"");
 const [file,setFile]=useState<File|null>(null);
 const [busy,setBusy]=useState(false);const [status,setStatus]=useState("");const [error,setError]=useState("");
 const key=useRef<string|null>(asset?.operation_key??null);
 const input=useRef<HTMLInputElement>(null);
 async function upload(){
  if(!file||!label.trim())return;
  const mime=mimes[file.name.split(".").pop()?.toLowerCase()??""]??file.type;
  if(file.size>52428800||file.size===0){setError("Choose a nonempty file up to 50 MiB.");return;}
  if(asset&&(asset.expected_bytes!==file.size||asset.expected_mime!==mime)){setError("Select the same file type and size as the reserved asset.");return;}
  setBusy(true);setError("");setStatus("Authorizing upload…");
  try{
   key.current??=crypto.randomUUID();
   const signed=await stageUpload({delivery,key:key.current,kind,label:label.trim(),mime,bytes:file.size});
   if("error" in signed)throw Error(signed.error);
   setStatus("Uploading file…");
   const {url,key:publishable}=getConfig();
   const client=createClient(url,publishable,{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}});
   const result=await client.storage.from("anime-supply").uploadToSignedUrl(signed.path,signed.token,file,{contentType:mime,upsert:false});
   if(result.error)throw Error("Upload did not confirm. Refresh to check whether it arrived, then retry the reserved file.");
   setStatus("Upload complete. Submit the episode when all assets are ready.");setFile(null);if(input.current)input.current.value="";router.refresh();
  }catch(e){setError(e instanceof Error?e.message:"Upload failed.");setStatus("");router.refresh();}finally{setBusy(false);}
 }
 const kinds=["video","thumbnail","audio","subtitle","preview"].filter(k=>asset?k===asset.kind:!["video","thumbnail"].includes(k)||!existing.some(a=>a.kind===k));
 return <div className="space-y-2 rounded-lg border p-3">
 {!asset&&<><label className="field-label" htmlFor={"asset-kind-"+delivery}>Asset type</label><select id={"asset-kind-"+delivery} className="field" value={kind} disabled={busy} onChange={e=>{setKind(e.target.value);setFile(null);if(input.current)input.current.value="";key.current=null;}}>{kinds.map(k=><option key={k} value={k}>{k==="subtitle"?"Subtitle / caption":k==="preview"?"Authorized promotional clip":k}</option>)}</select><label className="field-label" htmlFor={"asset-label-"+delivery}>Asset label (e.g. master or language)</label><input id={"asset-label-"+delivery} className="field" value={label} maxLength={120} disabled={busy} onChange={e=>{setLabel(e.target.value);key.current=null;}}/></>}
 <label className="field-label" htmlFor={"file-"+(asset?.id??delivery)}>{asset?"Retry reserved file":"Select file"}</label><input ref={input} id={"file-"+(asset?.id??delivery)} className="field" type="file" accept={accept[kind]} disabled={busy} onChange={e=>setFile(e.target.files?.[0]??null)}/>
 <button type="button" className="secondary-button" disabled={busy||!file||!label.trim()} onClick={upload}>{busy?"Working…":asset?"Retry upload":"Upload asset"}</button>{status&&<p role="status" className="text-sm">{status}</p>}{error&&<p role="alert" className="text-sm text-red-700">{error}</p>}
 </div>;
}
export function Preview({asset}:{asset:Asset}){
 const [url,setUrl]=useState("");const [error,setError]=useState("");const [busy,setBusy]=useState(false);
 async function load(){setBusy(true);setError("");try{const r=await previewAsset(asset.path);if("error" in r)setError(r.error);else setUrl(r.url);}catch{setError("Preview unavailable.");}finally{setBusy(false);}}
 return <div className="space-y-2"><button type="button" className="secondary-button" disabled={busy} onClick={load}>{busy?"Loading…":url?"Refresh preview":"Open private preview"}</button>{error&&<p role="alert" className="text-sm text-red-700">{error}</p>}{url&&((asset.kind==="video"||asset.kind==="preview")?<video controls preload="metadata" className="w-full rounded bg-black" src={url}/>:asset.kind==="audio"?<audio controls preload="metadata" className="w-full" src={url}/>:asset.kind==="thumbnail"?<img className="max-h-64 max-w-full object-contain rounded" src={url} alt={asset.label}/>:<a className="underline text-sm" href={url} target="_blank" rel="noreferrer">Open subtitle file</a>)}</div>;
}
export function InspectionForm(props:Base){
 const [state,action,pending]=useActionState(deliveryAction,{} as DeliveryState);const [decision,setDecision]=useState("");const [findings,setFindings]=useState("");
 return <form action={action} className="space-y-3"><Hidden {...props}/><input type="hidden" name="kind" value="inspect"/><label className="field-label" htmlFor={"decision-"+props.delivery}>Inspection decision</label><select id={"decision-"+props.delivery} className="field" name="decision" value={decision} required onChange={e=>setDecision(e.target.value)}><option value="">Select decision</option><option value="accepted">Accept exact episode revision</option><option value="correction_required">Request correction</option></select><label className="field-label" htmlFor={"findings-"+props.delivery}>Actual media, mapping, track, thumbnail, rights and quality findings</label><textarea id={"findings-"+props.delivery} className="field" name="findings" value={findings} onChange={e=>setFindings(e.target.value)} rows={4} required maxLength={4000}/><button className="primary-button" disabled={pending||!decision||!findings.trim()}>{pending?"Recording…":"Record inspection"}</button>{state.error&&<p role="alert" className="text-sm text-red-700">{state.error}</p>}</form>;
}

export function ReuseForm(props:Base&{source:string;label:string}){
 const [state,action,pending]=useActionState(deliveryAction,{} as DeliveryState);
 return <form action={action} className="space-y-1"><Hidden {...props}/><input type="hidden" name="kind" value="reuse"/><input type="hidden" name="source" value={props.source}/><button className="secondary-button" disabled={pending}>{pending?"Reusing…":"Reuse "+props.label}</button>{state.error&&<p role="alert" className="text-sm text-red-700">{state.error}</p>}</form>;
}
