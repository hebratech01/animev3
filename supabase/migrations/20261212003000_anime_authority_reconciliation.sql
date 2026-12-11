do $$ begin if loxada_link.identity() is distinct from 'anime-v3-classroom' then raise exception 'Wrong department';end if;end $$;
-- A never-bound local tombstone cannot free the next intent while HQ acknowledgement is unknown.
create function loxada_anime.guard_acquisition_reconciliation() returns trigger language plpgsql set search_path=pg_catalog as $$
begin
 if exists(select 1 from loxada_anime.acquisition_intent i join loxada_anime.acquisition_grant g on g.intent_id=i.id
  where i.inquiry_id=new.inquiry_id and i.state='never_bound' and not exists(select 1 from loxada_link.job j where j.peer='hq-v3-classroom' and j.operation='anime.authority.terminal' and j.effect_key=i.id::text and j.state='done' and j.last_status='accepted')) then raise exception 'Previous Headquarters hold reconciliation is outstanding' using errcode='55000';end if;
 return new;
end $$;
create trigger anime_reconcile_previous_hold before insert on loxada_anime.acquisition_intent for each row execute function loxada_anime.guard_acquisition_reconciliation();
revoke all on function loxada_anime.guard_acquisition_reconciliation() from public,anon,authenticated;
create or replace function public.anime_acquisition_status(p_inquiry uuid) returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare actor loxada_anime.account%rowtype; q loxada_anime.supply_inquiry%rowtype; i loxada_anime.acquisition_intent%rowtype; g loxada_anime.acquisition_grant%rowtype;
begin
 select * into actor from loxada_anime.account where auth_id=loxada_enrollment.subject() and active;
 select * into q from loxada_anime.supply_inquiry where id=p_inquiry;
 if actor.id is null or q.id is null or (actor.role<>'administrator' and (actor.id<>q.supplier_id or actor.role<>q.supplier_role)) then raise exception 'Not authorized' using errcode='42501';end if;
 select * into i from loxada_anime.acquisition_intent where inquiry_id=q.id order by created_at desc,id desc limit 1;
 select * into g from loxada_anime.acquisition_grant where intent_id=i.id;
 return jsonb_build_object('intent',case when i.id is null then null else jsonb_build_object('id',i.id,'quote_no',i.quote_no,'amount_minor',i.amount_minor::text,'state',i.state,'valid_until',i.quote_valid_until,'evidence_hash',i.evidence_hash,
 'grant_expires_at',g.expires_at,'grant_received',g.hold_id is not null,'grant_current',g.expires_at>statement_timestamp(),'terminal_acknowledged',exists(select 1 from loxada_link.job j where j.peer='hq-v3-classroom' and j.operation='anime.authority.terminal' and j.effect_key=i.id::text and j.state='done' and j.last_status='accepted')) end,
 'reviews',case when actor.role<>'administrator' then '[]'::jsonb else coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'quote_no',r.quote_no,'line_no',r.line_no,'decision',r.decision,'evidence_reference',r.evidence_reference,'findings',r.findings,'reviewed_at',r.reviewed_at) order by r.reviewed_at,r.id) from loxada_anime.rights_review r where r.inquiry_id=q.id),'[]'::jsonb) end,
 'commitment',(select jsonb_build_object('id',c.id,'bound_at',c.bound_at,'amount_minor',c.amount_minor::text) from loxada_anime.supply_commitment c where c.inquiry_id=q.id),
 'transport_ready',actor.role='administrator' and exists(select 1 from loxada_link.peer_key where peer='hq-v3-classroom' and direction='send' and enabled and valid_from<=statement_timestamp() and valid_until>statement_timestamp() and capabilities @> array['anime.authority.intent','anime.authority.terminal']::text[]) and exists(select 1 from loxada_link.peer_key where peer='hq-v3-classroom' and direction='receive' and enabled and valid_from<=statement_timestamp() and valid_until>statement_timestamp() and 'anime.authority.grant'=any(capabilities)));
end $$;
revoke all on function public.anime_acquisition_status(uuid) from public,anon,authenticated;
grant execute on function public.anime_acquisition_status(uuid) to authenticated;
