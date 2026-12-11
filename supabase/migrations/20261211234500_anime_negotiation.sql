-- CMD09 / FR-12 / FR-AN02 / FR-AN04: append-only preliminary negotiation.
-- CMD10 binding is deliberately absent: no license, order, payable or release is created.
do $$ begin
 if loxada_link.identity() is distinct from 'anime-v3-classroom' then raise exception 'Wrong department'; end if;
end $$;
create table loxada_anime.negotiation_event(
 id uuid primary key default gen_random_uuid(),
 inquiry_id uuid not null references loxada_anime.supply_inquiry(id),
 event_no bigint not null check(event_no>0),
 actor_id uuid not null references loxada_anime.account(id),
 actor_role text not null check(actor_role in ('administrator','licensor','production_contractor')),
 operation_key uuid not null,
 expected_state bigint not null check(expected_state>=0),
 kind text not null check(kind in ('offer','agree','decline','withdraw','message')),
 quote_no bigint,
 payload jsonb not null,
 created_at timestamptz not null default clock_timestamp(),
 unique(inquiry_id,event_no),unique(inquiry_id,actor_id,operation_key),
 foreign key(inquiry_id,quote_no) references loxada_anime.negotiation_event(inquiry_id,event_no),
 check((kind='offer' and quote_no is null) or kind<>'offer')
);
alter table loxada_anime.negotiation_event enable row level security;
revoke all on loxada_anime.negotiation_event from public,anon,authenticated;
-- Exact offered episodes (one row per version/episode), positive integer minor-unit amounts.
-- Date windows use Manila calendar dates, exclusive rights end. Claimed evidence remains unverified.
create function loxada_anime.validate_quote(p jsonb) returns bigint
language plpgsql set search_path=pg_catalog as $$
declare l jsonb; k text; total numeric:=0; seen jsonb:='[]'; ident jsonb;
begin
 if jsonb_typeof(p) is distinct from 'object' or not (p ?& array['currency','method','valid_until','payment_terms','lines']) or p-array['currency','method','valid_until','payment_terms','lines']<>'{}'::jsonb then raise exception 'Invalid quotation fields' using errcode='22023'; end if;
 if p->>'currency' is distinct from 'PHP' or coalesce(p->>'method','') not in ('fixed_fee','per_accepted_episode') or jsonb_typeof(p->'payment_terms') is distinct from 'string' or length(btrim(p->>'payment_terms')) not between 1 and 4000 or jsonb_typeof(p->'valid_until') is distinct from 'string' or not coalesce(p->>'valid_until','')~'^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}(:[0-9]{2})?(Z|[+-][0-9]{2}:[0-9]{2})$' or (p->>'valid_until')::timestamptz<=clock_timestamp() then raise exception 'Invalid quotation terms or expiry' using errcode='22023'; end if;
 if jsonb_typeof(p->'lines') is distinct from 'array' then raise exception 'Episodes required' using errcode='22023';end if;
 if jsonb_array_length(p->'lines') not between 1 and 200 then raise exception 'Provide 1–200 exact episode lines' using errcode='22023';end if;
 for l in select value from jsonb_array_elements(p->'lines') loop
  if jsonb_typeof(l) is distinct from 'object' or not(l ?& array['work','season','episode','version','rights_holder','rights_evidence','territory','rights_from','rights_until','distribution','preview','restrictions','deliverables','audio','subtitles','delivery_due','amount_minor']) or l-array['work','season','episode','version','rights_holder','rights_evidence','territory','rights_from','rights_until','distribution','preview','restrictions','deliverables','audio','subtitles','delivery_due','amount_minor']<>'{}'::jsonb then raise exception 'Invalid episode line fields' using errcode='22023';end if;
  foreach k in array array['work','season','episode','version','rights_holder','rights_evidence','distribution','preview','restrictions','deliverables','audio','subtitles'] loop
   if jsonb_typeof(l->k) is distinct from 'string' or length(btrim(l->>k)) not between 1 and 2000 then raise exception 'Missing or invalid episode detail: %',k using errcode='22023';end if;
  end loop;
  if l->>'territory' is distinct from 'PH' then raise exception 'Unsupported territory' using errcode='22023';end if;
  foreach k in array array['rights_from','rights_until','delivery_due'] loop
   if jsonb_typeof(l->k) is distinct from 'string' or not coalesce(l->>k,'')~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'Invalid date: %',k using errcode='22023';end if;
   perform (l->>k)::date;
  end loop;
  if (l->>'rights_from')::date >= (l->>'rights_until')::date or (l->>'delivery_due')::date >= (l->>'rights_until')::date then raise exception 'Invalid rights or delivery window' using errcode='22023';end if;
  if jsonb_typeof(l->'amount_minor') is distinct from 'number' or not coalesce(l->>'amount_minor','')~'^[0-9]{1,12}$' or (l->>'amount_minor')::numeric<=0 then raise exception 'Invalid exact PHP amount' using errcode='22023';end if;
  ident:=jsonb_build_array(lower(btrim(l->>'work')),lower(btrim(l->>'season')),lower(btrim(l->>'episode')),lower(btrim(l->>'version')));
  if seen @> jsonb_build_array(ident) then raise exception 'Duplicate episode version' using errcode='22023';end if;
  seen:=seen||jsonb_build_array(ident);
  total:=total+(l->>'amount_minor')::numeric;
 end loop;
 return total::bigint;
end $$;
revoke all on function loxada_anime.validate_quote(jsonb) from public,anon,authenticated;
create function public.anime_negotiate(p_inquiry uuid,p_key uuid,p_expected bigint,p_kind text,p_payload jsonb)
returns uuid language plpgsql security definer set search_path=pg_catalog as $$
declare actor loxada_anime.account%rowtype; q loxada_anime.supply_inquiry%rowtype; prior loxada_anime.negotiation_event%rowtype; state loxada_anime.negotiation_event%rowtype; offer loxada_anime.negotiation_event%rowtype; next_no bigint; result_id uuid;
begin
 select * into actor from loxada_anime.account where auth_id=loxada_enrollment.subject() and active for share;
 if not found or actor.role not in ('administrator','licensor','production_contractor') then raise exception 'Not authorized' using errcode='42501';end if;
 select * into q from loxada_anime.supply_inquiry where id=p_inquiry for update;
 if not found or (actor.role<>'administrator' and (actor.id<>q.supplier_id or actor.role<>q.supplier_role)) then raise exception 'Not authorized' using errcode='42501';end if;
 if p_key is null or p_expected is null or p_expected<0 or coalesce(p_kind,'') not in ('offer','agree','decline','withdraw','message') or jsonb_typeof(p_payload) is distinct from 'object' then raise exception 'Invalid negotiation action' using errcode='22023';end if;
 select * into prior from loxada_anime.negotiation_event where inquiry_id=q.id and actor_id=actor.id and operation_key=p_key;
 if found then
  if (prior.expected_state,prior.kind,prior.payload) is distinct from (p_expected,p_kind,p_payload) then raise exception 'Operation key reused with changed terms' using errcode='22023';end if;
  return prior.id;
 end if;
 if not exists(select 1 from loxada_anime.account where id=q.supplier_id and active and role=q.supplier_role) then raise exception 'Supplier unavailable' using errcode='42501';end if;
 select * into state from loxada_anime.negotiation_event where inquiry_id=q.id and kind<>'message' order by event_no desc limit 1;
 select * into offer from loxada_anime.negotiation_event where inquiry_id=q.id and kind='offer' order by event_no desc limit 1;
 if p_kind<>'message' and p_expected<>coalesce(state.event_no,0) then raise exception 'Negotiation changed; review current terms' using errcode='40001';end if;
 if p_kind='offer' then
  perform loxada_anime.validate_quote(p_payload);
 elsif p_kind='message' then
  if p_payload-array['text']<>'{}'::jsonb or jsonb_typeof(p_payload->'text') is distinct from 'string' or length(btrim(p_payload->>'text')) not between 1 and 4000 then raise exception 'Message required' using errcode='22023';end if;
 else
  if p_payload-array['reason']<>'{}'::jsonb or (p_payload ? 'reason' and (jsonb_typeof(p_payload->'reason') is distinct from 'string' or length(btrim(p_payload->>'reason')) not between 1 and 2000)) then raise exception 'Invalid decision detail' using errcode='22023';end if;
  if p_kind='agree' then
   if state.kind is distinct from 'offer' or offer.actor_role=actor.role or (offer.payload->>'valid_until')::timestamptz<=clock_timestamp() then raise exception 'Only counterparty may agree to current unexpired terms' using errcode='22023';end if;
  elsif p_kind='decline' then
   if (state.id is null and actor.role='administrator') or (state.id is not null and (state.kind<>'offer' or offer.actor_role=actor.role)) then raise exception 'Cannot decline this state' using errcode='22023';end if;
  elsif p_kind='withdraw' then
   if (state.id is null and actor.role<>'administrator') or (state.id is not null and (state.kind<>'offer' or offer.actor_role<>actor.role)) then raise exception 'Cannot withdraw this state' using errcode='22023';end if;
  end if;
 end if;
 select coalesce(max(event_no),0)+1 into next_no from loxada_anime.negotiation_event where inquiry_id=q.id;
 insert into loxada_anime.negotiation_event(inquiry_id,event_no,actor_id,actor_role,operation_key,expected_state,kind,quote_no,payload)
 values(q.id,next_no,actor.id,actor.role,p_key,p_expected,p_kind,case when p_kind='offer' then null else offer.event_no end,p_payload) returning id into result_id;
 return result_id;
end $$;
create function public.anime_negotiation(p_inquiry uuid) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare actor loxada_anime.account%rowtype; q loxada_anime.supply_inquiry%rowtype; state loxada_anime.negotiation_event%rowtype;
begin
 select * into actor from loxada_anime.account where auth_id=loxada_enrollment.subject() and active;
 select * into q from loxada_anime.supply_inquiry where id=p_inquiry;
 if actor.id is null or q.id is null or (actor.role<>'administrator' and (actor.id<>q.supplier_id or actor.role<>q.supplier_role)) then raise exception 'Not authorized' using errcode='42501';end if;
 select * into state from loxada_anime.negotiation_event where inquiry_id=q.id and kind<>'message' order by event_no desc limit 1;
 return jsonb_build_object('inquiry',jsonb_build_object('id',q.id,'subject',q.subject,'requested_scope',q.requested_scope,'supplier_role',q.supplier_role,'supplier',(select display_name from loxada_anime.account where id=q.supplier_id)),
 'state_no',coalesce(state.event_no,0),'status',case when state.id is null then 'open' when state.kind='offer' and (state.payload->>'valid_until')::timestamptz<=statement_timestamp() then 'expired' when state.kind='agree' then 'terms_agreed' else state.kind end,
 'events',coalesce((select jsonb_agg(jsonb_build_object('event_no',e.event_no,'actor_role',e.actor_role,'actor',(select display_name from loxada_anime.account where id=e.actor_id),'kind',e.kind,'quote_no',e.quote_no,'payload',e.payload,'created_at',e.created_at) order by e.event_no) from loxada_anime.negotiation_event e where e.inquiry_id=q.id),'[]'::jsonb));
end $$;
revoke all on function public.anime_negotiate(uuid,uuid,bigint,text,jsonb),public.anime_negotiation(uuid) from public,anon,authenticated;
grant execute on function public.anime_negotiate(uuid,uuid,bigint,text,jsonb),public.anime_negotiation(uuid) to authenticated;
