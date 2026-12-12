create function public.anime_discovery_admin() returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
begin
 perform loxada_link.require_operator();
 return coalesce((select jsonb_object_agg(v.id::text,jsonb_build_object('revision',d.revision,'right_id',d.right_id,'genres',d.genres,'audio',d.audio_languages,'subtitles',d.subtitle_languages,'status',d.series_status,'cover',d.cover_asset_id,'preview',d.preview_asset_id,'visible',d.visible,'evidence',d.evidence)) from loxada_anime.catalog_version v join lateral(select * from loxada_anime.discovery_revision z where z.version_id=v.id order by revision desc limit 1) d on true),'{}'::jsonb);
end $$;
revoke all on function public.anime_discovery_admin() from public,anon,authenticated;
grant execute on function public.anime_discovery_admin() to authenticated;