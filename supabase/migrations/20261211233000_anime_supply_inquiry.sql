-- FR-12 / FR-AN02 / FR-AN04 / CMD09: nonbinding direct inquiry only.
-- No contract, rights, authority, payment or release is established by an inquiry.
do $$ begin
 if loxada_link.identity() is distinct from 'anime-v3-classroom' then raise exception 'Wrong department'; end if;
end $$;
create table loxada_anime.supply_inquiry (
 id uuid primary key default gen_random_uuid(),
 administrator_id uuid not null references loxada_anime.account(id),
 supplier_id uuid not null references loxada_anime.account(id),
 supplier_role text not null check(supplier_role in ('licensor','production_contractor')),
 operation_key uuid not null,
 subject text not null check(length(btrim(subject)) between 1 and 160),
 requested_scope text not null check(length(btrim(requested_scope)) between 1 and 6000),
 created_at timestamptz not null default clock_timestamp(),
 unique(administrator_id,operation_key)
);
alter table loxada_anime.supply_inquiry enable row level security;
revoke all on loxada_anime.supply_inquiry from public,anon,authenticated;
create function public.anime_open_inquiry(p_supplier uuid,p_key uuid,p_subject text,p_scope text)
returns uuid language plpgsql security definer set search_path=pg_catalog as $$
declare actor uuid; supplier_role_value text; prior loxada_anime.supply_inquiry%rowtype; result_id uuid;
begin
 actor:=loxada_link.require_operator();
 if p_supplier is null or p_key is null or p_subject is null or p_scope is null or length(btrim(p_subject)) not between 1 and 160 or length(btrim(p_scope)) not between 1 and 6000 then
  raise exception 'Invalid inquiry' using errcode='22023';
 end if;
 select * into prior from loxada_anime.supply_inquiry where administrator_id=actor and operation_key=p_key;
 if found then
  if prior.supplier_id is distinct from p_supplier or prior.subject is distinct from btrim(p_subject) or prior.requested_scope is distinct from btrim(p_scope) then raise exception 'Inquiry key already used with different details' using errcode='22023'; end if;
  return prior.id;
 end if;
 select role into supplier_role_value from loxada_anime.account where id=p_supplier and active and role in ('licensor','production_contractor') for share;
 if not found then raise exception 'Supplier unavailable' using errcode='42501'; end if;
 insert into loxada_anime.supply_inquiry(administrator_id,supplier_id,supplier_role,operation_key,subject,requested_scope)
 values(actor,p_supplier,supplier_role_value,p_key,btrim(p_subject),btrim(p_scope)) returning id into result_id;
 return result_id;
end $$;
create function public.anime_inquiries()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare actor loxada_anime.account%rowtype;
begin
 select * into actor from loxada_anime.account where auth_id=loxada_enrollment.subject() and active;
 if not found or actor.role not in ('administrator','licensor','production_contractor') then raise exception 'Not authorized' using errcode='42501'; end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',q.id,'supplier',s.display_name,'supplier_role',q.supplier_role,'subject',q.subject,'requested_scope',q.requested_scope,'created_at',q.created_at) order by q.created_at desc,q.id)
 from loxada_anime.supply_inquiry q join loxada_anime.account s on s.id=q.supplier_id
 where actor.role='administrator' or (q.supplier_id=actor.id and q.supplier_role=actor.role)),'[]'::jsonb);
end $$;
revoke all on function public.anime_open_inquiry(uuid,uuid,text,text),public.anime_inquiries() from public,anon,authenticated;
grant execute on function public.anime_open_inquiry(uuid,uuid,text,text),public.anime_inquiries() to authenticated;
