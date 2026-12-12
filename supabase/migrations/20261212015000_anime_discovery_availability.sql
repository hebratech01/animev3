create or replace function loxada_anime.discovery_rows(p_at timestamptz) returns table(episode_id uuid,work_id uuid,title text,aliases text[],kind text,season text,season_order integer,episode text,episode_order integer,episode_title text,synopsis text,genres text[],audio_languages text[],subtitle_languages text[],series_status text,availability text,starts_at timestamptz,cover_id uuid,preview_id uuid)
language sql stable set search_path=pg_catalog as $$
 select e.id,w.id,coalesce(wr.title,w.canonical_title),coalesce(wr.aliases,array[]::text[]),w.kind,s.label,s.sort_order,e.identity_label,e.sort_order,coalesce(x.episode_title,v.metadata->>'episode_title'),coalesce(x.synopsis,v.metadata->>'synopsis'),d.genres,d.audio_languages,d.subtitle_languages,d.series_status,
 case when rel.action='withdraw' then 'unavailable' when rel.version_id is null then 'unreleased' when rel.version_id is distinct from v.id then 'unavailable' when loxada_anime.catalog_release_state(e.id,p_at)='released' then 'released' when loxada_anime.catalog_release_state(e.id,p_at)='scheduled' then 'coming_soon' else 'unavailable' end,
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
