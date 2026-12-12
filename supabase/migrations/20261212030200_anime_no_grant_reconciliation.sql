create table loxada_anime.acquisition_no_grant(
 intent_id uuid primary key references loxada_anime.acquisition_intent(id),decision_id uuid not null unique,evidence_hash text not null,reason text not null check(reason in ('declined','cancelled')),received_at timestamptz not null default clock_timestamp(),payload jsonb not null
);
alter table loxada_anime.acquisition_no_grant enable row level security;
revoke all on loxada_anime.acquisition_no_grant from public,anon,authenticated;
create function loxada_anime.receive_acquisition_no_grant(p jsonb) returns jsonb language plpgsql set search_path=pg_catalog as $$
declare i loxada_anime.acquisition_intent%rowtype;n loxada_anime.acquisition_no_grant%rowtype;k uuid;
begin
 if jsonb_typeof(p) is distinct from 'object' or not(p ?& array['intent_id','decision_id','evidence_hash','reason']) or p-array['intent_id','decision_id','evidence_hash','reason']<>'{}'::jsonb or coalesce(p->>'reason','') not in ('declined','cancelled') then raise exception 'Invalid no-grant proof';end if;
 k:=(p->>'decision_id')::uuid;if k is null then raise exception 'Missing decision identity';end if;
 select * into strict i from loxada_anime.acquisition_intent where id=(p->>'intent_id')::uuid;
 perform 1 from loxada_anime.supply_inquiry where id=i.inquiry_id for update;
 select * into strict i from loxada_anime.acquisition_intent where id=i.id for update;
 select * into n from loxada_anime.acquisition_no_grant where intent_id=i.id;
 if found then if n.payload is distinct from p then raise exception 'Conflicting no-grant decision';end if;return jsonb_build_object('status','accepted','intent_id',i.id,'decision_id',k);end if;
 if i.state not in ('sent','cancel_requested') or i.evidence_hash is distinct from p->>'evidence_hash' or exists(select 1 from loxada_anime.acquisition_grant where intent_id=i.id) or exists(select 1 from loxada_anime.supply_commitment where intent_id=i.id) then raise exception 'No-grant proof conflicts with acquisition';end if;
 insert into loxada_anime.acquisition_no_grant(intent_id,decision_id,evidence_hash,reason,payload) values(i.id,k,i.evidence_hash,p->>'reason',p);
 update loxada_anime.acquisition_intent set state='never_bound' where id=i.id;
 return jsonb_build_object('status','accepted','intent_id',i.id,'decision_id',k);
end $$;
CREATE OR REPLACE FUNCTION public.anime_send_acquisition(p_intent uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare actor uuid; i loxada_anime.acquisition_intent%rowtype; s jsonb; p jsonb; job uuid;
begin
 actor:=loxada_link.require_operator();
 select * into i from loxada_anime.acquisition_intent where id=p_intent;
 if not found then raise exception 'Intent unavailable' using errcode='42501';end if;
 perform 1 from loxada_anime.supply_inquiry where id=i.inquiry_id for update;
 select * into strict i from loxada_anime.acquisition_intent where id=p_intent for update;
 if i.state='sent' then select id into strict job from loxada_link.job where peer='hq-v3-classroom' and operation='anime.authority.intent' and effect_key=i.id::text;return job;end if;
 if i.state<>'prepared' then raise exception 'Intent cannot be sent' using errcode='22023';end if;
 s:=loxada_anime.acquisition_snapshot(i.inquiry_id);
 if s is distinct from i.scope then raise exception 'Terms or rights review changed; cancel and prepare again' using errcode='40001';end if;
 if not exists(select 1 from loxada_link.peer_key where peer='hq-v3-classroom' and direction='send' and enabled and valid_from<=clock_timestamp() and valid_until>clock_timestamp() and capabilities @> array['anime.authority.intent','anime.authority.terminal']::text[]) or not exists(select 1 from loxada_link.peer_key where peer='hq-v3-classroom' and direction='receive' and enabled and valid_from<=clock_timestamp() and valid_until>clock_timestamp() and 'anime.authority.grant'=any(capabilities)) then raise exception 'Headquarters Anime authority connection unavailable' using errcode='55000';end if;
 p:=jsonb_build_object('intent_id',i.id,'version',1,'supplier_id',i.scope->>'supplier_id','supplier_role',i.scope->>'supplier_role','amount_minor',i.amount_minor::text,'currency','PHP','evidence_hash',i.evidence_hash,'quote_valid_until',i.scope#>>'{terms,valid_until}','method',i.scope#>>'{terms,method}','lines',(select jsonb_agg(jsonb_build_object('work',l->>'work','season',l->>'season','episode',l->>'episode','version',l->>'version','amount_minor',l->>'amount_minor','territory',l->>'territory','rights_from',l->>'rights_from','rights_until',l->>'rights_until','delivery_due',l->>'delivery_due') order by n) from jsonb_array_elements(i.scope#>'{terms,lines}') with ordinality as t(l,n)));
 if jsonb_typeof(i.scope#>'{terms,payment_schedule}') is distinct from 'object' then raise exception 'Negotiate an explicit payment schedule before requesting authority' using errcode='22023';end if;
 perform loxada_anime.validate_supplier_schedule(i.scope->'terms');
 p:=p||jsonb_build_object('payment_schedule',jsonb_build_object('trigger',i.scope#>>'{terms,payment_schedule,trigger}','advance_by_line',(select jsonb_agg(to_jsonb(x::text) order by n) from jsonb_array_elements(i.scope#>'{terms,payment_schedule,advance_by_line}') with ordinality t(x,n))));
 if octet_length(p::text)>40000 then raise exception 'Authority request exceeds supported transport size' using errcode='22023';end if;
 job:=loxada_link.enqueue('hq-v3-classroom','anime.authority.intent',i.id::text,p);
 update loxada_anime.acquisition_intent set state='sent' where id=i.id;
 return job;
end $function$
;
CREATE OR REPLACE FUNCTION public.anime_cancel_acquisition(p_intent uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare a uuid; i loxada_anime.acquisition_intent%rowtype;
begin
 a:=loxada_link.require_operator();
 select * into i from loxada_anime.acquisition_intent where id=p_intent;
 if not found then raise exception 'Intent unavailable' using errcode='42501';end if;
 perform 1 from loxada_anime.supply_inquiry where id=i.inquiry_id for update;
 select * into strict i from loxada_anime.acquisition_intent where id=p_intent for update;
 if i.state='prepared' then update loxada_anime.acquisition_intent set state='never_bound' where id=i.id;return 'never_bound';end if;
 if i.state in ('sent','cancel_requested') then
 if not exists(select 1 from loxada_anime.acquisition_grant where intent_id=i.id) then
 perform loxada_link.enqueue('hq-v3-classroom','anime.authority.cancel',i.id::text,jsonb_build_object('intent_id',i.id,'evidence_hash',i.evidence_hash));
 end if;
 update loxada_anime.acquisition_intent set state='cancel_requested' where id=i.id;return 'cancel_requested';end if;
 if i.state in ('never_bound','cancel_requested') then return i.state;end if;
 raise exception 'Bound agreement requires authorized termination' using errcode='22023';
end $function$
;
CREATE OR REPLACE FUNCTION loxada_link.dispatch(p_peer text, p_operation text, p_payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
begin
 if p_operation='ping' and p_payload='{}'::jsonb then return jsonb_build_object('status','accepted','peer',loxada_link.identity());end if;
 if p_peer='hq-v3-classroom' and p_operation='anime.authority.no_grant' then return loxada_anime.receive_acquisition_no_grant(p_payload);end if;
 if p_peer='hq-v3-classroom' and p_operation='anime.authority.grant' then return loxada_anime.receive_acquisition_grant(p_payload);end if;
 if p_peer='hq-v3-classroom' and p_operation='anime.refund.delegation' then return loxada_anime.receive_refund_delegation(p_payload);end if;
 if p_peer='hq-v3-classroom' and p_operation='anime.refund.grant' then return loxada_anime.receive_refund_grant(p_payload);end if;
 if p_peer='hq-v3-classroom' and p_operation='anime.termination.decision' then return loxada_anime.receive_termination_decision(p_payload);end if;
 raise exception 'operation unavailable' using errcode='22023';
end $function$
;
CREATE OR REPLACE FUNCTION loxada_link.on_result(p_job loxada_link.job, p_result jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
begin
 if p_job.operation='ping' and p_result->>'status'='accepted' and p_result->>'peer' is distinct from p_job.peer then raise exception 'peer response mismatch';end if;
 if p_job.peer='hq-v3-classroom' and p_job.operation='anime.authority.cancel' and p_result->>'status'='accepted' then
 if p_result->>'outcome'='no_grant' then
 if (p_result#>>'{decision,intent_id}',p_result#>>'{decision,evidence_hash}') is distinct from (p_job.payload->>'intent_id',p_job.payload->>'evidence_hash') then raise exception 'Cancellation receipt mismatch';end if;
 perform loxada_anime.receive_acquisition_no_grant(p_result->'decision');
 elsif p_result->>'outcome'='grant_exists' then
 if (p_result->>'intent_id',p_result->>'evidence_hash') is distinct from (p_job.payload->>'intent_id',p_job.payload->>'evidence_hash') or (p_result->>'hold_id')::uuid is null then raise exception 'Cancellation receipt mismatch';end if;
 else raise exception 'Unknown cancellation outcome';end if;
 end if;
 if p_job.operation='anime.authority.intent' and p_result->>'status'='accepted' and (p_result->>'intent_id' is distinct from p_job.payload->>'intent_id' or p_result->>'hq_intent_id' is null) then raise exception 'Intent receipt mismatch';end if;
 if p_job.operation='anime.authority.terminal' and p_result->>'status'='accepted' and (p_result->>'hold_id',p_result->>'disposition') is distinct from (p_job.payload->>'hold_id',p_job.payload->>'disposition') then raise exception 'Terminal receipt mismatch';end if;
 if p_job.operation='anime.refund.request' and p_result->>'status'='accepted' and p_result->>'proposal_id' is distinct from p_job.payload->>'proposal_id' then raise exception 'Refund receipt mismatch';end if;
 if p_job.operation='anime.refund.terminal' and p_result->>'status'='accepted' and (p_result->>'authority_id',p_result->>'disposition') is distinct from (p_job.payload->>'authority_id',p_job.payload->>'disposition') then raise exception 'Refund terminal mismatch';end if;
 if p_job.operation='anime.termination.request' and p_result->>'status'='accepted' and (p_result->>'termination_id',p_result->>'evidence_hash') is distinct from (p_job.payload->>'termination_id',p_job.payload->>'evidence_hash') then raise exception 'Termination receipt mismatch';end if;
end $function$
;
CREATE OR REPLACE FUNCTION public.anime_acquisition_status(p_inquiry uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare actor loxada_anime.account%rowtype; q loxada_anime.supply_inquiry%rowtype; i loxada_anime.acquisition_intent%rowtype; g loxada_anime.acquisition_grant%rowtype;
begin
 select * into actor from loxada_anime.account where auth_id=loxada_enrollment.subject() and active;
 select * into q from loxada_anime.supply_inquiry where id=p_inquiry;
 if actor.id is null or q.id is null or (actor.role<>'administrator' and (actor.id<>q.supplier_id or actor.role<>q.supplier_role)) then raise exception 'Not authorized' using errcode='42501';end if;
 select * into i from loxada_anime.acquisition_intent where inquiry_id=q.id order by created_at desc,id desc limit 1;
 select * into g from loxada_anime.acquisition_grant where intent_id=i.id;
 return jsonb_build_object('intent',case when i.id is null then null else jsonb_build_object('id',i.id,'quote_no',i.quote_no,'amount_minor',i.amount_minor::text,'state',i.state,'valid_until',i.quote_valid_until,'evidence_hash',i.evidence_hash,
 'grant_expires_at',g.expires_at,'no_grant_reason',(select n.reason from loxada_anime.acquisition_no_grant n where n.intent_id=i.id),'grant_received',g.hold_id is not null,'grant_current',g.expires_at>statement_timestamp(),'terminal_acknowledged',exists(select 1 from loxada_link.job j where j.peer='hq-v3-classroom' and j.operation='anime.authority.terminal' and j.effect_key=i.id::text and j.state='done' and j.last_status='accepted')) end,
 'reviews',case when actor.role<>'administrator' then '[]'::jsonb else coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'quote_no',r.quote_no,'line_no',r.line_no,'decision',r.decision,'evidence_reference',r.evidence_reference,'findings',r.findings,'reviewed_at',r.reviewed_at) order by r.reviewed_at,r.id) from loxada_anime.rights_review r where r.inquiry_id=q.id),'[]'::jsonb) end,
 'commitment',(select jsonb_build_object('id',c.id,'bound_at',c.bound_at,'amount_minor',c.amount_minor::text) from loxada_anime.supply_commitment c where c.inquiry_id=q.id),
 'transport_ready',actor.role='administrator' and exists(select 1 from loxada_link.peer_key where peer='hq-v3-classroom' and direction='send' and enabled and valid_from<=statement_timestamp() and valid_until>statement_timestamp() and capabilities @> array['anime.authority.intent','anime.authority.terminal','anime.authority.cancel']::text[]) and exists(select 1 from loxada_link.peer_key where peer='hq-v3-classroom' and direction='receive' and enabled and valid_from<=statement_timestamp() and valid_until>statement_timestamp() and capabilities @> array['anime.authority.grant','anime.authority.no_grant']::text[]));
end $function$
;
revoke all on function loxada_anime.receive_acquisition_no_grant(jsonb) from public,anon,authenticated;
