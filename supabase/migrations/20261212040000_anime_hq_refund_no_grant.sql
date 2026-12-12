-- HQ refund decline receipt and complete Anime exceptional-operation capability preflight.
alter table loxada_anime.refund_proposal drop constraint if exists refund_proposal_state_check;
alter table loxada_anime.refund_proposal add constraint refund_proposal_state_check
 check(state in('proposed','assessed','requested','authorized','executing','confirmed','withdrawn','declined'));

create table loxada_anime.refund_hq_decision(
 proposal_id uuid primary key references loxada_anime.refund_proposal(id),
 decision_id uuid not null unique,evidence_hash text not null check(evidence_hash~'^[a-f0-9]{64}$'),
 reason text not null check(length(trim(reason)) between 1 and 4000),
 received_at timestamptz not null default clock_timestamp()
);
alter table loxada_anime.refund_hq_decision enable row level security;
revoke all on loxada_anime.refund_hq_decision from public,anon,authenticated,service_role;

create function loxada_anime.require_hq_exceptional_capabilities(p_send text[],p_receive text[]) returns void
language plpgsql security definer set search_path=pg_catalog as $$
begin
 if not exists(select 1 from loxada_link.peer_key k where k.peer='hq-v3-classroom' and k.direction='send' and k.enabled
  and k.valid_from<=clock_timestamp() and k.valid_until>clock_timestamp() and k.capabilities @> p_send)
 or not exists(select 1 from loxada_link.peer_key k where k.peer='hq-v3-classroom' and k.direction='receive' and k.enabled
  and k.valid_from<=clock_timestamp() and k.valid_until>clock_timestamp() and k.capabilities @> p_receive) then
  raise exception 'HQ exceptional authority transport is not fully configured' using errcode='55000';
 end if;
end $$;
revoke all on function loxada_anime.require_hq_exceptional_capabilities(text[],text[]) from public,anon,authenticated,service_role;

create function loxada_anime.receive_refund_no_grant(p jsonb) returns jsonb
language plpgsql set search_path=pg_catalog as $$
declare k uuid:=(p->>'proposal_id')::uuid;d uuid:=(p->>'decision_id')::uuid;
 r loxada_anime.refund_proposal%rowtype;x loxada_anime.refund_assessment%rowtype;
 existing loxada_anime.refund_hq_decision%rowtype;
begin
 if jsonb_typeof(p) is distinct from 'object' or (select count(*) from jsonb_object_keys(p))<>4
  or not(p ?& array['proposal_id','evidence_hash','decision_id','reason'])
  or k is null or d is null or coalesce(p->>'evidence_hash','')!~'^[a-f0-9]{64}$'
  or coalesce(length(btrim(p->>'reason')),0) not between 1 and 4000 then
  raise exception 'Invalid HQ refund decline';end if;
 select * into existing from loxada_anime.refund_hq_decision where proposal_id=k;
 if found then
  if (existing.decision_id,existing.evidence_hash,existing.reason) is distinct from (d,p->>'evidence_hash',btrim(p->>'reason')) then raise exception 'Refund decline replay conflict';end if;
  return jsonb_build_object('status','accepted','proposal_id',k,'decision_id',d);
 end if;
 select * into strict r from loxada_anime.refund_proposal where id=k for update;
 select * into strict x from loxada_anime.refund_assessment where proposal_id=k;
 if r.state<>'requested' or x.assessment_hash is distinct from p->>'evidence_hash'
  or exists(select 1 from loxada_anime.refund_grant where proposal_id=k) then
  raise exception 'Refund decline is outside the current reviewed request';end if;
 insert into loxada_anime.refund_hq_decision(proposal_id,decision_id,evidence_hash,reason)
 values(k,d,p->>'evidence_hash',btrim(p->>'reason'));
 update loxada_anime.refund_proposal set state='declined' where id=k;
 update loxada_anime.support_case set state='investigating',revision=revision+1,updated_at=clock_timestamp() where id=r.case_id;
 insert into loxada_anime.support_event(case_id,actor_id,kind,message,internal)
 values(r.case_id,r.proposer,'refund_declined','Headquarters declined this exact refund request: '||btrim(p->>'reason'),true);
 return jsonb_build_object('status','accepted','proposal_id',k,'decision_id',d);
end $$;
revoke all on function loxada_anime.receive_refund_no_grant(jsonb) from public,anon,authenticated,service_role;

create or replace function public.anime_refund_request(p_proposal uuid) returns uuid
language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;p loxada_anime.refund_proposal%rowtype;c loxada_anime.support_case%rowtype;
 x loxada_anime.refund_assessment%rowtype;j uuid;
begin
 a:=loxada_link.require_operator();
 perform loxada_anime.require_hq_exceptional_capabilities(
  array['anime.refund.request','anime.refund.terminal'],
  array['anime.refund.delegation','anime.refund.grant','anime.refund.no_grant']);
 select * into strict p from loxada_anime.refund_proposal where id=p_proposal;
 c:=loxada_anime.refund_lock(p.case_id);select * into strict p from loxada_anime.refund_proposal where id=p.id for update;
 select * into strict x from loxada_anime.refund_assessment where proposal_id=p.id;
 if p.state not in ('assessed','requested') or not loxada_anime.refund_current(p,c)
  or not exists(select 1 from loxada_anime.refund_delegation d join loxada_anime.account r on r.id=d.staff_id
   where d.id=x.delegation_id and d.staff_id=x.reviewer and d.revoked_at is null and d.valid_until>clock_timestamp() and r.active and r.role='administrator') then
  raise exception 'Current independent assessment required' using errcode='55000';end if;
 j:=loxada_link.enqueue('hq-v3-classroom','anime.refund.request',p.id::text,
  jsonb_build_object('proposal_id',p.id,'case_id',p.case_id,'bill_id',p.bill_id,'charge_id',p.money_id,
   'amount_minor',p.amount_minor::text,'currency',p.currency,'evidence_hash',x.assessment_hash,
   'proposer',p.proposer,'reviewer',x.reviewer,'delegation_id',x.delegation_id));
 update loxada_anime.refund_proposal set state='requested' where id=p.id;
 update loxada_anime.support_case set state='awaiting_authority',updated_at=clock_timestamp() where id=c.id;
 return j;
end $$;

create or replace function public.anime_termination_request(p_termination uuid) returns uuid
language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;t loxada_anime.contract_termination%rowtype;j uuid;
begin
 a:=loxada_link.require_operator();
 perform loxada_anime.require_hq_exceptional_capabilities(
  array['anime.termination.request'],array['anime.termination.decision']);
 select * into strict t from loxada_anime.contract_termination where id=p_termination;
 perform 1 from loxada_anime.supply_commitment where id=t.commitment_id for update;
 select * into strict t from loxada_anime.contract_termination where id=t.id for update;
 if t.state not in ('agreed','requested') or t.accepted_by is null
  or loxada_anime.termination_snapshot(t.commitment_id) is distinct from t.evidence-array['reason','proposer'] then
  raise exception 'Current mutually accepted evidence required' using errcode='55000';end if;
 j:=loxada_link.enqueue('hq-v3-classroom','anime.termination.request',t.id::text,
  jsonb_build_object('termination_id',t.id,'evidence_hash',t.evidence_hash,'accepted_by',t.accepted_by,'evidence',t.evidence));
 update loxada_anime.contract_termination set state='requested' where id=t.id;
 return j;
end $$;

create or replace function loxada_link.dispatch(p_peer text,p_operation text,p_payload jsonb) returns jsonb
language plpgsql set search_path=pg_catalog as $$
begin
 if p_operation='ping' and p_payload='{}'::jsonb then return jsonb_build_object('status','accepted','peer',loxada_link.identity());end if;
 if p_peer='hq-v3-classroom' and p_operation='anime.authority.no_grant' then return loxada_anime.receive_acquisition_no_grant(p_payload);end if;
 if p_peer='hq-v3-classroom' and p_operation='anime.authority.grant' then return loxada_anime.receive_acquisition_grant(p_payload);end if;
 if p_peer='hq-v3-classroom' and p_operation='anime.refund.delegation' then return loxada_anime.receive_refund_delegation(p_payload);end if;
 if p_peer='hq-v3-classroom' and p_operation='anime.refund.grant' then return loxada_anime.receive_refund_grant(p_payload);end if;
 if p_peer='hq-v3-classroom' and p_operation='anime.refund.no_grant' then return loxada_anime.receive_refund_no_grant(p_payload);end if;
 if p_peer='hq-v3-classroom' and p_operation='anime.termination.decision' then return loxada_anime.receive_termination_decision(p_payload);end if;
 raise exception 'operation unavailable' using errcode='22023';
end $$;

update loxada_link.peer_key
set capabilities=array(select distinct x from unnest(capabilities || array['anime.refund.request','anime.refund.terminal','anime.termination.request']::text[]) x order by x)
where peer='hq-v3-classroom' and direction='send' and enabled;
update loxada_link.peer_key
set capabilities=array(select distinct x from unnest(capabilities || array['anime.refund.delegation','anime.refund.grant','anime.refund.no_grant','anime.termination.decision']::text[]) x order by x)
where peer='hq-v3-classroom' and direction='receive' and enabled;
