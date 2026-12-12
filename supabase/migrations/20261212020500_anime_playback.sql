-- FR-AN09/CMD23/I09. Classroom playback explicitly disabled until authorized configuration.
do $$ begin if loxada_link.identity() is distinct from 'anime-v3-classroom' then raise exception 'Wrong department';end if;end $$;
create table loxada_anime.playback_control(
 singleton boolean primary key default true check(singleton),classroom_enabled boolean not null default false,authorization_reference text,
 check(not classroom_enabled or length(btrim(coalesce(authorization_reference,'')))>0)
);
insert into loxada_anime.playback_control(singleton) values(true);
create table loxada_anime.playback_profile(
 id uuid primary key default gen_random_uuid(),version_id uuid not null references loxada_anime.catalog_version(id),
 video_asset_id uuid not null references loxada_anime.media_asset(id),duration_seconds integer not null check(duration_seconds>0),
 captions jsonb not null,findings text not null,approved_by uuid not null references loxada_anime.account(id),
 operation_key uuid not null unique,revision bigint generated always as identity,created_at timestamptz not null default clock_timestamp()
);
create index anime_playback_profile_version on loxada_anime.playback_profile(version_id,revision desc);
alter table loxada_anime.playback_control enable row level security;
alter table loxada_anime.playback_profile enable row level security;
revoke all on loxada_anime.playback_control,loxada_anime.playback_profile from public,anon,authenticated;
create function public.anime_playback_profile(p_version uuid,p_video uuid,p_duration integer,p_captions jsonb,p_findings text,p_key uuid,p_expected bigint) returns uuid
language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;v loxada_anime.catalog_version%rowtype;p loxada_anime.playback_profile%rowtype;x jsonb;n bigint;rid uuid;
begin
 a:=loxada_link.require_operator();select * into strict v from loxada_anime.catalog_version where id=p_version;
 perform 1 from loxada_anime.catalog_episode where id=v.episode_id for update;
 if p_key is null or p_expected is null or p_duration is null or p_duration<=0 or length(coalesce(btrim(p_findings),'')) not between 1 and 4000 or jsonb_typeof(p_captions) is distinct from 'array' then raise exception 'Actual playback inspection, duration and track mapping required' using errcode='22023';end if;
 if jsonb_array_length(p_captions)>24 then raise exception 'Too many caption mappings' using errcode='22023';end if;
 if not loxada_anime.catalog_assets_intact(v.delivery_id) or not exists(select 1 from loxada_anime.media_asset m where m.id=p_video and m.delivery_id=v.delivery_id and m.kind='video' and m.observed_mime in ('video/mp4','video/webm') and m.verified_at is not null) then raise exception 'Exact accepted playable video required' using errcode='22023';end if;
 for x in select value from jsonb_array_elements(p_captions) loop
  if jsonb_typeof(x) is distinct from 'object' or not(x ?& array['id','language','label']) or x-array['id','language','label']<>'{}'::jsonb or coalesce(x->>'id','')!~'^[0-9a-fA-F-]{36}$' or coalesce(x->>'language','')!~'^[A-Za-z]{2,8}(-[A-Za-z0-9]{1,8})*$' or length(coalesce(btrim(x->>'label'),'')) not between 1 and 120 or not exists(select 1 from loxada_anime.media_asset m where m.id=(x->>'id')::uuid and m.delivery_id=v.delivery_id and m.kind='subtitle' and m.observed_mime='text/vtt' and m.verified_at is not null) then raise exception 'Caption must map exact accepted WebVTT and verified language' using errcode='22023';end if;
 end loop;
 if (select count(distinct value->>'id') from jsonb_array_elements(p_captions))<>jsonb_array_length(p_captions) then raise exception 'Duplicate caption mapping' using errcode='22023';end if;
 select * into p from loxada_anime.playback_profile where operation_key=p_key;
 if found then if (p.version_id,p.video_asset_id,p.duration_seconds,p.captions,p.findings) is distinct from (v.id,p_video,p_duration,p_captions,btrim(p_findings)) then raise exception 'Changed playback inspection' using errcode='22023';end if;return p.id;end if;
 select coalesce(max(revision),0) into n from loxada_anime.playback_profile where version_id=v.id;
 if n<>p_expected then raise exception 'Playback profile changed' using errcode='40001';end if;
 insert into loxada_anime.playback_profile(version_id,video_asset_id,duration_seconds,captions,findings,approved_by,operation_key) values(v.id,p_video,p_duration,p_captions,btrim(p_findings),a,p_key) returning id into rid;return rid;
end $$;
create function public.anime_playback_admin() returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
begin
 perform loxada_link.require_operator();
 return jsonb_build_object('enabled',(select classroom_enabled from loxada_anime.playback_control),'profiles',coalesce((select jsonb_object_agg(v.id::text,jsonb_build_object('revision',p.revision,'video',p.video_asset_id,'duration',p.duration_seconds,'captions',p.captions,'findings',p.findings)) from loxada_anime.catalog_version v join lateral(select * from loxada_anime.playback_profile q where q.version_id=v.id order by revision desc limit 1) p on true),'{}'::jsonb));
end $$;
-- Rights and readiness precede subscription lock. A profile is not a release decision.
create function loxada_anime.playback_decision(p_actor uuid,p_episode uuid,p_at timestamptz) returns jsonb language plpgsql stable set search_path=pg_catalog as $$
declare r loxada_anime.catalog_release%rowtype;v loxada_anime.catalog_version%rowtype;p loxada_anime.playback_profile%rowtype;paid loxada_anime.subscription_period%rowtype;right_end timestamptz;expiry timestamptz;state text;title text;work_title text;work uuid;
begin
 if not exists(select 1 from loxada_anime.account where id=p_actor and active and role='subscriber') then return jsonb_build_object('state','not_authorized');end if;
 state:=loxada_anime.catalog_release_state(p_episode,p_at);
 if state<>'released' then return jsonb_build_object('state',case state when 'scheduled' then 'coming_soon' when 'unreleased' then 'unreleased' else 'unavailable' end);end if;
 select * into strict r from loxada_anime.catalog_release where episode_id=p_episode order by revision desc limit 1;
 select * into strict v from loxada_anime.catalog_version where id=r.version_id;
 select * into p from loxada_anime.playback_profile where version_id=v.id order by revision desc limit 1;
 if p.id is null or not exists(select 1 from loxada_anime.media_asset m where m.id=p.video_asset_id and m.delivery_id=v.delivery_id and m.kind='video' and m.verified_at is not null) then return jsonb_build_object('state','unavailable');end if;
 if not exists(select 1 from loxada_anime.playback_control where singleton and classroom_enabled) then return jsonb_build_object('state','unavailable');end if;
 select * into paid from loxada_anime.subscription_period where subscriber_id=p_actor and starts_at<=p_at and ends_at>p_at order by ends_at desc limit 1;
 if paid.id is null then return jsonb_build_object('state','subscription_required');end if;
 -- Longest currently effective overlapping grant; expiry bounded to current paid period and rights cutoff.
 select max(g.valid_until::timestamp at time zone 'Asia/Manila') into right_end from loxada_anime.catalog_right g where g.version_id=v.id and g.territory='PH' and (p_at at time zone 'Asia/Manila')::date>=g.valid_from and (p_at at time zone 'Asia/Manila')::date<g.valid_until and not exists(select 1 from loxada_anime.catalog_right_revocation z where z.right_id=g.id);
 if right_end is null then return jsonb_build_object('state','unavailable');end if;
 expiry:=least(paid.ends_at,right_end,p_at+interval '60 seconds');
 select e.work_id,coalesce((select q.title from loxada_anime.catalog_work_revision q where q.work_id=w.id order by revision desc limit 1),w.canonical_title),coalesce((select q.episode_title from loxada_anime.catalog_display_revision q where q.version_id=v.id order by revision desc limit 1),v.metadata->>'episode_title') into work,work_title,title from loxada_anime.catalog_episode e join loxada_anime.catalog_work w on w.id=e.work_id where e.id=p_episode;
 return jsonb_build_object('state','available','episode_id',p_episode,'version_id',v.id,'work_id',work,'title',title,'work_title',work_title,'duration_seconds',p.duration_seconds,'video_id',p.video_asset_id,'captions',p.captions,'expires_at',expiry);
end $$;
create function public.anime_playback_manifest(p_episode uuid) returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare a uuid;
begin
 select id into a from loxada_anime.account where auth_id=loxada_enrollment.subject() and active and role='subscriber';
 if a is null then raise exception 'Not authorized' using errcode='42501';end if;
 return loxada_anime.playback_decision(a,p_episode,statement_timestamp());
end $$;
-- No new subscriber storage SELECT policy: only privileged edge signer can issue bounded master URL.
create function public.anime_playback_asset(p_episode uuid,p_version uuid,p_asset uuid) returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare d jsonb; m loxada_anime.media_asset%rowtype;seconds integer;
begin
 d:=public.anime_playback_manifest(p_episode);
 if d->>'state'<>'available' then return jsonb_build_object('state',d->>'state');end if;
 if d->>'version_id' is distinct from p_version::text or not (d->>'video_id'=p_asset::text or exists(select 1 from jsonb_array_elements(d->'captions') x where x->>'id'=p_asset::text)) then return jsonb_build_object('state','unavailable');end if;
 select * into m from loxada_anime.media_asset where id=p_asset and kind in ('video','subtitle') and verified_at is not null;
 if not found then return jsonb_build_object('state','unavailable');end if;
 seconds:=floor(extract(epoch from ((d->>'expires_at')::timestamptz-clock_timestamp())))::integer;
 if seconds<2 then return jsonb_build_object('state','unavailable');end if;
 return jsonb_build_object('state','available','path',m.object_path,'mime',m.observed_mime,'ttl',least(60,seconds),'expires_at',d->>'expires_at');
end $$;
revoke all on function loxada_anime.playback_decision(uuid,uuid,timestamptz),public.anime_playback_profile(uuid,uuid,integer,jsonb,text,uuid,bigint),public.anime_playback_admin(),public.anime_playback_manifest(uuid),public.anime_playback_asset(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function public.anime_playback_profile(uuid,uuid,integer,jsonb,text,uuid,bigint),public.anime_playback_admin(),public.anime_playback_manifest(uuid),public.anime_playback_asset(uuid,uuid,uuid) to authenticated;
