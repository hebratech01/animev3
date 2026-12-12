do $$ begin if loxada_link.identity() is distinct from 'anime-v3-classroom' then raise exception 'Wrong department';end if;end $$;
-- Display corrections never rewrite supplier metadata, accepted manifests or rights identity.
create table loxada_anime.catalog_work_revision(
 id uuid primary key default gen_random_uuid(),work_id uuid not null references loxada_anime.catalog_work(id),
 revision bigint generated always as identity,title text not null,aliases text[] not null,creator_reference text not null,
 evidence text not null,actor_id uuid not null references loxada_anime.account(id),operation_key uuid not null unique,
 created_at timestamptz not null default clock_timestamp()
);
create table loxada_anime.catalog_display_revision(
 id uuid primary key default gen_random_uuid(),version_id uuid not null references loxada_anime.catalog_version(id),
 revision bigint generated always as identity,episode_title text not null,synopsis text not null,
 evidence text not null,actor_id uuid not null references loxada_anime.account(id),operation_key uuid not null unique,
 created_at timestamptz not null default clock_timestamp()
);
alter table loxada_anime.catalog_work_revision enable row level security;
alter table loxada_anime.catalog_display_revision enable row level security;
revoke all on loxada_anime.catalog_work_revision,loxada_anime.catalog_display_revision from public,anon,authenticated;
create function public.anime_catalog_correct_work(p_work uuid,p_title text,p_aliases text[],p_creator text,p_evidence text,p_key uuid,p_expected bigint) returns uuid
language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;old loxada_anime.catalog_work_revision%rowtype;n bigint;rid uuid;
begin
 a:=loxada_link.require_operator();perform 1 from loxada_anime.catalog_work where id=p_work for update;
 if not found then raise exception 'Work unavailable' using errcode='22023';end if;
 if p_key is null or p_expected is null or length(coalesce(btrim(p_title),'')) not between 1 and 300 or p_aliases is null or cardinality(p_aliases)>30 or exists(select 1 from unnest(p_aliases) x where length(coalesce(btrim(x),'')) not between 1 and 300) or length(coalesce(btrim(p_creator),'')) not between 1 and 500 or length(coalesce(btrim(p_evidence),'')) not between 1 and 4000 then raise exception 'Verified work metadata and evidence required' using errcode='22023';end if;
 select * into old from loxada_anime.catalog_work_revision where operation_key=p_key;
 if found then if (old.work_id,old.title,old.aliases,old.creator_reference,old.evidence) is distinct from (p_work,btrim(p_title),p_aliases,btrim(p_creator),btrim(p_evidence)) then raise exception 'Changed metadata operation' using errcode='22023';end if;return old.id;end if;
 select coalesce(max(revision),0) into n from loxada_anime.catalog_work_revision where work_id=p_work;
 if n<>p_expected then raise exception 'Work metadata changed' using errcode='40001';end if;
 insert into loxada_anime.catalog_work_revision(work_id,title,aliases,creator_reference,evidence,actor_id,operation_key) values(p_work,btrim(p_title),p_aliases,btrim(p_creator),btrim(p_evidence),a,p_key) returning id into rid;return rid;
end $$;
create function public.anime_catalog_correct_display(p_version uuid,p_title text,p_synopsis text,p_evidence text,p_key uuid,p_expected bigint) returns uuid
language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;v loxada_anime.catalog_version%rowtype;old loxada_anime.catalog_display_revision%rowtype;n bigint;rid uuid;
begin
 a:=loxada_link.require_operator();select * into strict v from loxada_anime.catalog_version where id=p_version;
 perform 1 from loxada_anime.catalog_episode where id=v.episode_id for update;
 if p_key is null or p_expected is null or length(coalesce(btrim(p_title),'')) not between 1 and 300 or length(coalesce(btrim(p_synopsis),'')) not between 1 and 4000 or length(coalesce(btrim(p_evidence),'')) not between 1 and 4000 then raise exception 'Verified display correction and evidence required' using errcode='22023';end if;
 select * into old from loxada_anime.catalog_display_revision where operation_key=p_key;
 if found then if (old.version_id,old.episode_title,old.synopsis,old.evidence) is distinct from (v.id,btrim(p_title),btrim(p_synopsis),btrim(p_evidence)) then raise exception 'Changed metadata operation' using errcode='22023';end if;return old.id;end if;
 select coalesce(max(revision),0) into n from loxada_anime.catalog_display_revision where version_id=v.id;
 if n<>p_expected then raise exception 'Episode metadata changed' using errcode='40001';end if;
 insert into loxada_anime.catalog_display_revision(version_id,episode_title,synopsis,evidence,actor_id,operation_key) values(v.id,btrim(p_title),btrim(p_synopsis),btrim(p_evidence),a,p_key) returning id into rid;return rid;
end $$;
revoke all on function public.anime_catalog_correct_work(uuid,text,text[],text,text,uuid,bigint),public.anime_catalog_correct_display(uuid,text,text,text,uuid,bigint) from public,anon,authenticated;
grant execute on function public.anime_catalog_correct_work(uuid,text,text[],text,text,uuid,bigint),public.anime_catalog_correct_display(uuid,text,text,text,uuid,bigint) to authenticated;
create or replace function public.anime_catalog_admin() returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
begin
 perform loxada_link.require_operator();
 return jsonb_build_object(
 'works',coalesce((select jsonb_agg(jsonb_build_object('id',w.id,'title',coalesce((select title from loxada_anime.catalog_work_revision where work_id=w.id order by revision desc limit 1),w.canonical_title),'kind',w.kind,'reference',w.identity_reference,'profile',(select jsonb_build_object('revision',r.revision,'title',r.title,'aliases',r.aliases,'creator',r.creator_reference,'evidence',r.evidence) from loxada_anime.catalog_work_revision r where r.work_id=w.id order by revision desc limit 1)) order by w.canonical_title,w.id) from loxada_anime.catalog_work w),'[]'::jsonb),
 'unmapped',coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'line',c.scope#>'{terms,lines}'->(d.line_no-1),'metadata',d.metadata) order by d.id) from loxada_anime.media_delivery d join loxada_anime.supply_commitment c on c.id=d.commitment_id where d.state='accepted' and not exists(select 1 from loxada_anime.catalog_version v where v.delivery_id=d.id)),'[]'::jsonb),
 'episodes',coalesce((select jsonb_agg(jsonb_build_object('id',e.id,'work_id',e.work_id,'title',coalesce((select title from loxada_anime.catalog_work_revision where work_id=w.id order by revision desc limit 1),w.canonical_title),'season',s.label,'episode',e.identity_label,'order',e.sort_order,'state',loxada_anime.catalog_release_state(e.id,statement_timestamp()),
 'release',(select jsonb_build_object('version_id',r.version_id,'revision',r.revision,'action',r.action,'starts_at',r.starts_at,'reason',r.reason) from loxada_anime.catalog_release r where r.episode_id=e.id order by revision desc limit 1),
 'versions',coalesce((select jsonb_agg(jsonb_build_object('id',v.id,'label',v.version_label,'metadata',v.metadata,'display',(select jsonb_build_object('revision',x.revision,'episode_title',x.episode_title,'synopsis',x.synopsis,'evidence',x.evidence) from loxada_anime.catalog_display_revision x where x.version_id=v.id order by revision desc limit 1),'delivery_id',v.delivery_id,'intact',loxada_anime.catalog_assets_intact(v.delivery_id),'eligible',loxada_anime.catalog_eligible(v.id,statement_timestamp()),
 'readiness',(select jsonb_build_object('ready',r.ready,'findings',r.findings) from loxada_anime.catalog_readiness r where r.version_id=v.id order by revision desc limit 1),
 'rights',coalesce((select jsonb_agg(jsonb_build_object('id',g.id,'valid_from',g.valid_from,'valid_until',g.valid_until,'scope',g.scope,'evidence',g.evidence,'revoked',exists(select 1 from loxada_anime.catalog_right_revocation z where z.right_id=g.id)) order by g.created_at,g.id) from loxada_anime.catalog_right g where g.version_id=v.id),'[]'::jsonb),
 'assets',coalesce((select jsonb_agg(jsonb_build_object('id',m.id,'kind',m.kind,'label',m.label,'path',m.object_path,'uploaded',m.object_id is not null,'expected_bytes',m.expected_bytes,'expected_mime',m.expected_mime,'operation_key',m.operation_key) order by m.id) from loxada_anime.media_asset m where m.delivery_id=v.delivery_id),'[]'::jsonb)) order by v.created_at,v.id) from loxada_anime.catalog_version v where v.episode_id=e.id),'[]'::jsonb)) order by w.canonical_title,s.sort_order nulls first,e.sort_order) from loxada_anime.catalog_episode e join loxada_anime.catalog_work w on w.id=e.work_id left join loxada_anime.catalog_season s on s.id=e.season_id),'[]'::jsonb));
end $$;
-- Only currently eligible released metadata. No source rights/evidence, financial information or asset URLs.
create or replace function public.anime_released_catalog() returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
begin
 if not exists(select 1 from loxada_anime.account where auth_id=loxada_enrollment.subject() and active and role='subscriber') then raise exception 'Not authorized' using errcode='42501';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',e.id,'work_id',w.id,'title',coalesce((select title from loxada_anime.catalog_work_revision where work_id=w.id order by revision desc limit 1),w.canonical_title),'kind',w.kind,'season',s.label,'episode',e.identity_label,'order',e.sort_order,'episode_title',coalesce((select episode_title from loxada_anime.catalog_display_revision where version_id=v.id order by revision desc limit 1),v.metadata->>'episode_title'),'synopsis',coalesce((select synopsis from loxada_anime.catalog_display_revision where version_id=v.id order by revision desc limit 1),v.metadata->>'synopsis'),'aliases',coalesce((select to_jsonb(aliases) from loxada_anime.catalog_work_revision where work_id=w.id order by revision desc limit 1),'[]'::jsonb)) order by w.canonical_title,s.sort_order nulls first,e.sort_order)
 from loxada_anime.catalog_episode e join loxada_anime.catalog_work w on w.id=e.work_id left join loxada_anime.catalog_season s on s.id=e.season_id
 join lateral(select version_id from loxada_anime.catalog_release r where r.episode_id=e.id order by revision desc limit 1) r on true join loxada_anime.catalog_version v on v.id=r.version_id
 where loxada_anime.catalog_release_state(e.id,statement_timestamp())='released'),'[]'::jsonb);
end $$;
revoke all on function public.anime_catalog_admin(),public.anime_released_catalog() from public,anon,authenticated;
grant execute on function public.anime_catalog_admin(),public.anime_released_catalog() to authenticated;
