export type Caption={id:string;language:string;label:string};
export type Playback={state:string;episode_id?:string;version_id?:string;work_id?:string;title?:string;work_title?:string;duration_seconds?:number;video_id?:string;captions?:Caption[];expires_at?:string};
export const playbackMessages:Record<string,string>={coming_soon:"This episode is coming soon.",unreleased:"This episode is not released.",unavailable:"This episode is currently unavailable to watch.",subscription_required:"An active subscription is required for this released episode.",not_authorized:"Sign in with your Subscriber account."};
export const mediaPath=(episode:string,version:string,asset:string)=>"/account/watch/"+episode+"/media/"+version+"/"+asset;
export const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
