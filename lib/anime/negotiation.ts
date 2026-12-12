export type EpisodeLine={
 work:string;season:string;episode:string;version:string;rights_holder:string;rights_evidence:string;territory:"PH";
 rights_from:string;rights_until:string;distribution:string;preview:string;restrictions:string;deliverables:string;audio:string;subtitles:string;delivery_due:string;amount_minor:number
};
export type Quote={currency:"PHP";method:"fixed_fee"|"per_accepted_episode";valid_until:string;payment_terms:string;payment_schedule?:{trigger:"each_accepted"|"all_accepted";advance_by_line:number[]};lines:EpisodeLine[]};
export type NegotiationEvent={event_no:number;actor_role:string;actor:string;kind:"offer"|"agree"|"decline"|"withdraw"|"message";quote_no:number|null;payload:Quote|{text?:string;reason?:string};created_at:string};
export type Negotiation={inquiry:{id:string;subject:string;requested_scope:string;supplier_role:string;supplier:string};state_no:number;status:string;events:NegotiationEvent[]};
export const money=(minor:number)=>new Intl.NumberFormat("en-PH",{style:"currency",currency:"PHP"}).format(minor/100);
export const localDateTime=(s:string)=>new Intl.DateTimeFormat("en-PH",{dateStyle:"medium",timeStyle:"short",timeZone:"Asia/Manila"}).format(new Date(s));
export const stateLabel:Record<string,string>={open:"Awaiting proposal",offer:"Terms proposed",expired:"Proposal expired",terms_agreed:"Preliminary terms agreed",decline:"Declined",withdraw:"Withdrawn"};
export const lineFields:{key:Exclude<keyof EpisodeLine,"territory"|"amount_minor">;label:string;type?:"date";wide?:boolean}[]=[
 {key:"work",label:"Work / anime title"},{key:"season",label:"Season / collection"},{key:"episode",label:"Exact episode / special"},{key:"version",label:"Media version"},
 {key:"rights_holder",label:"Rights holder"},{key:"rights_evidence",label:"Claimed rights evidence / reference",wide:true},
 {key:"rights_from",label:"Rights start (inclusive)",type:"date"},{key:"rights_until",label:"Rights end (exclusive)",type:"date"},
 {key:"distribution",label:"Proposed distribution and permitted use",wide:true},{key:"preview",label:"Permitted preview / promotion"},
 {key:"restrictions",label:"Restrictions and exclusions",wide:true},{key:"deliverables",label:"Finished media, cover and supporting assets",wide:true},
 {key:"audio",label:"Required audio tracks"},{key:"subtitles",label:"Required subtitles / captions"},{key:"delivery_due",label:"Delivery due",type:"date"}
];
