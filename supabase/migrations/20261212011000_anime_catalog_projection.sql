do $$ begin if loxada_link.identity() is distinct from 'anime-v3-classroom' then raise exception 'Wrong department';end if;end $$;
create function public.anime_catalog_admin() returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
begin
 perform loxada_link.require_operator();
 return jsonb_build_object(
 'works',coalesce((select jsonb_agg(jsonb_build_object('id',w.id,'title',w.canonical_title,'kind',w.kind,'reference',w.identity_reference) order by w.canonical_title,w.id) from loxada_anime.catalog_work w),'[]'::jsonb),
 'unmapped',coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'line',c.scope#>'{terms,lines}'->(d.line_no-1),'metadata',d.metadata) order by d.id) from loxada_anime.media_delivery d join loxada_anime.supply_commitment c on c.id=d.commitment_id where d.state='accepted' and not exists(select 1 from loxada_anime.catalog_version v where v.delivery_id=d.id)),'[]'::jsonb),
 'episodes',coalesce((select jsonb_agg(jsonb_build_object('id',e.id,'work_id',e.work_id,'title',w.canonical_title,'season',s.label,'episode',e.identity_label,'order',e.sort_order,'state',loxada_anime.catalog_release_state(e.id,statement_timestamp()),
 'release',(select jsonb_build_object('version_id',r.version_id,'revision',r.revision,'action',r.action,'starts_at',r.starts_at,'reason',r.reason) from loxada_anime.catalog_release r where r.episode_id=e.id order by revision desc limit 1),
 'versions',coalesce((select jsonb_agg(jsonb_build_object('id',v.id,'label',v.version_label,'metadata',v.metadata,'delivery_id',v.delivery_id,'intact',loxada_anime.catalog_assets_intact(v.delivery_id),'eligible',loxada_anime.catalog_eligible(v.id,statement_timestamp()),
 'readiness',(select jsonb_build_object('ready',r.ready,'findings',r.findings) from loxada_anime.catalog_readiness r where r.version_id=v.id order by revision desc limit 1),
 'rights',coalesce((select jsonb_agg(jsonb_build_object('id',g.id,'valid_from',g.valid_from,'valid_until',g.valid_until,'scope',g.scope,'evidence',g.evidence,'revoked',exists(select 1 from loxada_anime.catalog_right_revocation z where z.right_id=g.id)) order by g.created_at,g.id) from loxada_anime.catalog_right g where g.version_id=v.id),'[]'::jsonb),
 'assets',coalesce((select jsonb_agg(jsonb_build_object('id',m.id,'kind',m.kind,'label',m.label,'path',m.object_path,'uploaded',m.object_id is not null,'expected_bytes',m.expected_bytes,'expected_mime',m.expected_mime,'operation_key',m.operation_key) order by m.id) from loxada_anime.media_asset m where m.delivery_id=v.delivery_id),'[]'::jsonb)) order by v.created_at,v.id) from loxada_anime.catalog_version v where v.episode_id=e.id),'[]'::jsonb)) order by w.canonical_title,s.sort_order nulls first,e.sort_order) from loxada_anime.catalog_episode e join loxada_anime.catalog_work w on w.id=e.work_id left join loxada_anime.catalog_season s on s.id=e.season_id),'[]'::jsonb));
end $$;
-- Only currently eligible released metadata. No source rights/evidence, financial information or asset URLs.
create function public.anime_released_catalog() returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
begin
 if not exists(select 1 from loxada_anime.account where auth_id=loxada_enrollment.subject() and active and role='subscriber') then raise exception 'Not authorized' using errcode='42501';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',e.id,'work_id',w.id,'title',w.canonical_title,'kind',w.kind,'season',s.label,'episode',e.identity_label,'order',e.sort_order,'episode_title',v.metadata->>'episode_title','synopsis',v.metadata->>'synopsis') order by w.canonical_title,s.sort_order nulls first,e.sort_order)
 from loxada_anime.catalog_episode e join loxada_anime.catalog_work w on w.id=e.work_id left join loxada_anime.catalog_season s on s.id=e.season_id
 join lateral(select version_id from loxada_anime.catalog_release r where r.episode_id=e.id order by revision desc limit 1) r on true join loxada_anime.catalog_version v on v.id=r.version_id
 where loxada_anime.catalog_release_state(e.id,statement_timestamp())='released'),'[]'::jsonb);
end $$;
revoke all on function public.anime_catalog_admin(),public.anime_released_catalog() from public,anon,authenticated;
grant execute on function public.anime_catalog_admin(),public.anime_released_catalog() to authenticated;
