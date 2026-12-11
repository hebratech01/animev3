-- FR-14/15, FR-AN03/04, CMD12/13, I07: private contractual episode intake.
do $$ begin if loxada_link.identity() is distinct from 'anime-v3-classroom' then raise exception 'Wrong department';end if;end $$;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('anime-supply','anime-supply',false,52428800,array['video/mp4','video/webm','image/jpeg','image/png','image/webp','audio/mpeg','audio/mp4','audio/ogg','audio/wav','text/vtt']);
create table loxada_anime.media_delivery(
 id uuid primary key default gen_random_uuid(),commitment_id uuid not null references loxada_anime.supply_commitment(id),
 line_no integer not null check(line_no>0),revision integer not null check(revision>0),
 prior_id uuid references loxada_anime.media_delivery(id),supplier_id uuid not null references loxada_anime.account(id),
 operation_key uuid not null,metadata jsonb not null default '{}'::jsonb,
 state text not null default 'draft' check(state in ('draft','submitted','accepted','correction_required')),
 created_at timestamptz not null default clock_timestamp(),submitted_at timestamptz,submit_key uuid,
 unique(commitment_id,line_no,revision),unique(supplier_id,operation_key)
);
create unique index anime_one_active_delivery on loxada_anime.media_delivery(commitment_id,line_no) where state in ('draft','submitted','accepted');
create table loxada_anime.media_asset(
 id uuid primary key default gen_random_uuid(),delivery_id uuid not null references loxada_anime.media_delivery(id),
 operation_key uuid not null,kind text not null check(kind in ('video','thumbnail','audio','subtitle')),
 label text not null check(length(btrim(label)) between 1 and 120),object_path text not null unique,
 expected_mime text not null,expected_bytes bigint not null check(expected_bytes between 1 and 52428800),
 object_id uuid,observed_mime text,observed_bytes bigint,verified_at timestamptz,
 created_at timestamptz not null default clock_timestamp(),unique(delivery_id,operation_key),unique(delivery_id,kind,label)
);
create unique index anime_single_primary_asset on loxada_anime.media_asset(delivery_id,kind) where kind in ('video','thumbnail');
create table loxada_anime.media_inspection(
 id uuid primary key default gen_random_uuid(),delivery_id uuid not null unique references loxada_anime.media_delivery(id),
 reviewer_id uuid not null references loxada_anime.account(id),operation_key uuid not null,decision text not null check(decision in ('accepted','correction_required')),
 findings text not null check(length(btrim(findings)) between 1 and 4000),
 manifest jsonb not null,created_at timestamptz not null default clock_timestamp(),unique(reviewer_id,operation_key)
);
alter table loxada_anime.media_delivery enable row level security;
alter table loxada_anime.media_asset enable row level security;
alter table loxada_anime.media_inspection enable row level security;
revoke all on loxada_anime.media_delivery,loxada_anime.media_asset,loxada_anime.media_inspection from public,anon,authenticated;
create function loxada_anime.media_actor() returns loxada_anime.account language plpgsql stable set search_path=pg_catalog as $$
declare a loxada_anime.account%rowtype;
begin
 select * into a from loxada_anime.account where auth_id=loxada_enrollment.subject() and active;
 if not found or a.role not in ('administrator','licensor','production_contractor') then raise exception 'Not authorized' using errcode='42501';end if;
 return a;
end $$;
create function loxada_anime.media_scope(p_commitment uuid) returns loxada_anime.supply_commitment language plpgsql set search_path=pg_catalog as $$
declare a loxada_anime.account%rowtype;c loxada_anime.supply_commitment%rowtype;
begin
 a:=loxada_anime.media_actor();
 select * into c from loxada_anime.supply_commitment where id=p_commitment;
 if not found or (a.role<>'administrator' and (a.id::text is distinct from c.scope->>'supplier_id' or a.role is distinct from c.scope->>'supplier_role')) then raise exception 'Not authorized' using errcode='42501';end if;
 return c;
end $$;
create function public.anime_begin_delivery(p_commitment uuid,p_line integer,p_key uuid) returns uuid
language plpgsql security definer set search_path=pg_catalog as $$
declare a loxada_anime.account%rowtype;c loxada_anime.supply_commitment%rowtype;d loxada_anime.media_delivery%rowtype;prior loxada_anime.media_delivery%rowtype;rid uuid;
begin
 a:=loxada_anime.media_actor();c:=loxada_anime.media_scope(p_commitment);
 if a.role='administrator' then raise exception 'Supplier submission only' using errcode='42501';end if;
 perform 1 from loxada_anime.supply_commitment where id=c.id for update;
 if p_key is null or p_line is null or p_line not between 1 and jsonb_array_length(c.scope#>'{terms,lines}') then raise exception 'Invalid contracted episode' using errcode='22023';end if;
 select * into d from loxada_anime.media_delivery where supplier_id=a.id and operation_key=p_key;
 if found then if (d.commitment_id,d.line_no) is distinct from (c.id,p_line) then raise exception 'Changed operation' using errcode='22023';end if;return d.id;end if;
 select * into prior from loxada_anime.media_delivery where commitment_id=c.id and line_no=p_line order by revision desc limit 1;
 if prior.state='draft' then return prior.id;end if;
 if prior.id is not null and prior.state<>'correction_required' then raise exception 'Episode already submitted or accepted' using errcode='22023';end if;
 insert into loxada_anime.media_delivery(commitment_id,line_no,revision,prior_id,supplier_id,operation_key,metadata)
 values(c.id,p_line,coalesce(prior.revision,0)+1,prior.id,a.id,p_key,coalesce(prior.metadata,'{}'::jsonb)) returning id into rid;
 return rid;
end $$;
create function public.anime_stage_asset(p_delivery uuid,p_key uuid,p_kind text,p_label text,p_mime text,p_bytes bigint) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare a loxada_anime.account%rowtype;d loxada_anime.media_delivery%rowtype;m loxada_anime.media_asset%rowtype;rid uuid:=gen_random_uuid();path text;
begin
 a:=loxada_anime.media_actor();
 select * into d from loxada_anime.media_delivery where id=p_delivery for update;
 if not found or d.supplier_id<>a.id or a.role not in ('licensor','production_contractor') then raise exception 'Not authorized' using errcode='42501';end if;
 perform loxada_anime.media_scope(d.commitment_id);
 if d.state<>'draft' then raise exception 'Delivery is not editable' using errcode='22023';end if;
 if p_key is null or length(coalesce(btrim(p_label),'')) not between 1 and 120 or p_bytes is null or p_bytes not between 1 and 52428800 or not coalesce(case p_kind when 'video' then p_mime in ('video/mp4','video/webm') when 'thumbnail' then p_mime in ('image/jpeg','image/png','image/webp') when 'audio' then p_mime in ('audio/mpeg','audio/mp4','audio/ogg','audio/wav') when 'subtitle' then p_mime='text/vtt' else false end,false) then raise exception 'Unsupported file type or size' using errcode='22023';end if;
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
-- RLS predicate: an exact reserved path; no arbitrary path, anonymous or subscriber access.
create function public.anime_storage_access(p_path text,p_write boolean) returns boolean
language sql stable security definer set search_path=pg_catalog as $$
 select exists(select 1 from loxada_anime.media_asset m join loxada_anime.media_delivery d on d.id=m.delivery_id join loxada_anime.supply_commitment c on c.id=d.commitment_id join loxada_anime.account a on a.auth_id=loxada_enrollment.subject() and a.active
 where m.object_path=p_path and ((a.id=d.supplier_id and a.role=c.scope->>'supplier_role' and (not p_write or (d.state='draft' and m.object_id is null))) or (not p_write and a.role='administrator' and d.state<>'draft')))
$$;
revoke all on function public.anime_storage_access(text,boolean) from public,anon,authenticated;
grant execute on function public.anime_storage_access(text,boolean) to authenticated;
create policy anime_supply_insert on storage.objects for insert to authenticated with check(bucket_id='anime-supply' and public.anime_storage_access(name,true));
create policy anime_supply_select on storage.objects for select to authenticated using(bucket_id='anime-supply' and public.anime_storage_access(name,false));
-- No client UPDATE or DELETE. Storage object versions remain stable for review.
create function public.anime_submit_delivery(p_delivery uuid,p_key uuid,p_metadata jsonb) returns uuid
language plpgsql security definer set search_path=pg_catalog as $$
declare a loxada_anime.account%rowtype;d loxada_anime.media_delivery%rowtype;m loxada_anime.media_asset%rowtype;o storage.objects%rowtype;
begin
 a:=loxada_anime.media_actor();
 select * into d from loxada_anime.media_delivery where id=p_delivery for update;
 if not found or d.supplier_id<>a.id or a.role not in ('licensor','production_contractor') then raise exception 'Not authorized' using errcode='42501';end if;
 perform loxada_anime.media_scope(d.commitment_id);
 if d.submit_key=p_key then if d.metadata is distinct from p_metadata then raise exception 'Changed submission' using errcode='22023';end if;return d.id;end if;
 if d.state<>'draft' or p_key is null or jsonb_typeof(p_metadata) is distinct from 'object' or p_metadata-array['episode_title','synopsis','track_manifest','delivery_notes']<>'{}'::jsonb or not(p_metadata ?& array['episode_title','synopsis','track_manifest','delivery_notes']) then raise exception 'Invalid delivery metadata' using errcode='22023';end if;
 if exists(select 1 from jsonb_each(p_metadata) t(k,v) where jsonb_typeof(v)<>'string' or length(btrim(v#>>'{}')) not between 1 and 4000) then raise exception 'Complete metadata and actual track manifest required' using errcode='22023';end if;
 if not exists(select 1 from loxada_anime.media_asset where delivery_id=d.id and kind='video') or not exists(select 1 from loxada_anime.media_asset where delivery_id=d.id and kind='thumbnail') then raise exception 'Video and thumbnail required' using errcode='22023';end if;
 for m in select * from loxada_anime.media_asset where delivery_id=d.id order by id for update loop
  select * into o from storage.objects where bucket_id='anime-supply' and name=m.object_path and archived_at is null and not coalesce(is_delete_marker,false);
  if not found or o.metadata->>'mimetype' is distinct from m.expected_mime or coalesce(o.metadata->>'size','')!~'^[0-9]+$' or (o.metadata->>'size')::numeric is distinct from m.expected_bytes::numeric then raise exception 'Missing or mismatched uploaded asset: %',m.label using errcode='22023';end if;
  update loxada_anime.media_asset set object_id=o.id,observed_mime=o.metadata->>'mimetype',observed_bytes=(o.metadata->>'size')::bigint,verified_at=clock_timestamp() where id=m.id;
 end loop;
 update loxada_anime.media_delivery set state='submitted',submitted_at=clock_timestamp(),submit_key=p_key,metadata=p_metadata where id=d.id;
 return d.id;
end $$;
create function public.anime_inspect_delivery(p_delivery uuid,p_key uuid,p_decision text,p_findings text) returns uuid
language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;d loxada_anime.media_delivery%rowtype;c loxada_anime.supply_commitment%rowtype;prior loxada_anime.media_inspection%rowtype;manifest jsonb;rid uuid;
begin
 a:=loxada_link.require_operator();
 select * into d from loxada_anime.media_delivery where id=p_delivery for update;
 if not found then raise exception 'Delivery unavailable' using errcode='42501';end if;
 c:=loxada_anime.media_scope(d.commitment_id);
 select * into prior from loxada_anime.media_inspection where reviewer_id=a and operation_key=p_key;
 if found then if (prior.delivery_id,prior.decision,prior.findings) is distinct from (p_delivery,p_decision,btrim(p_findings)) then raise exception 'Changed inspection' using errcode='22023';end if;return prior.id;end if;
 if d.state<>'submitted' or p_key is null or coalesce(p_decision,'') not in ('accepted','correction_required') or length(coalesce(btrim(p_findings),'')) not between 1 and 4000 then raise exception 'Review exact submitted revision and provide findings' using errcode='22023';end if;
 if p_decision='accepted' then
  if ((c.scope#>'{terms,lines}'->(d.line_no-1))->>'rights_until')::date <= (clock_timestamp() at time zone 'Asia/Manila')::date then raise exception 'Rights window expired; resolve evidence before acceptance' using errcode='22023';end if;
  if exists(select 1 from loxada_anime.media_asset m left join storage.objects o on o.id=m.object_id and o.name=m.object_path and o.bucket_id='anime-supply' and o.archived_at is null and not coalesce(o.is_delete_marker,false) where m.delivery_id=d.id and (o.id is null or o.metadata->>'mimetype' is distinct from m.observed_mime or o.metadata->>'size' is distinct from m.observed_bytes::text)) then raise exception 'Received asset no longer matches' using errcode='22023';end if;
 end if;
 select jsonb_agg(jsonb_build_object('id',id,'kind',kind,'label',label,'object_id',object_id,'bytes',observed_bytes,'mime',observed_mime) order by id) into manifest from loxada_anime.media_asset where delivery_id=d.id;
 insert into loxada_anime.media_inspection(delivery_id,reviewer_id,operation_key,decision,findings,manifest) values(d.id,a,p_key,p_decision,btrim(p_findings),manifest) returning id into rid;
 update loxada_anime.media_delivery set state=p_decision where id=d.id;
 return rid;
end $$;
create function public.anime_deliveries(p_commitment uuid) returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare a loxada_anime.account%rowtype;c loxada_anime.supply_commitment%rowtype;
begin
 a:=loxada_anime.media_actor();c:=loxada_anime.media_scope(p_commitment);
 return jsonb_build_object('commitment_id',c.id,'inquiry_id',c.inquiry_id,'lines',c.scope#>'{terms,lines}','deliveries',coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'line_no',d.line_no,'revision',d.revision,'state',d.state,'metadata',d.metadata,'submitted_at',d.submitted_at,'inspection',(select jsonb_build_object('decision',i.decision,'findings',i.findings,'created_at',i.created_at) from loxada_anime.media_inspection i where i.delivery_id=d.id),'assets',coalesce((select jsonb_agg(jsonb_build_object('id',m.id,'kind',m.kind,'label',m.label,'path',m.object_path,'expected_bytes',m.expected_bytes,'expected_mime',m.expected_mime,'operation_key',m.operation_key,'uploaded',exists(select 1 from storage.objects o where o.bucket_id='anime-supply' and o.name=m.object_path and o.archived_at is null and not coalesce(o.is_delete_marker,false))) order by m.created_at,m.id) from loxada_anime.media_asset m where m.delivery_id=d.id),'[]'::jsonb)) order by d.line_no,d.revision) from loxada_anime.media_delivery d where d.commitment_id=c.id and (a.role<>'administrator' or d.state<>'draft')),'[]'::jsonb));
end $$;
revoke all on function loxada_anime.media_actor(),loxada_anime.media_scope(uuid) from public,anon,authenticated;
revoke all on function public.anime_begin_delivery(uuid,integer,uuid),public.anime_stage_asset(uuid,uuid,text,text,text,bigint),public.anime_submit_delivery(uuid,uuid,jsonb),public.anime_inspect_delivery(uuid,uuid,text,text),public.anime_deliveries(uuid) from public,anon,authenticated;
grant execute on function public.anime_begin_delivery(uuid,integer,uuid),public.anime_stage_asset(uuid,uuid,text,text,text,bigint),public.anime_submit_delivery(uuid,uuid,jsonb),public.anime_inspect_delivery(uuid,uuid,text,text),public.anime_deliveries(uuid) to authenticated;
