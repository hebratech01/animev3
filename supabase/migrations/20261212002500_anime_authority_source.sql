-- Proposed Anime-specific I02 wire contract. Peer capabilities intentionally unchanged
-- until the Headquarters owner implements and verifies compatible budget/hold handlers.
do $$ begin if loxada_link.identity() is distinct from 'anime-v3-classroom' then raise exception 'Wrong department';end if;end $$;
create function public.anime_send_acquisition(p_intent uuid) returns uuid
language plpgsql security definer set search_path=pg_catalog as $$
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
 if octet_length(p::text)>40000 then raise exception 'Authority request exceeds supported transport size' using errcode='22023';end if;
 job:=loxada_link.enqueue('hq-v3-classroom','anime.authority.intent',i.id::text,p);
 update loxada_anime.acquisition_intent set state='sent' where id=i.id;
 return job;
end $$;
create function loxada_anime.receive_acquisition_grant(p jsonb) returns jsonb
language plpgsql set search_path=pg_catalog as $$
declare i loxada_anime.acquisition_intent%rowtype; g loxada_anime.acquisition_grant%rowtype; expiry timestamptz; hold uuid;
begin
 if jsonb_typeof(p) is distinct from 'object' or not(p ?& array['hold_id','intent_id','version','amount_minor','currency','evidence_hash','expires_at']) or p-array['hold_id','intent_id','version','amount_minor','currency','evidence_hash','expires_at']<>'{}'::jsonb or p->'version' is distinct from '1'::jsonb or p->>'currency' is distinct from 'PHP' or jsonb_typeof(p->'amount_minor') is distinct from 'string' or coalesce(p->>'amount_minor','')!~'^[1-9][0-9]{0,14}$' or jsonb_typeof(p->'expires_at') is distinct from 'string' or not coalesce(p->>'expires_at','')~'^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]{1,6})?(Z|[+-][0-9]{2}:[0-9]{2})$' then raise exception 'Invalid Anime grant' using errcode='22023';end if;
 hold:=(p->>'hold_id')::uuid;expiry:=(p->>'expires_at')::timestamptz;
 select * into strict i from loxada_anime.acquisition_intent where id=(p->>'intent_id')::uuid;
 perform 1 from loxada_anime.supply_inquiry where id=i.inquiry_id for update;
 select * into strict i from loxada_anime.acquisition_intent where id=i.id for update;
 select * into g from loxada_anime.acquisition_grant where intent_id=i.id;
 if found then
  if g.payload is distinct from p then raise exception 'Conflicting grant replay' using errcode='22023';end if;
  return jsonb_build_object('status','accepted','hold_id',g.hold_id);
 end if;
 if hold is null or i.state not in ('sent','cancel_requested') or (p->>'amount_minor')::bigint is distinct from i.amount_minor or p->>'evidence_hash' is distinct from i.evidence_hash or expiry is null or expiry>i.quote_valid_until then raise exception 'Grant does not match exact current intent' using errcode='22023';end if;
 -- An expired grant is retained for never-bound terminal proof, never usable to bind.
 insert into loxada_anime.acquisition_grant(hold_id,intent_id,evidence_hash,amount_minor,expires_at,payload) values(hold,i.id,i.evidence_hash,i.amount_minor,expiry,p);
 return jsonb_build_object('status','accepted','hold_id',hold);
end $$;
create or replace function loxada_link.dispatch(p_peer text,p_operation text,p_payload jsonb) returns jsonb
language plpgsql set search_path=pg_catalog as $$
begin
 if p_operation='ping' and p_payload='{}'::jsonb then return jsonb_build_object('status','accepted','peer',loxada_link.identity());end if;
 if p_peer='hq-v3-classroom' and p_operation='anime.authority.grant' then return loxada_anime.receive_acquisition_grant(p_payload);end if;
 raise exception 'operation unavailable' using errcode='22023';
end $$;
create or replace function loxada_link.on_result(p_job loxada_link.job,p_result jsonb) returns void
language plpgsql set search_path=pg_catalog as $$
begin
 if p_job.operation='ping' and p_result->>'status'='accepted' and p_result->>'peer' is distinct from p_job.peer then raise exception 'peer response mismatch';end if;
 if p_job.operation='anime.authority.intent' and p_result->>'status'='accepted' and (p_result->>'intent_id' is distinct from p_job.payload->>'intent_id' or p_result->>'hq_intent_id' is null) then raise exception 'Intent receipt mismatch';end if;
 if p_job.operation='anime.authority.terminal' and p_result->>'status'='accepted' and (p_result->>'hold_id',p_result->>'disposition') is distinct from (p_job.payload->>'hold_id',p_job.payload->>'disposition') then raise exception 'Terminal receipt mismatch';end if;
end $$;
create function public.anime_resolve_acquisition(p_intent uuid,p_bind boolean) returns uuid
language plpgsql security definer set search_path=pg_catalog as $$
declare actor uuid; i loxada_anime.acquisition_intent%rowtype; g loxada_anime.acquisition_grant%rowtype; c uuid; t timestamptz; terminal jsonb;
begin
 actor:=loxada_link.require_operator();
 select * into i from loxada_anime.acquisition_intent where id=p_intent;
 if not found then raise exception 'Intent unavailable' using errcode='42501';end if;
 perform 1 from loxada_anime.supply_inquiry where id=i.inquiry_id for update;
 select * into strict i from loxada_anime.acquisition_intent where id=p_intent for update;
 if p_bind is null then raise exception 'Decision required' using errcode='22023';end if;
 if i.state='bound' and p_bind then select id into strict c from loxada_anime.supply_commitment where intent_id=i.id;return c;end if;
 if i.state='never_bound' and not p_bind then return i.id;end if;
 select * into g from loxada_anime.acquisition_grant where intent_id=i.id;
 if not found then raise exception 'No authenticated Headquarters grant received' using errcode='55000';end if;
 if p_bind then
  if i.state<>'sent' or g.expires_at<=clock_timestamp() or i.quote_valid_until<=clock_timestamp() or loxada_anime.acquisition_snapshot(i.inquiry_id) is distinct from i.scope then raise exception 'Authority, terms or rights are no longer valid' using errcode='22023';end if;
  insert into loxada_anime.supply_commitment(inquiry_id,intent_id,hold_id,bound_by,scope,evidence_hash,amount_minor) values(i.inquiry_id,i.id,g.hold_id,actor,i.scope,i.evidence_hash,i.amount_minor) returning id,bound_at into c,t;
  update loxada_anime.acquisition_intent set state='bound' where id=i.id;
 else
  if i.state not in ('sent','cancel_requested') then raise exception 'Cannot abandon this acquisition' using errcode='22023';end if;
  t:=clock_timestamp();
  update loxada_anime.acquisition_intent set state='never_bound' where id=i.id;
 end if;
 terminal:=jsonb_build_object('hold_id',g.hold_id,'intent_id',i.id,'version',1,'evidence_hash',i.evidence_hash,'terminal_key',i.id::text,'disposition',case when p_bind then 'bound' else 'never_bound' end,'commitment_id',c,'terminal_at',t);
 perform loxada_link.enqueue('hq-v3-classroom','anime.authority.terminal',i.id::text,terminal);
 return coalesce(c,i.id);
end $$;
revoke all on function loxada_anime.receive_acquisition_grant(jsonb),loxada_link.dispatch(text,text,jsonb),loxada_link.on_result(loxada_link.job,jsonb) from public,anon,authenticated;
revoke all on function public.anime_send_acquisition(uuid),public.anime_resolve_acquisition(uuid,boolean) from public,anon,authenticated;
grant execute on function public.anime_send_acquisition(uuid),public.anime_resolve_acquisition(uuid,boolean) to authenticated;
