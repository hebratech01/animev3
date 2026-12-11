do $$ begin if loxada_link.identity() is distinct from 'anime-v3-classroom' then raise exception 'Wrong department';end if;end $$;
-- Corrections may explicitly reuse an intact asset from the immediately preceding rejected revision.
alter table loxada_anime.media_asset add column source_asset_id uuid references loxada_anime.media_asset(id);
alter table loxada_anime.media_asset drop constraint media_asset_object_path_key;
create unique index anime_original_asset_path on loxada_anime.media_asset(object_path) where source_asset_id is null;
create index anime_asset_path_lookup on loxada_anime.media_asset(object_path);
create function public.anime_reuse_asset(p_delivery uuid,p_source uuid,p_key uuid) returns uuid
language plpgsql security definer set search_path=pg_catalog as $$
declare a loxada_anime.account%rowtype;d loxada_anime.media_delivery%rowtype;m loxada_anime.media_asset%rowtype;old loxada_anime.media_asset%rowtype;rid uuid;
begin
 a:=loxada_anime.media_actor();
 select * into d from loxada_anime.media_delivery where id=p_delivery for update;
 if not found or d.supplier_id<>a.id or a.role not in ('licensor','production_contractor') then raise exception 'Not authorized' using errcode='42501';end if;
 perform loxada_anime.media_scope(d.commitment_id);
 if d.state<>'draft' or d.prior_id is null or p_key is null then raise exception 'No editable correction' using errcode='22023';end if;
 select * into old from loxada_anime.media_asset where delivery_id=d.id and operation_key=p_key;
 if found then if old.source_asset_id is distinct from p_source then raise exception 'Changed reuse operation' using errcode='22023';end if;return old.id;end if;
 select * into m from loxada_anime.media_asset where id=p_source and delivery_id=d.prior_id and object_id is not null and verified_at is not null;
 if not found or not exists(select 1 from storage.objects o where o.id=m.object_id and o.bucket_id='anime-supply' and o.name=m.object_path and o.archived_at is null and not coalesce(o.is_delete_marker,false) and o.metadata->>'mimetype'=m.observed_mime and o.metadata->>'size'=m.observed_bytes::text) then raise exception 'Previous asset unavailable or out of scope' using errcode='22023';end if;
 if (select count(*) from loxada_anime.media_asset where delivery_id=d.id)>=24 then raise exception 'Delivery asset limit reached' using errcode='22023';end if;
 insert into loxada_anime.media_asset(delivery_id,operation_key,kind,label,object_path,expected_mime,expected_bytes,source_asset_id,object_id,observed_mime,observed_bytes,verified_at)
 values(d.id,p_key,m.kind,m.label,m.object_path,m.expected_mime,m.expected_bytes,m.id,m.object_id,m.observed_mime,m.observed_bytes,m.verified_at) returning id into rid;
 return rid;
end $$;
create or replace function public.anime_storage_access(p_path text,p_write boolean) returns boolean
language sql stable security definer set search_path=pg_catalog as $$
 select exists(select 1 from loxada_anime.media_asset m join loxada_anime.media_delivery d on d.id=m.delivery_id join loxada_anime.supply_commitment c on c.id=d.commitment_id join loxada_anime.account a on a.auth_id=loxada_enrollment.subject() and a.active
 where m.object_path=p_path and ((a.id=d.supplier_id and a.role=c.scope->>'supplier_role' and (not p_write or (d.state='draft' and m.object_id is null and m.source_asset_id is null))) or (not p_write and a.role='administrator' and d.state<>'draft')))
$$;
revoke all on function public.anime_reuse_asset(uuid,uuid,uuid),public.anime_storage_access(text,boolean) from public,anon,authenticated;
grant execute on function public.anime_reuse_asset(uuid,uuid,uuid),public.anime_storage_access(text,boolean) to authenticated;
