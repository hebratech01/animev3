-- FR-28/CMD10/I19: completion and bounded mutually agreed termination.
do $$ begin if loxada_link.identity() is distinct from 'anime-v3-classroom' then raise exception 'Wrong department';end if;end $$;
create table loxada_anime.contract_termination(
 id uuid primary key default gen_random_uuid(),commitment_id uuid not null references loxada_anime.supply_commitment(id),
 proposer uuid not null references loxada_anime.account(id),accepted_by uuid references loxada_anime.account(id),reason text not null check(length(reason) between 1 and 4000),
 evidence jsonb not null,evidence_hash text not null,release_minor bigint not null check(release_minor>0),surviving_minor bigint not null check(surviving_minor>=0),
 state text not null default 'proposed' check(state in ('proposed','agreed','requested','effective','declined','withdrawn','stale')),
 operation_key uuid not null unique,decision_id uuid unique,decision jsonb,created_at timestamptz not null default clock_timestamp(),decided_at timestamptz,
 check((decision_id is null)=(decision is null))
);
create unique index anime_one_pending_termination on loxada_anime.contract_termination(commitment_id) where state in ('proposed','agreed','requested','effective');
create table loxada_anime.contract_completion(
 id uuid primary key default gen_random_uuid(),commitment_id uuid not null references loxada_anime.supply_commitment(id),kind text not null check(kind in ('supply_financial','closed')),evidence jsonb not null,evidence_hash text not null,
 recorded_by uuid not null references loxada_anime.account(id),findings text not null check(length(findings) between 1 and 4000),operation_key uuid not null unique,recorded_at timestamptz not null default clock_timestamp(),unique(commitment_id,kind)
);
alter table loxada_anime.contract_termination enable row level security;
alter table loxada_anime.contract_completion enable row level security;
revoke all on loxada_anime.contract_termination,loxada_anime.contract_completion from public,anon,authenticated;
create function loxada_anime.contract_open_cases(p_commitment uuid) returns integer language sql stable set search_path=pg_catalog as $$
 select count(*)::integer from loxada_anime.support_case z join loxada_anime.supply_commitment c on c.id=p_commitment where z.state<>'resolved' and ((z.context_kind='inquiry' and z.context_id=c.inquiry_id) or (z.context_kind='delivery' and exists(select 1 from loxada_anime.media_delivery d where d.id=z.context_id and d.commitment_id=c.id)))
$$;
create function loxada_anime.termination_snapshot(p_commitment uuid) returns jsonb language plpgsql stable set search_path=pg_catalog as $$
declare c loxada_anime.supply_commitment%rowtype;t jsonb;remaining jsonb;accepted jsonb;released bigint;surviving bigint;
begin
 select * into strict c from loxada_anime.supply_commitment where id=p_commitment;t:=c.scope->'terms';
 if t->>'method' is distinct from 'per_accepted_episode' or t#>>'{payment_schedule,trigger}' is distinct from 'each_accepted' or not(t#>'{payment_schedule,advance_by_line}' @> '[0]'::jsonb) or exists(select 1 from jsonb_array_elements(t#>'{payment_schedule,advance_by_line}') x where x<>'0'::jsonb) or exists(select 1 from loxada_anime.supplier_obligation where commitment_id=c.id and kind='advance') then return null;end if;
 if loxada_anime.contract_open_cases(c.id)>0 or exists(select 1 from loxada_anime.media_delivery where commitment_id=c.id and state in ('draft','submitted')) then return null;end if;
 select coalesce(jsonb_agg(jsonb_build_object('line_no',i,'amount_minor',(line->>'amount_minor')::bigint,'delivery_id',d.id,'inspection_id',ins.id) order by i) filter(where d.id is not null),'[]'::jsonb),
 coalesce(jsonb_agg(jsonb_build_object('line_no',i,'amount_minor',(line->>'amount_minor')::bigint) order by i) filter(where d.id is null),'[]'::jsonb),
 coalesce(sum((line->>'amount_minor')::bigint) filter(where d.id is null),0),coalesce(sum((line->>'amount_minor')::bigint) filter(where d.id is not null),0)
 into accepted,remaining,released,surviving
 from jsonb_array_elements(t->'lines') with ordinality x(line,i)
 left join loxada_anime.media_delivery d on d.commitment_id=c.id and d.line_no=i and d.state='accepted'
 left join loxada_anime.media_inspection ins on ins.delivery_id=d.id and ins.decision='accepted';
 if released<=0 or released+surviving<>c.amount_minor or (select coalesce(sum(amount_minor),0) from loxada_anime.supplier_earning where commitment_id=c.id)<>surviving then return null;end if;
 return jsonb_build_object('commitment_id',c.id,'hold_id',c.hold_id,'original_hash',c.evidence_hash,'supplier_id',c.scope->>'supplier_id','original_minor',c.amount_minor,'surviving_minor',surviving,'release_minor',released,'currency','PHP','accepted',accepted,'remaining',remaining,
 'delivery_history',coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'line',d.line_no,'revision',d.revision,'state',d.state) order by d.line_no,d.revision) from loxada_anime.media_delivery d where d.commitment_id=c.id),'[]'::jsonb));
end $$;
create function public.anime_termination_propose(p_commitment uuid,p_reason text,p_key uuid) returns uuid language plpgsql security definer set search_path=pg_catalog as $$
declare a loxada_anime.account%rowtype;c loxada_anime.supply_commitment%rowtype;t loxada_anime.contract_termination%rowtype;e jsonb;r uuid;
begin
 a:=loxada_anime.media_actor();c:=loxada_anime.media_scope(p_commitment);
 perform 1 from loxada_anime.account where id=a.id for update;
 select * into strict c from loxada_anime.supply_commitment where id=c.id for update;
 if p_key is null or length(coalesce(btrim(p_reason),'')) not between 1 and 4000 then raise exception 'Actual termination reason required' using errcode='22023';end if;
 select * into t from loxada_anime.contract_termination where operation_key=p_key;
 if found then if (t.commitment_id,t.proposer,t.reason) is distinct from (c.id,a.id,btrim(p_reason)) then raise exception 'Changed termination proposal' using errcode='22023';end if;return t.id;end if;
 if exists(select 1 from loxada_anime.contract_termination where commitment_id=c.id and state in ('proposed','agreed','requested','effective')) then raise exception 'Resolve current termination first' using errcode='55000';end if;
 e:=loxada_anime.termination_snapshot(c.id);if e is null then raise exception 'Only unaccepted per-episode scope without advances, pending deliveries or concerns is supported' using errcode='55000';end if;
 e:=e||jsonb_build_object('reason',btrim(p_reason),'proposer',a.id);
 insert into loxada_anime.contract_termination(commitment_id,proposer,reason,evidence,evidence_hash,release_minor,surviving_minor,operation_key) values(c.id,a.id,btrim(p_reason),e,encode(sha256(convert_to(e::text,'UTF8')),'hex'),(e->>'release_minor')::bigint,(e->>'surviving_minor')::bigint,p_key) returning id into r;return r;
end $$;
create function public.anime_termination_respond(p_termination uuid,p_hash text,p_action text) returns text language plpgsql security definer set search_path=pg_catalog as $$
declare a loxada_anime.account%rowtype;c loxada_anime.supply_commitment%rowtype;t loxada_anime.contract_termination%rowtype;opposite boolean;e jsonb;
begin
 a:=loxada_anime.media_actor();select * into strict t from loxada_anime.contract_termination where id=p_termination;
 c:=loxada_anime.media_scope(t.commitment_id);perform 1 from loxada_anime.account where id=a.id for update;perform 1 from loxada_anime.supply_commitment where id=c.id for update;
 select * into strict t from loxada_anime.contract_termination where id=t.id for update;
 if p_hash is distinct from t.evidence_hash or p_action not in ('agree','decline','withdraw') then raise exception 'Exact proposal required' using errcode='22023';end if;
 opposite:=(a.role='administrator') is distinct from ((select role from loxada_anime.account where id=t.proposer)='administrator');
 if p_action='agree' and t.state='agreed' and t.accepted_by=a.id then return t.state;end if;
 if p_action='withdraw' and t.state='withdrawn' and t.proposer=a.id then return t.state;end if;
 if p_action='decline' and t.state='declined' and opposite then return t.state;end if;
 if t.state not in ('proposed','agreed') then raise exception 'Await authoritative outcome' using errcode='55000';end if;
 if p_action='withdraw' and a.id=t.proposer then update loxada_anime.contract_termination set state='withdrawn' where id=t.id;return 'withdrawn';end if;
 if not opposite or a.id=t.proposer or t.state<>'proposed' then raise exception 'Opposite commercial party required' using errcode='42501';end if;
 if p_action='decline' then update loxada_anime.contract_termination set state='declined' where id=t.id;return 'declined';end if;
 if p_action<>'agree' then raise exception 'Action unavailable' using errcode='42501';end if;
 e:=loxada_anime.termination_snapshot(c.id);
 if e is distinct from t.evidence-array['reason','proposer'] then update loxada_anime.contract_termination set state='stale' where id=t.id;return 'stale';end if;
 update loxada_anime.contract_termination set state='agreed',accepted_by=a.id where id=t.id;return 'agreed';
end $$;
create function public.anime_termination_request(p_termination uuid) returns uuid language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;t loxada_anime.contract_termination%rowtype;j uuid;
begin
 a:=loxada_link.require_operator();select * into strict t from loxada_anime.contract_termination where id=p_termination;perform 1 from loxada_anime.supply_commitment where id=t.commitment_id for update;
 select * into strict t from loxada_anime.contract_termination where id=t.id for update;
 if t.state not in ('agreed','requested') or t.accepted_by is null or loxada_anime.termination_snapshot(t.commitment_id) is distinct from t.evidence-array['reason','proposer'] then raise exception 'Current mutually accepted evidence required' using errcode='55000';end if;
 j:=loxada_link.enqueue('hq-v3-classroom','anime.termination.request',t.id::text,jsonb_build_object('termination_id',t.id,'evidence_hash',t.evidence_hash,'accepted_by',t.accepted_by,'evidence',t.evidence));
 update loxada_anime.contract_termination set state='requested' where id=t.id;return j;
end $$;
-- Only signed HQ dispatch may deliver this decision. No local budget release.
create function loxada_anime.receive_termination_decision(p jsonb) returns jsonb language plpgsql set search_path=pg_catalog as $$
declare t loxada_anime.contract_termination%rowtype;k uuid:=(p->>'decision_id')::uuid;expiry timestamptz:=(p->>'expires_at')::timestamptz;outcome text;at_time timestamptz;
begin
 if jsonb_typeof(p) is distinct from 'object' or (select count(*) from jsonb_object_keys(p))<>6 or not(p ?& array['termination_id','decision_id','evidence_hash','decision','expires_at','reason']) or k is null or expiry is null or coalesce(p->>'decision','') not in ('approve','decline') or length(coalesce(btrim(p->>'reason'),'')) not between 1 and 4000 then raise exception 'Invalid termination decision' using errcode='22023';end if;
 select * into strict t from loxada_anime.contract_termination where id=(p->>'termination_id')::uuid;
 perform 1 from loxada_anime.supply_commitment where id=t.commitment_id for update;
 select * into strict t from loxada_anime.contract_termination where id=t.id for update;
 if p->>'evidence_hash' is distinct from t.evidence_hash then raise exception 'Termination evidence mismatch';end if;
 if t.decision_id is not null then if t.decision is distinct from p then raise exception 'Decision conflict';end if;return jsonb_build_object('status','accepted','termination_id',t.id,'decision_id',t.decision_id,'evidence_hash',t.evidence_hash,'outcome',t.state,'decided_at',t.decided_at);end if;
 if t.state<>'requested' then raise exception 'No requested termination';end if;
 at_time:=clock_timestamp();
 outcome:=case when p->>'decision'='decline' then 'declined' when expiry<=at_time or loxada_anime.termination_snapshot(t.commitment_id) is distinct from t.evidence-array['reason','proposer'] then 'stale' else 'effective' end;
 update loxada_anime.contract_termination set state=outcome,decision_id=k,decision=p,decided_at=at_time where id=t.id;
 return jsonb_build_object('status','accepted','termination_id',t.id,'decision_id',k,'evidence_hash',t.evidence_hash,'outcome',outcome,'decided_at',at_time);
end $$;
create function loxada_anime.guard_terminated_delivery() returns trigger language plpgsql set search_path=pg_catalog as $$
begin
 perform 1 from loxada_anime.supply_commitment where id=new.commitment_id for update;
 if exists(select 1 from loxada_anime.contract_termination t cross join lateral jsonb_array_elements(t.evidence->'remaining') x where t.commitment_id=new.commitment_id and t.state='effective' and (x->>'line_no')::integer=new.line_no) then raise exception 'Episode scope was authoritatively terminated' using errcode='55000';end if;
 return new;
end $$;
create trigger anime_terminated_delivery_guard before insert or update on loxada_anime.media_delivery for each row execute function loxada_anime.guard_terminated_delivery();
create function loxada_anime.completion_snapshot(p_commitment uuid) returns jsonb language plpgsql stable set search_path=pg_catalog as $$
declare c loxada_anime.supply_commitment%rowtype;t jsonb;n integer;terminated jsonb;surviving bigint;accepted_count integer;earned bigint;due bigint;paid bigint;open_cases integer;rights_end date;complete boolean;
begin
 select * into strict c from loxada_anime.supply_commitment where id=p_commitment;t:=c.scope->'terms';n:=jsonb_array_length(t->'lines');
 select evidence->'remaining',surviving_minor into terminated,surviving from loxada_anime.contract_termination where commitment_id=c.id and state='effective';
 terminated:=coalesce(terminated,'[]');surviving:=coalesce(surviving,c.amount_minor);
 select count(distinct line_no) into accepted_count from loxada_anime.media_delivery where commitment_id=c.id and state='accepted';
 select coalesce(sum(amount_minor),0) into earned from loxada_anime.supplier_earning where commitment_id=c.id;
 select coalesce(sum(o.amount_minor),0),coalesce(sum(m.amount_minor),0) into due,paid from loxada_anime.supplier_obligation o left join loxada_anime.supplier_settlement s on s.obligation_id=o.id left join loxada_anime.supplier_settlement_money m on m.settlement_id=s.id where o.commitment_id=c.id;
 select max((x.line->>'rights_until')::date) into rights_end from jsonb_array_elements(t->'lines') with ordinality x(line,i) where not exists(select 1 from jsonb_array_elements(terminated) z where (z->>'line_no')::integer=x.i);
 open_cases:=loxada_anime.contract_open_cases(c.id);
 complete:=t ? 'payment_schedule' and accepted_count+jsonb_array_length(terminated)=n and earned=surviving and due=surviving and paid=due and open_cases=0 and not exists(select 1 from loxada_anime.contract_termination where commitment_id=c.id and state in ('proposed','agreed','requested'));
 return jsonb_build_object('contract_minor',c.amount_minor,'surviving_minor',surviving,'contracted_lines',n,'accepted_lines',accepted_count,'terminated_lines',jsonb_array_length(terminated),'earned_minor',earned,'due_minor',due,'paid_minor',paid,'open_cases',open_cases,'structured_terms',t ? 'payment_schedule','supply_financial_ready',complete,'rights_until',rights_end,'rights_elapsed',rights_end is null or rights_end<=(statement_timestamp() at time zone 'Asia/Manila')::date,
 'acceptance_evidence',coalesce((select jsonb_agg(jsonb_build_object('line',e.line_no,'delivery',e.delivery_id,'inspection',e.inspection_id,'amount_minor',e.amount_minor) order by e.line_no) from loxada_anime.supplier_earning e where e.commitment_id=c.id),'[]'::jsonb),
 'settlement_evidence',coalesce((select jsonb_agg(jsonb_build_object('obligation',o.id,'money',m.id,'amount_minor',m.amount_minor) order by o.id) from loxada_anime.supplier_obligation o join loxada_anime.supplier_settlement s on s.obligation_id=o.id join loxada_anime.supplier_settlement_money m on m.settlement_id=s.id where o.commitment_id=c.id),'[]'::jsonb));
end $$;
create function public.anime_contract_complete(p_commitment uuid,p_kind text,p_findings text,p_key uuid) returns uuid language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;c loxada_anime.supply_commitment%rowtype;r loxada_anime.contract_completion%rowtype;e jsonb;rid uuid;
begin
 a:=loxada_link.require_operator();select * into strict c from loxada_anime.supply_commitment where id=p_commitment for update;
 if p_key is null or p_kind not in ('supply_financial','closed') or length(coalesce(btrim(p_findings),'')) not between 1 and 4000 then raise exception 'Completion evidence required' using errcode='22023';end if;
 select * into r from loxada_anime.contract_completion where operation_key=p_key;
 if found then if (r.commitment_id,r.kind,r.findings) is distinct from (c.id,p_kind,btrim(p_findings)) then raise exception 'Changed completion' using errcode='22023';end if;return r.id;end if;
 e:=loxada_anime.completion_snapshot(c.id);
 if not (e->>'supply_financial_ready')::boolean or (p_kind='closed' and (not (e->>'rights_elapsed')::boolean or not exists(select 1 from loxada_anime.contract_completion where commitment_id=c.id and kind='supply_financial'))) then raise exception 'Supply, financial, support or rights obligations remain' using errcode='55000';end if;
 select * into r from loxada_anime.contract_completion where commitment_id=c.id and kind=p_kind;if found then return r.id;end if;
 insert into loxada_anime.contract_completion(commitment_id,kind,evidence,evidence_hash,recorded_by,findings,operation_key) values(c.id,p_kind,e,encode(sha256(convert_to(e::text,'UTF8')),'hex'),a,btrim(p_findings),p_key) returning id into rid;return rid;
end $$;
create function public.anime_contract_status(p_commitment uuid) returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare a loxada_anime.account%rowtype;c loxada_anime.supply_commitment%rowtype;e jsonb;
begin
 a:=loxada_anime.media_actor();c:=loxada_anime.media_scope(p_commitment);e:=loxada_anime.completion_snapshot(c.id);
 return jsonb_build_object('actor',a.id,'status',e-array['acceptance_evidence','settlement_evidence'],'termination_eligible',loxada_anime.termination_snapshot(c.id) is not null and not exists(select 1 from loxada_anime.contract_termination where commitment_id=c.id and state in ('proposed','agreed','requested','effective')),
 'terminations',coalesce((select jsonb_agg(jsonb_build_object('id',t.id,'state',t.state,'proposer',t.proposer,'proposer_role',u.role,'hash',t.evidence_hash,'reason',t.reason,'remaining',t.evidence->'remaining','release_minor',t.release_minor,'surviving_minor',t.surviving_minor,'accepted_by',t.accepted_by,'decision',t.decision,'current',loxada_anime.termination_snapshot(c.id)=t.evidence-array['reason','proposer']) order by t.created_at desc) from loxada_anime.contract_termination t join loxada_anime.account u on u.id=t.proposer where t.commitment_id=c.id),'[]'::jsonb),
 'completion',coalesce((select jsonb_agg(jsonb_build_object('kind',r.kind,'at',r.recorded_at,'findings',r.findings) order by r.recorded_at) from loxada_anime.contract_completion r where r.commitment_id=c.id),'[]'::jsonb));
end $$;
revoke all on function loxada_anime.contract_open_cases(uuid),loxada_anime.termination_snapshot(uuid),loxada_anime.receive_termination_decision(jsonb),loxada_anime.guard_terminated_delivery(),loxada_anime.completion_snapshot(uuid),public.anime_termination_propose(uuid,text,uuid),public.anime_termination_respond(uuid,text,text),public.anime_termination_request(uuid),public.anime_contract_complete(uuid,text,text,uuid),public.anime_contract_status(uuid) from public,anon,authenticated;
grant execute on function public.anime_termination_propose(uuid,text,uuid),public.anime_termination_respond(uuid,text,text),public.anime_termination_request(uuid),public.anime_contract_complete(uuid,text,text,uuid),public.anime_contract_status(uuid) to authenticated;
