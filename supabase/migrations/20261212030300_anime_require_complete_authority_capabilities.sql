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
 if not exists(select 1 from loxada_link.peer_key where peer='hq-v3-classroom' and direction='send' and enabled and valid_from<=clock_timestamp() and valid_until>clock_timestamp() and capabilities @> array['anime.authority.intent','anime.authority.terminal','anime.authority.cancel']::text[]) or not exists(select 1 from loxada_link.peer_key where peer='hq-v3-classroom' and direction='receive' and enabled and valid_from<=clock_timestamp() and valid_until>clock_timestamp() and capabilities @> array['anime.authority.grant','anime.authority.no_grant']::text[]) then raise exception 'Headquarters Anime authority connection unavailable' using errcode='55000';end if;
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
