create or replace function public.anime_discovery_approve(p_version uuid,p_right uuid,p_genres text[],p_audio text[],p_subtitles text[],p_status text,p_cover uuid,p_preview uuid,p_visible boolean,p_evidence text,p_key uuid,p_expected bigint) returns uuid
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
 if p_preview is not null and lower(btrim(coalesce(g.scope->>'preview',''))) in ('','none','no','not permitted','prohibited','n/a') then raise exception 'Contract does not permit promotional clips' using errcode='22023';end if;
 if p_preview is not null and not exists(select 1 from loxada_anime.media_asset m where m.id=p_preview and m.delivery_id=v.delivery_id and m.kind='preview' and m.verified_at is not null and not exists(select 1 from loxada_anime.media_asset x where x.kind='video' and x.object_id=m.object_id)) then raise exception 'Preview must be a separately accepted promotional clip, not the episode master' using errcode='22023';end if;
 if p_visible and (p_cover is not null or p_preview is not null) and not loxada_anime.catalog_assets_intact(v.delivery_id) then raise exception 'Accepted assets unavailable' using errcode='22023';end if;
 insert into loxada_anime.discovery_revision(version_id,right_id,genres,audio_languages,subtitle_languages,series_status,cover_asset_id,preview_asset_id,visible,evidence,actor_id,operation_key) values(v.id,g.id,p_genres,p_audio,p_subtitles,p_status,p_cover,p_preview,p_visible,btrim(p_evidence),a,p_key) returning id into rid;return rid;
end $$;
