-- FR-16/17, FR-AN06, CMD14/15: canonical identities, exact accepted provenance, independently effective rights.
do $$ begin if loxada_link.identity() is distinct from 'anime-v3-classroom' then raise exception 'Wrong department';end if;end $$;
create table loxada_anime.catalog_work(
 id uuid primary key default gen_random_uuid(), identity_reference text not null check(length(btrim(identity_reference)) between 1 and 500),
 canonical_title text not null check(length(btrim(canonical_title)) between 1 and 300),
 kind text not null check(kind in ('series','film','special')), created_by uuid not null references loxada_anime.account(id),
 created_at timestamptz not null default clock_timestamp(), operation_key uuid not null unique
);
create unique index anime_work_identity on loxada_anime.catalog_work(lower(btrim(identity_reference)));
create table loxada_anime.catalog_season(
 id uuid primary key default gen_random_uuid(),work_id uuid not null references loxada_anime.catalog_work(id),
 label text not null,sort_order integer not null check(sort_order>0),unique(work_id,sort_order)
);
create table loxada_anime.catalog_episode(
 id uuid primary key default gen_random_uuid(),work_id uuid not null references loxada_anime.catalog_work(id),
 season_id uuid references loxada_anime.catalog_season(id),identity_label text not null,sort_order integer not null check(sort_order>0),
 unique nulls not distinct(work_id,season_id,sort_order)
);
create table loxada_anime.catalog_version(
 id uuid primary key default gen_random_uuid(),episode_id uuid not null references loxada_anime.catalog_episode(id),
 delivery_id uuid not null unique references loxada_anime.media_delivery(id),
 inspection_id uuid not null unique references loxada_anime.media_inspection(id),
 version_label text not null,metadata jsonb not null,asset_manifest jsonb not null,
 mapped_by uuid not null references loxada_anime.account(id),mapping_evidence text not null,
 operation_key uuid not null unique,created_at timestamptz not null default clock_timestamp()
);
create table loxada_anime.catalog_right(
 id uuid primary key default gen_random_uuid(),version_id uuid not null references loxada_anime.catalog_version(id),
 commitment_id uuid not null references loxada_anime.supply_commitment(id),line_no integer not null,
 rights_review_id uuid not null references loxada_anime.rights_review(id),
 territory text not null check(territory='PH'),valid_from date not null,valid_until date not null check(valid_until>valid_from),
 scope jsonb not null, verified_by uuid not null references loxada_anime.account(id),
 evidence text not null,operation_key uuid not null unique,created_at timestamptz not null default clock_timestamp(),
 unique(version_id,commitment_id,line_no)
);
create table loxada_anime.catalog_right_revocation(
 id uuid primary key default gen_random_uuid(),right_id uuid not null unique references loxada_anime.catalog_right(id),
 actor_id uuid not null references loxada_anime.account(id),reason text not null,operation_key uuid not null unique,created_at timestamptz not null default clock_timestamp()
);
create table loxada_anime.catalog_readiness(
 id uuid primary key default gen_random_uuid(),version_id uuid not null references loxada_anime.catalog_version(id),
 reviewer_id uuid not null references loxada_anime.account(id),ready boolean not null, findings text not null,
 operation_key uuid not null unique,created_at timestamptz not null default clock_timestamp(),revision bigint generated always as identity
);
create table loxada_anime.catalog_release(
 id uuid primary key default gen_random_uuid(),episode_id uuid not null references loxada_anime.catalog_episode(id),
 version_id uuid not null references loxada_anime.catalog_version(id),actor_id uuid not null references loxada_anime.account(id),
 action text not null check(action in ('schedule','withdraw')),starts_at timestamptz,reason text not null,
 operation_key uuid not null unique,created_at timestamptz not null default clock_timestamp(),revision bigint generated always as identity,
 check((action='schedule')=(starts_at is not null))
);
do $$ declare t text;begin foreach t in array array['catalog_work','catalog_season','catalog_episode','catalog_version','catalog_right','catalog_right_revocation','catalog_readiness','catalog_release'] loop execute format('alter table loxada_anime.%I enable row level security',t);execute format('revoke all on loxada_anime.%I from public,anon,authenticated',t);end loop;end $$;
-- Exact object metadata + accepted manifest. This is not byte/codec/malware verification.
create function loxada_anime.catalog_assets_intact(p_delivery uuid) returns boolean
language sql stable set search_path=pg_catalog as $$
 select exists(select 1 from loxada_anime.media_delivery d join loxada_anime.media_inspection i on i.delivery_id=d.id where d.id=p_delivery and d.state='accepted' and i.decision='accepted')
 and exists(select 1 from loxada_anime.media_asset m where m.delivery_id=p_delivery and m.kind='video')
 and exists(select 1 from loxada_anime.media_asset m where m.delivery_id=p_delivery and m.kind='thumbnail')
 and not exists(select 1 from loxada_anime.media_asset m left join storage.objects o on o.id=m.object_id and o.name=m.object_path and o.bucket_id='anime-supply' and o.archived_at is null and not coalesce(o.is_delete_marker,false) where m.delivery_id=p_delivery and (m.verified_at is null or o.id is null or o.metadata->>'mimetype' is distinct from m.observed_mime or o.metadata->>'size' is distinct from m.observed_bytes::text))
$$;
-- Explicit identity evidence, never merge merely by identical title. One work per verified reference.
create function public.anime_catalog_work(p_key uuid,p_reference text,p_title text,p_kind text) returns uuid
language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;w loxada_anime.catalog_work%rowtype;rid uuid;
begin
 a:=loxada_link.require_operator();
 if p_key is null or length(coalesce(btrim(p_reference),'')) not between 1 and 500 or length(coalesce(btrim(p_title),'')) not between 1 and 300 or coalesce(p_kind,'') not in ('series','film','special') then raise exception 'Verified identity, title and kind required' using errcode='22023';end if;
 select * into w from loxada_anime.catalog_work where operation_key=p_key;
 if found then if (w.identity_reference,w.canonical_title,w.kind) is distinct from (btrim(p_reference),btrim(p_title),p_kind) then raise exception 'Changed operation' using errcode='22023';end if;return w.id;end if;
 insert into loxada_anime.catalog_work(identity_reference,canonical_title,kind,created_by,operation_key) values(btrim(p_reference),btrim(p_title),p_kind,a,p_key) on conflict do nothing returning id into rid;
 if rid is null then raise exception 'Identity already exists; select existing work' using errcode='22023';end if;
 return rid;
end $$;
create function public.anime_catalog_map(p_delivery uuid,p_work uuid,p_season_order integer,p_season_label text,p_episode_order integer,p_episode_label text,p_evidence text,p_key uuid) returns uuid
language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;d loxada_anime.media_delivery%rowtype;w loxada_anime.catalog_work%rowtype;c loxada_anime.supply_commitment%rowtype;v loxada_anime.catalog_version%rowtype;i loxada_anime.media_inspection%rowtype;sid uuid;eid uuid;rid uuid;l jsonb;old_label text;
begin
 a:=loxada_link.require_operator();
 if p_key is null or p_episode_order is null or p_episode_order<1 or length(coalesce(btrim(p_episode_label),'')) not between 1 and 300 or length(coalesce(btrim(p_evidence),'')) not between 1 and 4000 or (p_season_order is not null and (p_season_order<1 or length(coalesce(btrim(p_season_label),'')) not between 1 and 300)) then raise exception 'Explicit episode identity and mapping evidence required' using errcode='22023';end if;
 select * into strict w from loxada_anime.catalog_work where id=p_work for update;
 if w.kind='film' and p_season_order is not null then raise exception 'Film has no forced season' using errcode='22023';end if;
 select * into strict d from loxada_anime.media_delivery where id=p_delivery for update;
 if d.state<>'accepted' or not loxada_anime.catalog_assets_intact(d.id) then raise exception 'Accepted intact delivery required' using errcode='22023';end if;
 select * into strict c from loxada_anime.supply_commitment where id=d.commitment_id;
 select * into strict i from loxada_anime.media_inspection where delivery_id=d.id and decision='accepted';
 l:=c.scope#>'{terms,lines}'->(d.line_no-1);
 if p_season_order is not null then
 insert into loxada_anime.catalog_season(work_id,label,sort_order) values(w.id,btrim(p_season_label),p_season_order) on conflict(work_id,sort_order) do nothing;
 select id,label into strict sid,old_label from loxada_anime.catalog_season where work_id=w.id and sort_order=p_season_order;
 if old_label<>btrim(p_season_label) then raise exception 'Existing season label differs; review canonical identity' using errcode='22023';end if;
 end if;
 insert into loxada_anime.catalog_episode(work_id,season_id,identity_label,sort_order) values(w.id,sid,btrim(p_episode_label),p_episode_order) on conflict do nothing;
 select id,identity_label into strict eid,old_label from loxada_anime.catalog_episode where work_id=w.id and season_id is not distinct from sid and sort_order=p_episode_order;
 if old_label<>btrim(p_episode_label) then raise exception 'Existing episode label differs; review canonical identity' using errcode='22023';end if;
 select * into v from loxada_anime.catalog_version where delivery_id=d.id or operation_key=p_key;
 if found then if (v.delivery_id,v.episode_id,v.mapping_evidence) is distinct from (d.id,eid,btrim(p_evidence)) then raise exception 'Source already mapped differently' using errcode='22023';end if;return v.id;end if;
 insert into loxada_anime.catalog_version(episode_id,delivery_id,inspection_id,version_label,metadata,asset_manifest,mapped_by,mapping_evidence,operation_key)
 values(eid,d.id,i.id,l->>'version',d.metadata,i.manifest,a,btrim(p_evidence),p_key) returning id into rid;
 return rid;
end $$;
-- Independent verified grant from exact bound and mapped source. Alternative grant requires
-- explicit coverage attestation for the same canonical episode/version, never title matching.
create function public.anime_catalog_right(p_version uuid,p_source_version uuid,p_evidence text,p_key uuid) returns uuid
language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;v loxada_anime.catalog_version%rowtype;sv loxada_anime.catalog_version%rowtype;d loxada_anime.media_delivery%rowtype;c loxada_anime.supply_commitment%rowtype;l jsonb;r jsonb;old loxada_anime.catalog_right%rowtype;rid uuid;
begin
 a:=loxada_link.require_operator();
 if p_key is null or length(coalesce(btrim(p_evidence),'')) not between 1 and 4000 then raise exception 'Actual distribution-rights evidence required' using errcode='22023';end if;
 select * into strict v from loxada_anime.catalog_version where id=p_version;
 perform 1 from loxada_anime.catalog_episode where id=v.episode_id for update;
 select * into strict sv from loxada_anime.catalog_version where id=p_source_version;
 if sv.episode_id<>v.episode_id or sv.version_label<>v.version_label then raise exception 'Alternative rights must cover exact canonical episode/version' using errcode='22023';end if;
 select * into strict d from loxada_anime.media_delivery where id=sv.delivery_id and state='accepted';
 select * into strict c from loxada_anime.supply_commitment where id=d.commitment_id;
 l:=c.scope#>'{terms,lines}'->(d.line_no-1);
 select value into strict r from jsonb_array_elements(c.scope->'reviews') where (value->>'line_no')::integer=d.line_no;
 select * into old from loxada_anime.catalog_right where operation_key=p_key;
 if found then if (old.version_id,old.commitment_id,old.line_no,old.evidence) is distinct from (v.id,c.id,d.line_no,btrim(p_evidence)) then raise exception 'Changed rights operation' using errcode='22023';end if;return old.id;end if;
 if l->>'territory'<>'PH' or (l->>'rights_until')::date<=(clock_timestamp() at time zone 'Asia/Manila')::date then raise exception 'Rights are not currently usable or scheduled for future' using errcode='22023';end if;
 insert into loxada_anime.catalog_right(version_id,commitment_id,line_no,rights_review_id,territory,valid_from,valid_until,scope,verified_by,evidence,operation_key)
 values(v.id,c.id,d.line_no,(r->>'review_id')::uuid,'PH',(l->>'rights_from')::date,(l->>'rights_until')::date,l,a,btrim(p_evidence),p_key) returning id into rid;
 return rid;
end $$;
create function public.anime_catalog_revoke(p_right uuid,p_reason text,p_key uuid) returns uuid
language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;r loxada_anime.catalog_right%rowtype;v loxada_anime.catalog_version%rowtype;old loxada_anime.catalog_right_revocation%rowtype;rid uuid;
begin
 a:=loxada_link.require_operator();select * into strict r from loxada_anime.catalog_right where id=p_right;select * into strict v from loxada_anime.catalog_version where id=r.version_id;
 perform 1 from loxada_anime.catalog_episode where id=v.episode_id for update;
 if p_key is null or length(coalesce(btrim(p_reason),'')) not between 1 and 4000 then raise exception 'Revocation evidence required' using errcode='22023';end if;
 select * into old from loxada_anime.catalog_right_revocation where right_id=r.id or operation_key=p_key;
 if found then if (old.right_id,old.reason) is distinct from (r.id,btrim(p_reason)) then raise exception 'Changed revocation' using errcode='22023';end if;return old.id;end if;
 insert into loxada_anime.catalog_right_revocation(right_id,actor_id,reason,operation_key) values(r.id,a,btrim(p_reason),p_key) returning id into rid;
 return rid;
end $$;
create function public.anime_catalog_readiness(p_version uuid,p_ready boolean,p_findings text,p_key uuid) returns uuid
language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;v loxada_anime.catalog_version%rowtype;old loxada_anime.catalog_readiness%rowtype;rid uuid;
begin
 a:=loxada_link.require_operator();select * into strict v from loxada_anime.catalog_version where id=p_version;
 perform 1 from loxada_anime.catalog_episode where id=v.episode_id for update;
 if p_key is null or p_ready is null or length(coalesce(btrim(p_findings),'')) not between 1 and 4000 then raise exception 'Actual readiness findings required' using errcode='22023';end if;
 select * into old from loxada_anime.catalog_readiness where operation_key=p_key;
 if found then if (old.version_id,old.ready,old.findings) is distinct from (v.id,p_ready,btrim(p_findings)) then raise exception 'Changed readiness operation' using errcode='22023';end if;return old.id;end if;
 if p_ready and not loxada_anime.catalog_assets_intact(v.delivery_id) then raise exception 'Accepted assets unavailable or changed' using errcode='22023';end if;
 insert into loxada_anime.catalog_readiness(version_id,reviewer_id,ready,findings,operation_key) values(v.id,a,p_ready,btrim(p_findings),p_key) returning id into rid;
 return rid;
end $$;
create function loxada_anime.catalog_eligible(p_version uuid,p_at timestamptz) returns boolean
language sql stable set search_path=pg_catalog as $$
 select coalesce((select loxada_anime.catalog_assets_intact(v.delivery_id) and coalesce((select r.ready from loxada_anime.catalog_readiness r where r.version_id=v.id order by revision desc limit 1),false)
 and exists(select 1 from loxada_anime.catalog_right g where g.version_id=v.id and g.territory='PH' and (p_at at time zone 'Asia/Manila')::date>=g.valid_from and (p_at at time zone 'Asia/Manila')::date<g.valid_until and not exists(select 1 from loxada_anime.catalog_right_revocation z where z.right_id=g.id))
 from loxada_anime.catalog_version v where v.id=p_version),false)
$$;
create function public.anime_catalog_release(p_version uuid,p_start timestamptz,p_withdraw boolean,p_reason text,p_key uuid,p_expected bigint) returns uuid
language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;v loxada_anime.catalog_version%rowtype;old loxada_anime.catalog_release%rowtype;current_no bigint;rid uuid;
begin
 a:=loxada_link.require_operator();select * into strict v from loxada_anime.catalog_version where id=p_version;
 perform 1 from loxada_anime.catalog_episode where id=v.episode_id for update;
 if p_key is null or p_withdraw is null or p_expected is null or length(coalesce(btrim(p_reason),'')) not between 1 and 4000 or (p_withdraw and p_start is not null) or (not p_withdraw and p_start is null) then raise exception 'Release decision and actual schedule required' using errcode='22023';end if;
 select * into old from loxada_anime.catalog_release where operation_key=p_key;
 if found then if (old.version_id,old.starts_at,old.action,old.reason) is distinct from (v.id,p_start,case when p_withdraw then 'withdraw' else 'schedule' end,btrim(p_reason)) then raise exception 'Changed release operation' using errcode='22023';end if;return old.id;end if;
 select coalesce(max(revision),0) into current_no from loxada_anime.catalog_release where episode_id=v.episode_id;
 if p_expected<>current_no then raise exception 'Release decision changed' using errcode='40001';end if;
 if not p_withdraw and not loxada_anime.catalog_eligible(v.id,greatest(p_start,clock_timestamp())) then raise exception 'Release requires current readiness and rights covering the scheduled time' using errcode='22023';end if;
 if p_withdraw and not exists(select 1 from loxada_anime.catalog_release where episode_id=v.episode_id and version_id=v.id and revision=current_no and action='schedule') then raise exception 'Only current release can be withdrawn' using errcode='22023';end if;
 insert into loxada_anime.catalog_release(episode_id,version_id,actor_id,action,starts_at,reason,operation_key) values(v.episode_id,v.id,a,case when p_withdraw then 'withdraw' else 'schedule' end,p_start,btrim(p_reason),p_key) returning id into rid;
 return rid;
end $$;
-- Derived state, no cron required for expiry. No subscriber access to private file paths.
create function loxada_anime.catalog_release_state(p_episode uuid,p_at timestamptz) returns text
language plpgsql stable set search_path=pg_catalog as $$
declare r loxada_anime.catalog_release%rowtype;
begin
 select * into r from loxada_anime.catalog_release where episode_id=p_episode order by revision desc limit 1;
 if not found then return 'unreleased';end if;
 if r.action='withdraw' then return 'withdrawn';end if;
 if r.starts_at>p_at then return case when loxada_anime.catalog_eligible(r.version_id,r.starts_at) then 'scheduled' else 'blocked' end;end if;
 if loxada_anime.catalog_eligible(r.version_id,p_at) then return 'released';end if;
 return 'blocked';
end $$;
revoke all on function loxada_anime.catalog_assets_intact(uuid),loxada_anime.catalog_eligible(uuid,timestamptz),loxada_anime.catalog_release_state(uuid,timestamptz) from public,anon,authenticated;
revoke all on function public.anime_catalog_work(uuid,text,text,text),public.anime_catalog_map(uuid,uuid,integer,text,integer,text,text,uuid),public.anime_catalog_right(uuid,uuid,text,uuid),public.anime_catalog_revoke(uuid,text,uuid),public.anime_catalog_readiness(uuid,boolean,text,uuid),public.anime_catalog_release(uuid,timestamptz,boolean,text,uuid,bigint) from public,anon,authenticated;
grant execute on function public.anime_catalog_work(uuid,text,text,text),public.anime_catalog_map(uuid,uuid,integer,text,integer,text,text,uuid),public.anime_catalog_right(uuid,uuid,text,uuid),public.anime_catalog_revoke(uuid,text,uuid),public.anime_catalog_readiness(uuid,boolean,text,uuid),public.anime_catalog_release(uuid,timestamptz,boolean,text,uuid,bigint) to authenticated;
