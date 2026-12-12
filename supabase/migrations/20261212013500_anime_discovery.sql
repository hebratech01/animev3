do $$ begin if loxada_link.identity() is distinct from 'anime-v3-classroom' then raise exception 'Wrong department';end if;end $$;
-- Promotional clips are separately delivered and accepted; never use episode master as preview.
alter table loxada_anime.media_asset drop constraint media_asset_kind_check;
alter table loxada_anime.media_asset add constraint media_asset_kind_check check(kind in ('video','thumbnail','audio','subtitle','preview'));
create or replace function public.anime_stage_asset(p_delivery uuid,p_key uuid,p_kind text,p_label text,p_mime text,p_bytes bigint) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare a loxada_anime.account%rowtype;d loxada_anime.media_delivery%rowtype;m loxada_anime.media_asset%rowtype;rid uuid:=gen_random_uuid();path text;
begin
 a:=loxada_anime.media_actor();
 select * into d from loxada_anime.media_delivery where id=p_delivery for update;
 if not found or d.supplier_id<>a.id or a.role not in ('licensor','production_contractor') then raise exception 'Not authorized' using errcode='42501';end if;
 perform loxada_anime.media_scope(d.commitment_id);
 if d.state<>'draft' then raise exception 'Delivery is not editable' using errcode='22023';end if;
 if p_key is null or length(coalesce(btrim(p_label),'')) not between 1 and 120 or p_bytes is null or p_bytes not between 1 and 52428800 or not coalesce(case p_kind when 'video' then p_mime in ('video/mp4','video/webm') when 'preview' then p_mime in ('video/mp4','video/webm') when 'thumbnail' then p_mime in ('image/jpeg','image/png','image/webp') when 'audio' then p_mime in ('audio/mpeg','audio/mp4','audio/ogg','audio/wav') when 'subtitle' then p_mime='text/vtt' else false end,false) then raise exception 'Unsupported file type or size' using errcode='22023';end if;
 select * into m from loxada_anime.media_asset where delivery_id=d.id and operation_key=p_key;
 if found then
  if (m.kind,m.label,m.expected_mime,m.expected_bytes) is distinct from (p_kind,btrim(p_label),p_mime,p_bytes) then raise exception 'Changed file operation' using errcode='22023';end if;
  return jsonb_build_object('id',m.id,'path',m.object_path);
 end if;
 if (select count(*) from loxada_anime.media_asset where delivery_id=d.id)>=24 then raise exception 'Delivery asset limit reached' using errcode='22023';end if;
 path:=d.id::text||'/'||rid::text||case p_mime when 'video/mp4' then '.mp4' when 'video/webm' then '.webm' when 'image/jpeg' then '.jpg' when 'image/png' then '.png' when 'image/webp' then '.webp' when 'audio/mpeg' then '.mp3' when 'audio/mp4' then '.m4a' when 'audio/ogg' then '.ogg' when 'audio/wav' then '.wav' else '.vtt' end;
 insert into loxada_anime.media_asset(id,delivery_id,operation_key,kind,label,object_path,expected_mime,expected_bytes) values(rid,d.id,p_key,p_kind,btrim(p_label),path,p_mime,p_bytes);
 return jsonb_build_object('id',rid,'path',path);
end $$;

revoke all on function public.anime_stage_asset(uuid,uuid,text,text,text,bigint) from public,anon,authenticated;
grant execute on function public.anime_stage_asset(uuid,uuid,text,text,text,bigint) to authenticated;
create table loxada_anime.discovery_revision(
 id uuid primary key default gen_random_uuid(),version_id uuid not null references loxada_anime.catalog_version(id),
 right_id uuid not null references loxada_anime.catalog_right(id),genres text[] not null,audio_languages text[] not null,subtitle_languages text[] not null,
 series_status text not null check(series_status in ('ongoing','completed','unknown')),
 cover_asset_id uuid references loxada_anime.media_asset(id),preview_asset_id uuid references loxada_anime.media_asset(id),
 visible boolean not null,evidence text not null,actor_id uuid not null references loxada_anime.account(id),
 operation_key uuid not null unique,revision bigint generated always as identity,created_at timestamptz not null default clock_timestamp()
);
alter table loxada_anime.discovery_revision enable row level security;
revoke all on loxada_anime.discovery_revision from public,anon,authenticated;
create index anime_discovery_revision_version on loxada_anime.discovery_revision(version_id,revision desc);
create index anime_catalog_version_episode on loxada_anime.catalog_version(episode_id);
create index anime_catalog_release_episode on loxada_anime.catalog_release(episode_id,revision desc);
create index anime_catalog_right_version on loxada_anime.catalog_right(version_id);
create function public.anime_discovery_approve(p_version uuid,p_right uuid,p_genres text[],p_audio text[],p_subtitles text[],p_status text,p_cover uuid,p_preview uuid,p_visible boolean,p_evidence text,p_key uuid,p_expected bigint) returns uuid
language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;v loxada_anime.catalog_version%rowtype;g loxada_anime.catalog_right%rowtype;old loxada_anime.discovery_revision%rowtype;n bigint;rid uuid;
begin
 a:=loxada_link.require_operator();
 select * into strict v from loxada_anime.catalog_version where id=p_version;
 perform 1 from loxada_anime.catalog_episode where id=v.episode_id for update;
 select * into strict g from loxada_anime.catalog_right where id=p_right and version_id=v.id;
 if p_key is null or p_expected is null or p_visible is null or coalesce(p_status,'') not in ('ongoing','completed','unknown') or length(coalesce(btrim(p_evidence),'')) not between 1 and 4000 or p_genres is null or p_audio is null or p_subtitles is null or cardinality(p_genres)>30 or cardinality(p_audio)>30 or cardinality(p_subtitles)>30 or exists(select 1 from unnest(p_genres||p_audio||p_subtitles) x where length(coalesce(btrim(x),'')) not between 1 and 100) then raise exception 'Verified discovery metadata and permissions required' using errcode='22023';end if;
 select * into old from loxada_anime.discovery_revision where operation_key=p_key;
 if found then if (old.version_id,old.right_id,old.genres,old.audio_languages,old.subtitle_languages,old.series_status,old.cover_asset_id,old.preview_asset_id,old.visible,old.evidence) is distinct from (v.id,g.id,p_genres,p_audio,p_subtitles,p_status,p_cover,p_preview,p_visible,btrim(p_evidence)) then raise exception 'Changed discovery operation' using errcode='22023';end if;return old.id;end if;
 select coalesce(max(revision),0) into n from loxada_anime.discovery_revision where version_id=v.id;
 if n<>p_expected then raise exception 'Discovery metadata changed' using errcode='40001';end if;
 if p_visible and (g.valid_until<=(clock_timestamp() at time zone 'Asia/Manila')::date or exists(select 1 from loxada_anime.catalog_right_revocation where right_id=g.id)) then raise exception 'Promotional rights are no longer valid' using errcode='22023';end if;
 if p_cover is not null and not exists(select 1 from loxada_anime.media_asset m where m.id=p_cover and m.delivery_id=v.delivery_id and m.kind='thumbnail' and m.verified_at is not null) then raise exception 'Cover must be an accepted thumbnail from this exact version' using errcode='22023';end if;
 if p_preview is not null and not exists(select 1 from loxada_anime.media_asset m where m.id=p_preview and m.delivery_id=v.delivery_id and m.kind='preview' and m.verified_at is not null and not exists(select 1 from loxada_anime.media_asset x where x.kind='video' and x.object_id=m.object_id)) then raise exception 'Preview must be a separately accepted promotional clip, not the episode master' using errcode='22023';end if;
 if p_visible and (p_cover is not null or p_preview is not null) and not loxada_anime.catalog_assets_intact(v.delivery_id) then raise exception 'Accepted assets unavailable' using errcode='22023';end if;
 insert into loxada_anime.discovery_revision(version_id,right_id,genres,audio_languages,subtitle_languages,series_status,cover_asset_id,preview_asset_id,visible,evidence,actor_id,operation_key) values(v.id,g.id,p_genres,p_audio,p_subtitles,p_status,p_cover,p_preview,p_visible,btrim(p_evidence),a,p_key) returning id into rid;return rid;
end $$;
-- Metadata permission is explicit, independent of playback and release. Current grant is rechecked.
create function loxada_anime.discovery_rows(p_at timestamptz) returns table(episode_id uuid,work_id uuid,title text,aliases text[],kind text,season text,season_order integer,episode text,episode_order integer,episode_title text,synopsis text,genres text[],audio_languages text[],subtitle_languages text[],series_status text,availability text,starts_at timestamptz,cover_id uuid,preview_id uuid)
language sql stable set search_path=pg_catalog as $$
 select e.id,w.id,coalesce(wr.title,w.canonical_title),coalesce(wr.aliases,array[]::text[]),w.kind,s.label,s.sort_order,e.identity_label,e.sort_order,coalesce(x.episode_title,v.metadata->>'episode_title'),coalesce(x.synopsis,v.metadata->>'synopsis'),d.genres,d.audio_languages,d.subtitle_languages,d.series_status,
 case when rel.action='withdraw' then 'unavailable' when rel.version_id is distinct from v.id then 'unreleased' when loxada_anime.catalog_release_state(e.id,p_at)='released' then 'released' when loxada_anime.catalog_release_state(e.id,p_at)='scheduled' then 'coming_soon' else 'unavailable' end,
 case when rel.action='schedule' and rel.version_id=v.id and loxada_anime.catalog_release_state(e.id,p_at)='scheduled' then rel.starts_at else null end,
 case when loxada_anime.catalog_assets_intact(v.delivery_id) and coalesce(ready.ready,false) then d.cover_asset_id else null end,
 case when loxada_anime.catalog_assets_intact(v.delivery_id) and coalesce(ready.ready,false) then d.preview_asset_id else null end
 from loxada_anime.catalog_episode e join loxada_anime.catalog_work w on w.id=e.work_id left join loxada_anime.catalog_season s on s.id=e.season_id
 left join lateral(select * from loxada_anime.catalog_release r where r.episode_id=e.id order by revision desc limit 1) rel on true
 join lateral(select cv.* from loxada_anime.catalog_version cv join lateral(select * from loxada_anime.discovery_revision q where q.version_id=cv.id order by revision desc limit 1) z on true join loxada_anime.catalog_right g on g.id=z.right_id and g.version_id=cv.id where cv.episode_id=e.id and z.visible and g.territory='PH' and (p_at at time zone 'Asia/Manila')::date>=g.valid_from and (p_at at time zone 'Asia/Manila')::date<g.valid_until and not exists(select 1 from loxada_anime.catalog_right_revocation rv where rv.right_id=g.id) order by (cv.id=rel.version_id) desc nulls last,z.revision desc limit 1) v on true
 join lateral(select * from loxada_anime.discovery_revision q where q.version_id=v.id order by revision desc limit 1) d on true
 left join lateral(select * from loxada_anime.catalog_work_revision q where q.work_id=w.id order by revision desc limit 1) wr on true
 left join lateral(select * from loxada_anime.catalog_display_revision q where q.version_id=v.id order by revision desc limit 1) x on true
 left join lateral(select r.ready from loxada_anime.catalog_readiness r where r.version_id=v.id order by revision desc limit 1) ready on true
$$;
create function public.anime_discovery(p_q text,p_genres text[],p_languages text[],p_status text[],p_kind text[],p_availability text[],p_sort text,p_page integer,p_work uuid default null) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare at_time timestamptz:=statement_timestamp();q text:=lower(btrim(coalesce(p_q,'')));
begin
 if not exists(select 1 from loxada_anime.account where auth_id=loxada_enrollment.subject() and active and role='subscriber') then raise exception 'Not authorized' using errcode='42501';end if;
 if length(q)>200 or coalesce(p_sort,'') not in ('title','reverse') or p_page is null or p_page not between 1 and 10000 or p_genres is null or p_languages is null or p_status is null or p_kind is null or p_availability is null or cardinality(p_genres||p_languages||p_status||p_kind||p_availability)>100 or exists(select 1 from unnest(p_status) x where x not in ('ongoing','completed','unknown')) or exists(select 1 from unnest(p_kind) x where x not in ('series','film','special')) or exists(select 1 from unnest(p_availability) x where x not in ('released','coming_soon','unreleased','unavailable')) then raise exception 'Invalid discovery filters' using errcode='22023';end if;
 return (with visible as materialized(select * from loxada_anime.discovery_rows(at_time)), filtered as materialized(select * from visible v where (p_work is null or v.work_id=p_work) and (q='' or strpos(lower(v.title),q)>0 or exists(select 1 from unnest(v.aliases) z where strpos(lower(z),q)>0)) and (cardinality(p_genres)=0 or v.genres&&p_genres) and (cardinality(p_languages)=0 or (v.audio_languages||v.subtitle_languages)&&p_languages) and (cardinality(p_status)=0 or v.series_status=any(p_status)) and (cardinality(p_kind)=0 or v.kind=any(p_kind)) and (cardinality(p_availability)=0 or v.availability=any(p_availability))),
 works as(select f.work_id,min(f.title) title,min(f.kind) kind, (array_agg(f.cover_id order by f.season_order nulls first,f.episode_order) filter(where f.cover_id is not null))[1] cover_id, bool_or(f.availability='released') has_release,bool_or(f.availability='coming_soon') has_schedule, (array_agg(f.episode_id order by f.season_order nulls first,f.episode_order))[1] first_episode from filtered f group by f.work_id),
 paged as(select * from works order by case when p_sort='title' then lower(title) end asc,case when p_sort='reverse' then lower(title) end desc,work_id offset ((p_page-1)*24) limit 24)
 select jsonb_build_object('total',(select count(*) from works),'items',coalesce((select jsonb_agg(to_jsonb(p) order by case when p_sort='title' then lower(title) end asc,case when p_sort='reverse' then lower(title) end desc,work_id) from paged p),'[]'::jsonb),
 'episodes',case when p_work is null then '[]'::jsonb else coalesce((select jsonb_agg(to_jsonb(f) order by f.season_order nulls first,f.episode_order,f.episode_id) from filtered f),'[]'::jsonb) end,
 'facets',jsonb_build_object('genres',coalesce((select jsonb_agg(distinct x order by x) from visible v cross join lateral unnest(v.genres) x),'[]'::jsonb),'languages',coalesce((select jsonb_agg(distinct x order by x) from visible v cross join lateral unnest(v.audio_languages||v.subtitle_languages) x),'[]'::jsonb),'statuses',coalesce((select jsonb_agg(distinct series_status order by series_status) from visible),'[]'::jsonb),'kinds',coalesce((select jsonb_agg(distinct kind order by kind) from visible),'[]'::jsonb),'availability',coalesce((select jsonb_agg(distinct availability order by availability) from visible),'[]'::jsonb))));
end $$;
-- The only subscriber-readable storage paths are currently approved promotional assets.
create function loxada_anime.discovery_asset_path(p_asset uuid) returns text
language sql stable set search_path=pg_catalog as $$
 select m.object_path from loxada_anime.media_asset m where m.id=p_asset and m.kind in ('thumbnail','preview') and m.verified_at is not null and exists(select 1 from loxada_anime.discovery_rows(statement_timestamp()) r where m.id in (r.cover_id,r.preview_id)) and not exists(select 1 from loxada_anime.media_asset z where z.kind='video' and z.object_id=m.object_id)
$$;
create function public.anime_discovery_asset(p_asset uuid) returns text
language plpgsql stable security definer set search_path=pg_catalog as $$
begin
 if not exists(select 1 from loxada_anime.account where auth_id=loxada_enrollment.subject() and active and role='subscriber') then raise exception 'Not authorized' using errcode='42501';end if;
 return loxada_anime.discovery_asset_path(p_asset);
end $$;
create function public.anime_discovery_storage(p_path text) returns boolean
language sql stable security definer set search_path=pg_catalog as $$
 select exists(select 1 from loxada_anime.account where auth_id=loxada_enrollment.subject() and active and role='subscriber') and exists(select 1 from loxada_anime.media_asset m where m.object_path=p_path and loxada_anime.discovery_asset_path(m.id)=p_path)
$$;
create policy anime_discovery_select on storage.objects for select to authenticated using(bucket_id='anime-supply' and public.anime_discovery_storage(name));
revoke all on function loxada_anime.discovery_rows(timestamptz),loxada_anime.discovery_asset_path(uuid) from public,anon,authenticated;
revoke all on function public.anime_discovery_approve(uuid,uuid,text[],text[],text[],text,uuid,uuid,boolean,text,uuid,bigint),public.anime_discovery(text,text[],text[],text[],text[],text[],text,integer,uuid),public.anime_discovery_asset(uuid),public.anime_discovery_storage(text) from public,anon,authenticated;
grant execute on function public.anime_discovery_approve(uuid,uuid,text[],text[],text[],text,uuid,uuid,boolean,text,uuid,bigint),public.anime_discovery(text,text[],text[],text[],text[],text[],text,integer,uuid),public.anime_discovery_asset(uuid),public.anime_discovery_storage(text) to authenticated;
-- Legacy projection no longer bypasses explicit discovery permission.
create or replace function public.anime_released_catalog() returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
begin
 if not exists(select 1 from loxada_anime.account where auth_id=loxada_enrollment.subject() and active and role='subscriber') then raise exception 'Not authorized' using errcode='42501';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',r.episode_id,'work_id',r.work_id,'title',r.title,'kind',r.kind,'season',r.season,'episode',r.episode,'order',r.episode_order,'episode_title',r.episode_title,'synopsis',r.synopsis,'aliases',r.aliases)) from loxada_anime.discovery_rows(statement_timestamp()) r where r.availability='released'),'[]'::jsonb);
end $$;
