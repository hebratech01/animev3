-- Anime local CMD10 foundation. I02 exact intent/hold contract; no grant synthesized.
do $$ begin if loxada_link.identity() is distinct from 'anime-v3-classroom' then raise exception 'Wrong department';end if;end $$;
create table loxada_anime.rights_review(
 id uuid primary key default gen_random_uuid(),
 inquiry_id uuid not null,
 quote_no bigint not null,
 line_no integer not null check(line_no>0),
 reviewer_id uuid not null references loxada_anime.account(id),
 operation_key uuid not null,
 decision text not null check(decision in ('verified','rejected')),
 evidence_reference text not null check(length(btrim(evidence_reference)) between 1 and 2000),
 findings text not null check(length(btrim(findings)) between 1 and 4000),
 reviewed_at timestamptz not null default clock_timestamp(),
 unique(inquiry_id,reviewer_id,operation_key),
 foreign key(inquiry_id,quote_no) references loxada_anime.negotiation_event(inquiry_id,event_no)
);
create table loxada_anime.acquisition_intent(
 id uuid primary key default gen_random_uuid(),
 inquiry_id uuid not null,
 quote_no bigint not null,
 agreement_no bigint not null,
 prepared_by uuid not null references loxada_anime.account(id),
 operation_key uuid not null,
 scope jsonb not null,
 evidence_hash text not null check(evidence_hash~'^[0-9a-f]{64}$'),
 amount_minor bigint not null check(amount_minor>0),
 quote_valid_until timestamptz not null,
 state text not null default 'prepared' check(state in ('prepared','sent','cancel_requested','bound','never_bound')),
 created_at timestamptz not null default clock_timestamp(),
 unique(inquiry_id,prepared_by,operation_key),
 foreign key(inquiry_id,quote_no) references loxada_anime.negotiation_event(inquiry_id,event_no),
 foreign key(inquiry_id,agreement_no) references loxada_anime.negotiation_event(inquiry_id,event_no)
);
create unique index anime_one_unresolved_intent on loxada_anime.acquisition_intent(inquiry_id) where state in ('prepared','sent','cancel_requested','bound');
create table loxada_anime.acquisition_grant(
 hold_id uuid primary key,
 intent_id uuid not null unique references loxada_anime.acquisition_intent(id),
 evidence_hash text not null,
 amount_minor bigint not null,
 expires_at timestamptz not null,
 received_at timestamptz not null default clock_timestamp(),
 payload jsonb not null
);
create table loxada_anime.supply_commitment(
 id uuid primary key default gen_random_uuid(),
 inquiry_id uuid not null unique references loxada_anime.supply_inquiry(id),
 intent_id uuid not null unique references loxada_anime.acquisition_intent(id),
 hold_id uuid not null unique references loxada_anime.acquisition_grant(hold_id),
 bound_by uuid not null references loxada_anime.account(id),
 bound_at timestamptz not null default clock_timestamp(),
 scope jsonb not null,
 evidence_hash text not null,
 amount_minor bigint not null check(amount_minor>0)
);
alter table loxada_anime.rights_review enable row level security;
alter table loxada_anime.acquisition_intent enable row level security;
alter table loxada_anime.acquisition_grant enable row level security;
alter table loxada_anime.supply_commitment enable row level security;
revoke all on loxada_anime.rights_review,loxada_anime.acquisition_intent,loxada_anime.acquisition_grant,loxada_anime.supply_commitment from public,anon,authenticated;
-- One inquiry lock serializes all commercial state transitions.
create function loxada_anime.current_agreement(p_inquiry uuid) returns loxada_anime.negotiation_event
language plpgsql set search_path=pg_catalog as $$
declare st loxada_anime.negotiation_event%rowtype;
begin
 select * into st from loxada_anime.negotiation_event where inquiry_id=p_inquiry and kind<>'message' order by event_no desc limit 1;
 if st.kind is distinct from 'agree' then raise exception 'Current preliminary terms must be agreed' using errcode='22023';end if;
 return st;
end $$;
create function loxada_anime.acquisition_snapshot(p_inquiry uuid) returns jsonb
language plpgsql set search_path=pg_catalog as $$
declare q loxada_anime.supply_inquiry%rowtype; st loxada_anime.negotiation_event%rowtype; o loxada_anime.negotiation_event%rowtype; review loxada_anime.rights_review%rowtype; reviews jsonb:='[]'; n integer; total bigint;
begin
 select * into strict q from loxada_anime.supply_inquiry where id=p_inquiry;
 if not exists(select 1 from loxada_anime.account where id=q.supplier_id and active and role=q.supplier_role) then raise exception 'Supplier unavailable' using errcode='42501';end if;
 st:=loxada_anime.current_agreement(p_inquiry);
 select * into strict o from loxada_anime.negotiation_event where inquiry_id=p_inquiry and event_no=st.quote_no and kind='offer';
 total:=loxada_anime.validate_quote(o.payload);
 if o.actor_role=st.actor_role or not exists(select 1 from loxada_anime.account where id=o.actor_id and active and role=o.actor_role) or not exists(select 1 from loxada_anime.account where id=st.actor_id and active and role=st.actor_role) then raise exception 'Agreement parties unavailable' using errcode='42501';end if;
 for n in 1..jsonb_array_length(o.payload->'lines') loop
  select * into review from loxada_anime.rights_review where inquiry_id=p_inquiry and quote_no=o.event_no and line_no=n order by reviewed_at desc,id desc limit 1;
  if review.decision is distinct from 'verified' then raise exception 'Each exact episode requires verified rights review' using errcode='22023';end if;
  if ((o.payload->'lines'->(n-1))->>'rights_until')::date <= (clock_timestamp() at time zone 'Asia/Manila')::date then raise exception 'Rights window expired' using errcode='22023';end if;
  reviews:=reviews||jsonb_build_array(jsonb_build_object('line_no',n,'review_id',review.id,'reviewer_id',review.reviewer_id,'evidence_reference',review.evidence_reference,'findings',review.findings));
 end loop;
 return jsonb_build_object('inquiry_id',q.id,'supplier_id',q.supplier_id,'supplier_role',q.supplier_role,'quote_no',o.event_no,'agreement_no',st.event_no,'proposer_id',o.actor_id,'agreed_by',st.actor_id,'terms',o.payload,'reviews',reviews,'amount_minor',total::text,'currency','PHP');
end $$;
create function public.anime_review_rights(p_inquiry uuid,p_quote bigint,p_line integer,p_key uuid,p_decision text,p_evidence text,p_findings text)
returns uuid language plpgsql security definer set search_path=pg_catalog as $$
declare actor uuid; st loxada_anime.negotiation_event%rowtype; o loxada_anime.negotiation_event%rowtype; prior loxada_anime.rights_review%rowtype; rid uuid;
begin
 actor:=loxada_link.require_operator();
 perform 1 from loxada_anime.supply_inquiry where id=p_inquiry for update;
 if not found then raise exception 'Request unavailable' using errcode='42501';end if;
 select * into prior from loxada_anime.rights_review where inquiry_id=p_inquiry and reviewer_id=actor and operation_key=p_key;
 if found then
  if (prior.quote_no,prior.line_no,prior.decision,prior.evidence_reference,prior.findings) is distinct from (p_quote,p_line,p_decision,btrim(p_evidence),btrim(p_findings)) then raise exception 'Operation key reused' using errcode='22023';end if;return prior.id;
 end if;
 if exists(select 1 from loxada_anime.supply_commitment where inquiry_id=p_inquiry) then raise exception 'Binding already completed' using errcode='22023';end if;
 st:=loxada_anime.current_agreement(p_inquiry);
 if st.quote_no is distinct from p_quote then raise exception 'Quotation changed' using errcode='40001';end if;
 select * into strict o from loxada_anime.negotiation_event where inquiry_id=p_inquiry and event_no=p_quote and kind='offer';
 if (o.payload->>'valid_until')::timestamptz<=clock_timestamp() then raise exception 'Quotation expired' using errcode='22023';end if;
 if p_key is null or p_line is null or p_line not between 1 and jsonb_array_length(o.payload->'lines') or coalesce(p_decision,'') not in ('verified','rejected') or length(coalesce(btrim(p_evidence),'')) not between 1 and 2000 or length(coalesce(btrim(p_findings),'')) not between 1 and 4000 then raise exception 'Complete evidence reference and review findings required' using errcode='22023';end if;
 insert into loxada_anime.rights_review(inquiry_id,quote_no,line_no,reviewer_id,operation_key,decision,evidence_reference,findings) values(p_inquiry,p_quote,p_line,actor,p_key,p_decision,btrim(p_evidence),btrim(p_findings)) returning id into rid;
 return rid;
end $$;
create function public.anime_prepare_acquisition(p_inquiry uuid,p_quote bigint,p_key uuid) returns uuid
language plpgsql security definer set search_path=pg_catalog as $$
declare actor uuid; s jsonb; old loxada_anime.acquisition_intent%rowtype; rid uuid;
begin
 actor:=loxada_link.require_operator();
 perform 1 from loxada_anime.supply_inquiry where id=p_inquiry for update;
 if not found then raise exception 'Request unavailable' using errcode='42501';end if;
 if p_key is null then raise exception 'Operation key required' using errcode='22023';end if;
 select * into old from loxada_anime.acquisition_intent where inquiry_id=p_inquiry and prepared_by=actor and operation_key=p_key;
 if found then if old.quote_no is distinct from p_quote then raise exception 'Operation key reused' using errcode='22023';end if;return old.id;end if;
 s:=loxada_anime.acquisition_snapshot(p_inquiry);
 if (s->>'quote_no')::bigint is distinct from p_quote then raise exception 'Quotation changed' using errcode='40001';end if;
 if exists(select 1 from loxada_anime.acquisition_intent where inquiry_id=p_inquiry and state in ('prepared','sent','cancel_requested','bound')) then raise exception 'Resolve existing acquisition first' using errcode='22023';end if;
 insert into loxada_anime.acquisition_intent(inquiry_id,quote_no,agreement_no,prepared_by,operation_key,scope,evidence_hash,amount_minor,quote_valid_until)
 values(p_inquiry,p_quote,(s->>'agreement_no')::bigint,actor,p_key,s,encode(sha256(convert_to(s::text,'UTF8')),'hex'),(s->>'amount_minor')::bigint,(s#>>'{terms,valid_until}')::timestamptz) returning id into rid;
 return rid;
end $$;
-- Pending local preparations can be explicitly abandoned without a remote hold.
-- Once sent, cancellation remains unresolved until signed terminal reconciliation.
create function public.anime_cancel_acquisition(p_intent uuid) returns text
language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid; i loxada_anime.acquisition_intent%rowtype;
begin
 a:=loxada_link.require_operator();
 select * into i from loxada_anime.acquisition_intent where id=p_intent;
 if not found then raise exception 'Intent unavailable' using errcode='42501';end if;
 perform 1 from loxada_anime.supply_inquiry where id=i.inquiry_id for update;
 select * into strict i from loxada_anime.acquisition_intent where id=p_intent for update;
 if i.state='prepared' then update loxada_anime.acquisition_intent set state='never_bound' where id=i.id;return 'never_bound';end if;
 if i.state='sent' then update loxada_anime.acquisition_intent set state='cancel_requested' where id=i.id;return 'cancel_requested';end if;
 if i.state in ('never_bound','cancel_requested') then return i.state;end if;
 raise exception 'Bound agreement requires authorized termination' using errcode='22023';
end $$;
-- Guard against new commercial versions while a hold may exist.
create function loxada_anime.guard_acquisition_negotiation() returns trigger language plpgsql set search_path=pg_catalog as $$
begin
 if new.kind<>'message' and exists(select 1 from loxada_anime.acquisition_intent where inquiry_id=new.inquiry_id and state in ('prepared','sent','cancel_requested','bound')) then raise exception 'Resolve current acquisition before changing terms' using errcode='22023';end if;
 return new;
end $$;
create trigger anime_acquisition_negotiation_guard before insert on loxada_anime.negotiation_event for each row execute function loxada_anime.guard_acquisition_negotiation();
create function public.anime_acquisition_status(p_inquiry uuid) returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare actor loxada_anime.account%rowtype; q loxada_anime.supply_inquiry%rowtype; i loxada_anime.acquisition_intent%rowtype;
begin
 select * into actor from loxada_anime.account where auth_id=loxada_enrollment.subject() and active;
 select * into q from loxada_anime.supply_inquiry where id=p_inquiry;
 if actor.id is null or q.id is null or (actor.role<>'administrator' and (actor.id<>q.supplier_id or actor.role<>q.supplier_role)) then raise exception 'Not authorized' using errcode='42501';end if;
 select * into i from loxada_anime.acquisition_intent where inquiry_id=q.id order by created_at desc,id desc limit 1;
 return jsonb_build_object('intent',case when i.id is null then null else jsonb_build_object('id',i.id,'quote_no',i.quote_no,'amount_minor',i.amount_minor::text,'state',i.state,'valid_until',i.quote_valid_until,'evidence_hash',i.evidence_hash) end,
 'reviews',case when actor.role<>'administrator' then '[]'::jsonb else coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'quote_no',r.quote_no,'line_no',r.line_no,'decision',r.decision,'evidence_reference',r.evidence_reference,'findings',r.findings,'reviewed_at',r.reviewed_at) order by r.reviewed_at,r.id) from loxada_anime.rights_review r where r.inquiry_id=q.id),'[]'::jsonb) end,
 'commitment',(select jsonb_build_object('id',c.id,'bound_at',c.bound_at,'amount_minor',c.amount_minor::text) from loxada_anime.supply_commitment c where c.inquiry_id=q.id),
 'transport_ready',exists(select 1 from loxada_link.peer_key where peer='hq-v3-classroom' and direction='send' and enabled and valid_from<=statement_timestamp() and valid_until>statement_timestamp() and capabilities @> array['anime.authority.intent','anime.authority.terminal']::text[]) and exists(select 1 from loxada_link.peer_key where peer='hq-v3-classroom' and direction='receive' and enabled and valid_from<=statement_timestamp() and valid_until>statement_timestamp() and 'anime.authority.grant'=any(capabilities)));
end $$;
revoke all on function loxada_anime.current_agreement(uuid),loxada_anime.acquisition_snapshot(uuid),loxada_anime.guard_acquisition_negotiation() from public,anon,authenticated;
revoke all on function public.anime_review_rights(uuid,bigint,integer,uuid,text,text,text),public.anime_prepare_acquisition(uuid,bigint,uuid),public.anime_cancel_acquisition(uuid),public.anime_acquisition_status(uuid) from public,anon,authenticated;
grant execute on function public.anime_review_rights(uuid,bigint,integer,uuid,text,text,text),public.anime_prepare_acquisition(uuid,bigint,uuid),public.anime_cancel_acquisition(uuid),public.anime_acquisition_status(uuid) to authenticated;
