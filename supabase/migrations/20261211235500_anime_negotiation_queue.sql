-- Make current negotiation state visible at request-list grain; expiry stays derived.
do $$ begin if loxada_link.identity() is distinct from 'anime-v3-classroom' then raise exception 'Wrong department';end if;end $$;
create or replace function public.anime_inquiries()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare actor loxada_anime.account%rowtype;
begin
 select * into actor from loxada_anime.account where auth_id=loxada_enrollment.subject() and active;
 if not found or actor.role not in ('administrator','licensor','production_contractor') then raise exception 'Not authorized' using errcode='42501';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',q.id,'supplier',s.display_name,'supplier_role',q.supplier_role,'subject',q.subject,'requested_scope',q.requested_scope,'created_at',q.created_at,
 'status',case when st.kind is null then 'open' when st.kind in ('offer','agree') and (o.payload->>'valid_until')::timestamptz<=statement_timestamp() then 'expired' when st.kind='agree' then 'terms_agreed' else st.kind end,
 'needs_action',s.active and ((st.kind is null and actor.role=q.supplier_role) or (st.kind='offer' and (o.payload->>'valid_until')::timestamptz>statement_timestamp() and o.actor_role<>actor.role)))
 order by q.created_at desc,q.id)
 from loxada_anime.supply_inquiry q join loxada_anime.account s on s.id=q.supplier_id
 left join lateral(select kind from loxada_anime.negotiation_event e where e.inquiry_id=q.id and e.kind<>'message' order by event_no desc limit 1) st on true
 left join lateral(select payload,actor_role from loxada_anime.negotiation_event e where e.inquiry_id=q.id and e.kind='offer' order by event_no desc limit 1) o on true
 where actor.role='administrator' or (q.supplier_id=actor.id and q.supplier_role=actor.role)),'[]'::jsonb);
end $$;
revoke all on function public.anime_inquiries() from public,anon,authenticated;
grant execute on function public.anime_inquiries() to authenticated;
create or replace function public.anime_negotiation(p_inquiry uuid) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare actor loxada_anime.account%rowtype; q loxada_anime.supply_inquiry%rowtype; state loxada_anime.negotiation_event%rowtype; offer loxada_anime.negotiation_event%rowtype;
begin
 select * into actor from loxada_anime.account where auth_id=loxada_enrollment.subject() and active;
 select * into q from loxada_anime.supply_inquiry where id=p_inquiry;
 if actor.id is null or q.id is null or (actor.role<>'administrator' and (actor.id<>q.supplier_id or actor.role<>q.supplier_role)) then raise exception 'Not authorized' using errcode='42501';end if;
 select * into state from loxada_anime.negotiation_event where inquiry_id=q.id and kind<>'message' order by event_no desc limit 1;
 select * into offer from loxada_anime.negotiation_event where inquiry_id=q.id and kind='offer' order by event_no desc limit 1;
 return jsonb_build_object('inquiry',jsonb_build_object('id',q.id,'subject',q.subject,'requested_scope',q.requested_scope,'supplier_role',q.supplier_role,'supplier',(select display_name from loxada_anime.account where id=q.supplier_id)),
 'state_no',coalesce(state.event_no,0),'status',case when state.id is null then 'open' when state.kind in ('offer','agree') and (offer.payload->>'valid_until')::timestamptz<=statement_timestamp() then 'expired' when state.kind='agree' then 'terms_agreed' else state.kind end,
 'events',coalesce((select jsonb_agg(jsonb_build_object('event_no',e.event_no,'actor_role',e.actor_role,'actor',(select display_name from loxada_anime.account where id=e.actor_id),'kind',e.kind,'quote_no',e.quote_no,'payload',e.payload,'created_at',e.created_at) order by e.event_no) from loxada_anime.negotiation_event e where e.inquiry_id=q.id),'[]'::jsonb));
end $$;
revoke all on function public.anime_negotiation(uuid) from public,anon,authenticated;
grant execute on function public.anime_negotiation(uuid) to authenticated;