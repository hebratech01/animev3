CREATE OR REPLACE FUNCTION loxada_link.dispatch(p_peer text, p_operation text, p_payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
begin
 if p_operation='ping' and p_payload='{}'::jsonb then return jsonb_build_object('status','accepted','peer',loxada_link.identity());end if;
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
 if p_job.operation='anime.authority.intent' and p_result->>'status'='accepted' and (p_result->>'intent_id' is distinct from p_job.payload->>'intent_id' or p_result->>'hq_intent_id' is null) then raise exception 'Intent receipt mismatch';end if;
 if p_job.operation='anime.authority.terminal' and p_result->>'status'='accepted' and (p_result->>'hold_id',p_result->>'disposition') is distinct from (p_job.payload->>'hold_id',p_job.payload->>'disposition') then raise exception 'Terminal receipt mismatch';end if;
 if p_job.operation='anime.refund.request' and p_result->>'status'='accepted' and p_result->>'proposal_id' is distinct from p_job.payload->>'proposal_id' then raise exception 'Refund receipt mismatch';end if;
 if p_job.operation='anime.refund.terminal' and p_result->>'status'='accepted' and (p_result->>'authority_id',p_result->>'disposition') is distinct from (p_job.payload->>'authority_id',p_job.payload->>'disposition') then raise exception 'Refund terminal mismatch';end if;
 if p_job.operation='anime.termination.request' and p_result->>'status'='accepted' and (p_result->>'termination_id',p_result->>'evidence_hash') is distinct from (p_job.payload->>'termination_id',p_job.payload->>'evidence_hash') then raise exception 'Termination receipt mismatch';end if;
end $function$
;
revoke all on function loxada_link.dispatch(text,text,jsonb),loxada_link.on_result(loxada_link.job,jsonb) from public,anon,authenticated;