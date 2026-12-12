-- FR-23/CMD31/I06/I13. Initial bounded exceptional refund: whole unused confirmed classroom charge.
-- No active/fulfilled service refund, arbitrary partial adjustment, real provider payout or routine authority invented.
create table loxada_anime.refund_control(singleton boolean primary key default true check(singleton),classroom_enabled boolean not null default false,authorization_reference text,check(not classroom_enabled or length(btrim(coalesce(authorization_reference,'')))>0));
insert into loxada_anime.refund_control(singleton) values(true);
create table loxada_anime.refund_delegation(
 id uuid primary key,staff_id uuid not null references loxada_anime.account(id),evidence_hash text not null check(evidence_hash~'^[a-f0-9]{64}$'),valid_until timestamptz not null,received_at timestamptz not null default clock_timestamp(),revoked_at timestamptz
);
create table loxada_anime.refund_proposal(
 id uuid primary key default gen_random_uuid(),case_id uuid not null references loxada_anime.support_case(id),bill_id uuid not null references loxada_anime.subscription_bill(id),money_id uuid not null references loxada_anime.subscription_money(id),proposer uuid not null references loxada_anime.account(id),
 amount_minor bigint not null check(amount_minor>0),currency text not null check(currency='PHP'),case_revision bigint not null,evidence jsonb not null,evidence_hash text not null,
 created_at timestamptz not null default clock_timestamp(),state text not null default 'proposed' check(state in ('proposed','assessed','requested','authorized','executing','confirmed','withdrawn')),
 operation_key uuid not null unique
);
create unique index anime_one_active_refund on loxada_anime.refund_proposal(money_id) where state<>'withdrawn';
create table loxada_anime.refund_assessment(
 proposal_id uuid primary key references loxada_anime.refund_proposal(id),reviewer uuid not null references loxada_anime.account(id),delegation_id uuid not null references loxada_anime.refund_delegation(id),findings text not null,assessment_hash text not null,assessed_at timestamptz not null default clock_timestamp()
);
create table loxada_anime.refund_grant(
 id uuid primary key,proposal_id uuid not null unique references loxada_anime.refund_proposal(id),evidence_hash text not null,amount_minor bigint not null,currency text not null,expires_at timestamptz not null,received_at timestamptz not null default clock_timestamp()
);
create table loxada_anime.refund_execution(
 id uuid primary key default gen_random_uuid(),proposal_id uuid not null unique references loxada_anime.refund_proposal(id),grant_id uuid not null unique references loxada_anime.refund_grant(id),money_id uuid not null unique references loxada_anime.subscription_money(id),executor uuid not null references loxada_anime.account(id),
 amount_minor bigint not null,currency text not null,state text not null default 'pending' check(state in ('pending','confirmed')),requested_at timestamptz not null default clock_timestamp(),confirmed_at timestamptz,
 provider_object text unique,check((state='confirmed')=(confirmed_at is not null and provider_object is not null))
);
do $$ declare n text;begin foreach n in array array['refund_control','refund_delegation','refund_proposal','refund_assessment','refund_grant','refund_execution'] loop execute format('alter table loxada_anime.%I enable row level security',n);execute format('revoke all on loxada_anime.%I from public,anon,authenticated',n);end loop;end $$;
alter table loxada_anime.subscription_bill drop constraint subscription_bill_state_check;
alter table loxada_anime.subscription_bill add constraint subscription_bill_state_check check(state in ('pending','cancelled','paid','reconciliation','paid_unfulfilled','refunded'));
create function loxada_anime.refund_snapshot(p_bill uuid,p_money uuid) returns jsonb language sql stable set search_path=pg_catalog as $$
 select jsonb_build_object('bill',to_jsonb(b)-array['operation_key'],'money',to_jsonb(m),'charges',(select jsonb_agg(to_jsonb(x) order by x.id) from loxada_anime.subscription_money x where x.bill_id=b.id),'period',(select to_jsonb(p) from loxada_anime.subscription_period p where p.bill_id=b.id),'refunds',coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'money',r.money_id,'state',r.state,'amount',r.amount_minor) order by r.id) from loxada_anime.refund_execution r join loxada_anime.subscription_money x on x.id=r.money_id where x.bill_id=b.id),'[]'::jsonb)) from loxada_anime.subscription_bill b join loxada_anime.subscription_money m on m.bill_id=b.id where b.id=p_bill and m.id=p_money
$$;
create function loxada_anime.refund_eligible(p_bill uuid,p_money uuid) returns boolean language sql stable set search_path=pg_catalog as $$
 select exists(select 1 from loxada_anime.subscription_bill b join loxada_anime.subscription_money m on m.bill_id=b.id where b.id=p_bill and m.id=p_money and b.state in ('reconciliation','paid_unfulfilled') and m.provider='classroom' and m.currency='PHP' and (not m.allocated or (b.state='paid_unfulfilled' and not exists(select 1 from loxada_anime.subscription_period p where p.bill_id=b.id) and (select count(*) from loxada_anime.subscription_money x where x.bill_id=b.id)=1)) and not exists(select 1 from loxada_anime.refund_execution r where r.money_id=m.id))
$$;
create function loxada_anime.refund_lock(p_case uuid) returns loxada_anime.support_case language plpgsql set search_path=pg_catalog as $$
declare c loxada_anime.support_case%rowtype;begin
 select * into strict c from loxada_anime.support_case where id=p_case and context_kind='bill';
 perform 1 from loxada_anime.account where id=c.participant_id for update;
 perform 1 from loxada_anime.subscription_bill where id=c.context_id for update;
 select * into strict c from loxada_anime.support_case where id=p_case for update;return c;
end $$;
create function public.anime_refund_propose(p_case uuid,p_money uuid,p_policy text,p_reason text,p_expected bigint,p_key uuid) returns uuid language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;c loxada_anime.support_case%rowtype;m loxada_anime.subscription_money%rowtype;p loxada_anime.refund_proposal%rowtype;e jsonb;r uuid;
begin
 a:=loxada_link.require_operator();c:=loxada_anime.refund_lock(p_case);
 if p_key is null or length(coalesce(btrim(p_policy),'')) not between 1 and 2000 or length(coalesce(btrim(p_reason),'')) not between 1 and 4000 then raise exception 'Actual accepted policy and remedy evidence required' using errcode='22023';end if;
 select * into p from loxada_anime.refund_proposal where operation_key=p_key;
 if found then if (p.case_id,p.money_id,p.proposer,p.evidence->>'policy',p.evidence->>'reason') is distinct from (c.id,p_money,a,btrim(p_policy),btrim(p_reason)) then raise exception 'Changed proposal' using errcode='22023';end if;return p.id;end if;
 if c.owner_id is distinct from a or c.state<>'investigating' or c.revision is distinct from p_expected or not loxada_anime.refund_eligible(c.context_id,p_money) then raise exception 'Current eligible unused confirmed payment and assigned case required' using errcode='55000';end if;
 select * into strict m from loxada_anime.subscription_money where id=p_money;
 e:=jsonb_build_object('snapshot',loxada_anime.refund_snapshot(c.context_id,m.id),'policy',btrim(p_policy),'reason',btrim(p_reason),'case_id',c.id,'case_revision',c.revision);
 insert into loxada_anime.refund_proposal(case_id,bill_id,money_id,proposer,amount_minor,currency,case_revision,evidence,evidence_hash,operation_key) values(c.id,c.context_id,m.id,a,m.amount_minor,m.currency,c.revision,e,encode(sha256(convert_to(e::text,'UTF8')),'hex'),p_key) returning id into r;
 insert into loxada_anime.support_event(case_id,actor_id,kind,message,internal) values(c.id,a,'refund_proposed','Exact unused classroom charge proposed for independent assessment.',true);
 return r;
end $$;
create function loxada_anime.refund_current(p loxada_anime.refund_proposal,c loxada_anime.support_case) returns boolean language sql stable set search_path=pg_catalog as $$
 select c.revision=p.case_revision and c.state in ('investigating','awaiting_authority') and loxada_anime.refund_eligible(p.bill_id,p.money_id) and loxada_anime.refund_snapshot(p.bill_id,p.money_id)=p.evidence->'snapshot'
$$;
create function public.anime_refund_assess(p_proposal uuid,p_delegation uuid,p_findings text) returns uuid language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;p loxada_anime.refund_proposal%rowtype;c loxada_anime.support_case%rowtype;d loxada_anime.refund_delegation%rowtype;x loxada_anime.refund_assessment%rowtype;hash text;
begin
 a:=loxada_link.require_operator();select * into strict p from loxada_anime.refund_proposal where id=p_proposal;c:=loxada_anime.refund_lock(p.case_id);select * into strict p from loxada_anime.refund_proposal where id=p.id for update;
 if a=p.proposer or a=c.opened_by then raise exception 'Independent reviewer required' using errcode='42501';end if;
 if length(coalesce(btrim(p_findings),'')) not between 1 and 4000 then raise exception 'Assessment findings required' using errcode='22023';end if;
 select * into x from loxada_anime.refund_assessment where proposal_id=p.id;
 if found then if (x.reviewer,x.delegation_id,x.findings) is distinct from (a,p_delegation,btrim(p_findings)) then raise exception 'Changed assessment' using errcode='22023';end if;return p.id;end if;
 select * into d from loxada_anime.refund_delegation where id=p_delegation and staff_id=a and revoked_at is null and valid_until>clock_timestamp();
 if not found then raise exception 'Current HQ reviewer delegation required' using errcode='42501';end if;
 if p.state<>'proposed' or not loxada_anime.refund_current(p,c) then raise exception 'Evidence changed; reassess' using errcode='40001';end if;
 hash:=encode(sha256(convert_to(jsonb_build_object('proposal_hash',p.evidence_hash,'reviewer',a,'delegation',d.id,'findings',btrim(p_findings))::text,'UTF8')),'hex');
 insert into loxada_anime.refund_assessment(proposal_id,reviewer,delegation_id,findings,assessment_hash) values(p.id,a,d.id,btrim(p_findings),hash);
 update loxada_anime.refund_proposal set state='assessed' where id=p.id;
 return p.id;
end $$;
create function public.anime_refund_request(p_proposal uuid) returns uuid language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;p loxada_anime.refund_proposal%rowtype;c loxada_anime.support_case%rowtype;x loxada_anime.refund_assessment%rowtype;j uuid;
begin
 a:=loxada_link.require_operator();select * into strict p from loxada_anime.refund_proposal where id=p_proposal;c:=loxada_anime.refund_lock(p.case_id);select * into strict p from loxada_anime.refund_proposal where id=p.id for update;
 select * into strict x from loxada_anime.refund_assessment where proposal_id=p.id;
 if p.state not in ('assessed','requested') or not loxada_anime.refund_current(p,c) or not exists(select 1 from loxada_anime.refund_delegation d join loxada_anime.account r on r.id=d.staff_id where d.id=x.delegation_id and d.staff_id=x.reviewer and d.revoked_at is null and d.valid_until>clock_timestamp() and r.active and r.role='administrator') then raise exception 'Current independent assessment required' using errcode='55000';end if;
 j:=loxada_link.enqueue('hq-v3-classroom','anime.refund.request',p.id::text,jsonb_build_object('proposal_id',p.id,'case_id',p.case_id,'bill_id',p.bill_id,'charge_id',p.money_id,'amount_minor',p.amount_minor::text,'currency',p.currency,'evidence_hash',x.assessment_hash,'proposer',p.proposer,'reviewer',x.reviewer,'delegation_id',x.delegation_id));
 update loxada_anime.refund_proposal set state='requested' where id=p.id;
 update loxada_anime.support_case set state='awaiting_authority',updated_at=clock_timestamp() where id=c.id;
 return j;
end $$;
-- These handlers are private and reached only through existing authenticated signed peer transport.
create function loxada_anime.receive_refund_delegation(p jsonb) returns jsonb language plpgsql set search_path=pg_catalog as $$
declare d loxada_anime.refund_delegation%rowtype;k uuid:=(p->>'delegation_id')::uuid;staff uuid:=(p->>'staff_key')::uuid;expiry timestamptz:=(p->>'valid_until')::timestamptz;
begin
 if jsonb_typeof(p) is distinct from 'object' or not(p ?& array['delegation_id','staff_key','valid_until','evidence_hash']) or (select count(*) from jsonb_object_keys(p))<>4 or k is null or staff is null or expiry is null or coalesce(p->>'evidence_hash','')!~'^[a-f0-9]{64}$' then raise exception 'Invalid delegation';end if;
 select * into d from loxada_anime.refund_delegation where id=k;
 if found then if (d.staff_id,d.valid_until,d.evidence_hash) is distinct from (staff,expiry,p->>'evidence_hash') then raise exception 'Delegation conflict';end if;else
 if expiry<=clock_timestamp() or not exists(select 1 from loxada_anime.account where id=staff and active and role='administrator') then raise exception 'Invalid reviewer';end if;
 insert into loxada_anime.refund_delegation(id,staff_id,valid_until,evidence_hash) values(k,staff,expiry,p->>'evidence_hash');end if;
 return jsonb_build_object('status','accepted','delegation_id',k);
end $$;
create function loxada_anime.receive_refund_grant(p jsonb) returns jsonb language plpgsql set search_path=pg_catalog as $$
declare r loxada_anime.refund_proposal%rowtype;x loxada_anime.refund_assessment%rowtype;g loxada_anime.refund_grant%rowtype;k uuid:=(p->>'authority_id')::uuid;expiry timestamptz:=(p->>'expires_at')::timestamptz;
begin
 if jsonb_typeof(p) is distinct from 'object' or (select count(*) from jsonb_object_keys(p))<>6 or not(p ?& array['authority_id','proposal_id','evidence_hash','amount_minor','currency','expires_at']) or k is null or expiry is null then raise exception 'Invalid grant';end if;
 select * into strict r from loxada_anime.refund_proposal where id=(p->>'proposal_id')::uuid for update;
 select * into strict x from loxada_anime.refund_assessment where proposal_id=r.id;
 if (x.assessment_hash,r.amount_minor::text,r.currency) is distinct from (p->>'evidence_hash',p->>'amount_minor',p->>'currency') then raise exception 'Exact scope mismatch';end if;
 select * into g from loxada_anime.refund_grant where proposal_id=r.id;
 if found then if (g.id,g.expires_at) is distinct from (k,expiry) then raise exception 'Grant conflict';end if;else
 if r.state<>'requested' or expiry<=clock_timestamp() or not exists(select 1 from loxada_anime.refund_delegation where id=x.delegation_id and revoked_at is null and valid_until>=expiry) then raise exception 'Grant not applicable';end if;
 insert into loxada_anime.refund_grant(id,proposal_id,evidence_hash,amount_minor,currency,expires_at) values(k,r.id,x.assessment_hash,r.amount_minor,r.currency,expiry);
 update loxada_anime.refund_proposal set state='authorized' where id=r.id;end if;
 return jsonb_build_object('status','accepted','authority_id',k);
end $$;
create or replace function loxada_link.dispatch(p_peer text,p_operation text,p_payload jsonb) returns jsonb language plpgsql set search_path=pg_catalog as $$
begin
 if p_operation='ping' and p_payload='{}'::jsonb then return jsonb_build_object('status','accepted','peer',loxada_link.identity());end if;
 if p_peer='hq-v3-classroom' and p_operation='anime.authority.grant' then return loxada_anime.receive_acquisition_grant(p_payload);end if;
 if p_peer='hq-v3-classroom' and p_operation='anime.refund.delegation' then return loxada_anime.receive_refund_delegation(p_payload);end if;
 if p_peer='hq-v3-classroom' and p_operation='anime.refund.grant' then return loxada_anime.receive_refund_grant(p_payload);end if;
 raise exception 'operation unavailable' using errcode='22023';
end $$;
create or replace function loxada_link.on_result(p_job loxada_link.job,p_result jsonb) returns void language plpgsql set search_path=pg_catalog as $$
begin
 if p_job.operation='ping' and p_result->>'status'='accepted' and p_result->>'peer' is distinct from p_job.peer then raise exception 'peer response mismatch';end if;
 if p_job.operation='anime.authority.intent' and p_result->>'status'='accepted' and (p_result->>'intent_id' is distinct from p_job.payload->>'intent_id' or p_result->>'hq_intent_id' is null) then raise exception 'Intent receipt mismatch';end if;
 if p_job.operation='anime.authority.terminal' and p_result->>'status'='accepted' and (p_result->>'hold_id',p_result->>'disposition') is distinct from (p_job.payload->>'hold_id',p_job.payload->>'disposition') then raise exception 'Terminal receipt mismatch';end if;
 if p_job.operation='anime.refund.request' and p_result->>'status'='accepted' and p_result->>'proposal_id' is distinct from p_job.payload->>'proposal_id' then raise exception 'Refund receipt mismatch';end if;
 if p_job.operation='anime.refund.terminal' and p_result->>'status'='accepted' and (p_result->>'authority_id',p_result->>'disposition') is distinct from (p_job.payload->>'authority_id',p_job.payload->>'disposition') then raise exception 'Refund terminal mismatch';end if;
end $$;
create function public.anime_refund_execute(p_proposal uuid) returns uuid language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;p loxada_anime.refund_proposal%rowtype;c loxada_anime.support_case%rowtype;x loxada_anime.refund_assessment%rowtype;g loxada_anime.refund_grant%rowtype;r uuid;
begin
 a:=loxada_link.require_operator();select * into strict p from loxada_anime.refund_proposal where id=p_proposal;c:=loxada_anime.refund_lock(p.case_id);select * into strict p from loxada_anime.refund_proposal where id=p.id for update;
 select id into r from loxada_anime.refund_execution where proposal_id=p.id;if found then return r;end if;
 if not exists(select 1 from loxada_anime.refund_control where singleton and classroom_enabled) then raise exception 'Classroom refund execution disabled' using errcode='55000';end if;
 select * into strict x from loxada_anime.refund_assessment where proposal_id=p.id;
 select * into strict g from loxada_anime.refund_grant where proposal_id=p.id;
 if p.state<>'authorized' or not loxada_anime.refund_current(p,c) or g.expires_at<=clock_timestamp() or g.evidence_hash<>x.assessment_hash or not exists(select 1 from loxada_anime.refund_delegation d join loxada_anime.account u on u.id=d.staff_id where d.id=x.delegation_id and d.revoked_at is null and d.valid_until>clock_timestamp() and u.active and u.role='administrator') then raise exception 'Expired authority or changed evidence' using errcode='55000';end if;
 insert into loxada_anime.refund_execution(proposal_id,grant_id,money_id,executor,amount_minor,currency) values(p.id,g.id,p.money_id,a,p.amount_minor,p.currency) returning id into r;
 perform loxada_link.enqueue('hq-v3-classroom','anime.refund.terminal',g.id::text,jsonb_build_object('authority_id',g.id,'proposal_id',p.id,'evidence_hash',g.evidence_hash,'amount_minor',g.amount_minor::text,'currency',g.currency,'disposition','consumed','operation_id',r));
 update loxada_anime.refund_proposal set state='executing' where id=p.id;update loxada_anime.support_case set state='executing',updated_at=clock_timestamp() where id=c.id;
 return r;
end $$;
-- Classroom-only provider adapter; no caller-supplied amount, provider status or external reference.
create function public.anime_refund_confirm(p_execution uuid,p_confirm boolean) returns uuid language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;p loxada_anime.refund_proposal%rowtype;c loxada_anime.support_case%rowtype;r loxada_anime.refund_execution%rowtype;b loxada_anime.subscription_bill%rowtype;t timestamptz;
begin
 a:=loxada_link.require_operator();select * into strict r from loxada_anime.refund_execution where id=p_execution;select * into strict p from loxada_anime.refund_proposal where id=r.proposal_id;c:=loxada_anime.refund_lock(p.case_id);select * into strict r from loxada_anime.refund_execution where id=r.id for update;
 if r.state='confirmed' then return r.id;end if;
 if p_confirm is distinct from true or not exists(select 1 from loxada_anime.refund_control where singleton and classroom_enabled) then raise exception 'Explicit classroom confirmation required' using errcode='55000';end if;
 -- No material evidence change between execution intent and local simulator confirmation.
 if c.revision<>p.case_revision or (loxada_anime.refund_snapshot(p.bill_id,p.money_id)-'refunds') is distinct from (p.evidence->'snapshot'-'refunds') then raise exception 'Changed evidence; hold for reconciliation' using errcode='55000';end if;
 t:=clock_timestamp();
 update loxada_anime.refund_execution set state='confirmed',confirmed_at=t,provider_object='classroom-refund:'||r.id::text where id=r.id;
 update loxada_anime.refund_proposal set state='confirmed' where id=p.id;
 select * into strict b from loxada_anime.subscription_bill where id=p.bill_id;
 if not exists(select 1 from loxada_anime.subscription_money m where m.bill_id=b.id and not exists(select 1 from loxada_anime.refund_execution z where z.money_id=m.id and z.state='confirmed') and not(m.allocated and exists(select 1 from loxada_anime.subscription_period q where q.money_id=m.id))) then
 update loxada_anime.subscription_bill set state=case when exists(select 1 from loxada_anime.subscription_period where bill_id=b.id) then 'paid' else 'refunded' end where id=b.id;
 end if;
 update loxada_anime.support_case set state='investigating',revision=revision+1,updated_at=t where id=c.id;
 insert into loxada_anime.support_event(case_id,actor_id,kind,message) values(c.id,a,'refund_confirmed','Classroom refund confirmed for the exact original charge. Remaining obligations require verification.');
 return r.id;
end $$;
create function public.anime_refund_workspace(p_case uuid) returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare a uuid;c loxada_anime.support_case%rowtype;
begin
 a:=loxada_link.require_operator();select * into strict c from loxada_anime.support_case where id=p_case and context_kind='bill';
 return jsonb_build_object('enabled',(select classroom_enabled from loxada_anime.refund_control),'reviewers',(select count(*) from loxada_anime.account where active and role='administrator'),'delegations',coalesce((select jsonb_agg(jsonb_build_object('id',id,'valid_until',valid_until)) from loxada_anime.refund_delegation where staff_id=a and revoked_at is null and valid_until>clock_timestamp()),'[]'::jsonb),
 'charges',coalesce((select jsonb_agg(jsonb_build_object('id',m.id,'amount_minor',m.amount_minor,'currency',m.currency,'allocated',m.allocated,'eligible',loxada_anime.refund_eligible(c.context_id,m.id),'confirmed_at',m.confirmed_at)) from loxada_anime.subscription_money m where bill_id=c.context_id),'[]'::jsonb),
 'proposals',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'state',p.state,'amount_minor',p.amount_minor,'money_id',p.money_id,'proposer',p.proposer,'case_revision',p.case_revision,'policy',p.evidence->>'policy','reason',p.evidence->>'reason','reviewer',x.reviewer,'findings',x.findings,'grant_expiry',g.expires_at,'execution_id',r.id,'execution_state',r.state,'current',loxada_anime.refund_current(p,c)) order by p.created_at desc) from loxada_anime.refund_proposal p left join loxada_anime.refund_assessment x on x.proposal_id=p.id left join loxada_anime.refund_grant g on g.proposal_id=p.id left join loxada_anime.refund_execution r on r.proposal_id=p.id where p.case_id=c.id),'[]'::jsonb));
end $$;
revoke all on function loxada_anime.refund_snapshot(uuid,uuid),loxada_anime.refund_eligible(uuid,uuid),loxada_anime.refund_lock(uuid),loxada_anime.refund_current(loxada_anime.refund_proposal,loxada_anime.support_case),loxada_anime.receive_refund_delegation(jsonb),loxada_anime.receive_refund_grant(jsonb),public.anime_refund_propose(uuid,uuid,text,text,bigint,uuid),public.anime_refund_assess(uuid,uuid,text),public.anime_refund_request(uuid),public.anime_refund_execute(uuid),public.anime_refund_confirm(uuid,boolean),public.anime_refund_workspace(uuid) from public,anon,authenticated;
grant execute on function public.anime_refund_propose(uuid,uuid,text,text,bigint,uuid),public.anime_refund_assess(uuid,uuid,text),public.anime_refund_request(uuid),public.anime_refund_execute(uuid),public.anime_refund_confirm(uuid,boolean),public.anime_refund_workspace(uuid) to authenticated;
-- No peer capability changes: HQ owns coordination/activation.
