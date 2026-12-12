-- FR-AN05 / FR-21 / CMD30 / P06 / I14
do $$ begin if loxada_link.identity() is distinct from 'anime-v3-classroom' then raise exception 'Wrong department';end if;end $$;
create function loxada_anime.validate_supplier_schedule(p jsonb) returns void language plpgsql set search_path=pg_catalog as $$
declare s jsonb:=p->'payment_schedule';i integer;v jsonb;
begin
 if jsonb_typeof(s) is distinct from 'object' or not(s ?& array['trigger','advance_by_line']) or s-array['trigger','advance_by_line']<>'{}'::jsonb or coalesce(s->>'trigger','') not in ('each_accepted','all_accepted') or jsonb_typeof(s->'advance_by_line') is distinct from 'array' or jsonb_array_length(s->'advance_by_line')<>jsonb_array_length(p->'lines') then raise exception 'Explicit payment trigger and exact advance allocations required' using errcode='22023';end if;
 for i in 0..jsonb_array_length(p->'lines')-1 loop
 v:=s->'advance_by_line'->i;
 if jsonb_typeof(v) is distinct from 'number' or v::text!~'^[0-9]{1,12}$' or v::text::numeric>(p->'lines'->i->>'amount_minor')::numeric then raise exception 'Advance cannot exceed exact contracted line amount' using errcode='22023';end if;
 end loop;
end $$;
CREATE OR REPLACE FUNCTION loxada_anime.validate_quote(p jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
declare l jsonb; k text; total numeric:=0; seen jsonb:='[]'; ident jsonb;
begin
 if jsonb_typeof(p) is distinct from 'object' or not (p ?& array['currency','method','valid_until','payment_terms','lines']) or p-array['currency','method','valid_until','payment_terms','lines','payment_schedule']<>'{}'::jsonb then raise exception 'Invalid quotation fields' using errcode='22023'; end if;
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
 if p ? 'payment_schedule' then perform loxada_anime.validate_supplier_schedule(p);end if;
 return total::bigint;
end $function$

;
create table loxada_anime.supplier_payment_control(singleton boolean primary key default true check(singleton),classroom_enabled boolean not null default false,authorization_reference text,check(not classroom_enabled or length(btrim(coalesce(authorization_reference,'')))>0));
insert into loxada_anime.supplier_payment_control(singleton) values(true);
create table loxada_anime.supplier_obligation(
 id uuid primary key default gen_random_uuid(),commitment_id uuid not null references loxada_anime.supply_commitment(id),line_no integer not null check(line_no>0),kind text not null check(kind in ('advance','balance')),amount_minor bigint not null check(amount_minor>0),currency text not null check(currency='PHP'),
 trigger_kind text not null check(trigger_kind in ('binding','each_accepted','all_accepted')),trigger_at timestamptz not null,delivery_id uuid references loxada_anime.media_delivery(id),evidence jsonb not null,
 unique(commitment_id,line_no,kind),check((kind='advance')=(trigger_kind='binding')),check((kind='advance')=(delivery_id is null))
);
create table loxada_anime.supplier_earning(
 commitment_id uuid not null references loxada_anime.supply_commitment(id),line_no integer not null,delivery_id uuid not null unique references loxada_anime.media_delivery(id),inspection_id uuid not null unique references loxada_anime.media_inspection(id),amount_minor bigint not null check(amount_minor>0),earned_at timestamptz not null,
 primary key(commitment_id,line_no)
);
create table loxada_anime.supplier_settlement(
 id uuid primary key default gen_random_uuid(),obligation_id uuid not null unique references loxada_anime.supplier_obligation(id),amount_minor bigint not null check(amount_minor>0),currency text not null check(currency='PHP'),requested_by uuid not null references loxada_anime.account(id),operation_key uuid not null unique,requested_at timestamptz not null default clock_timestamp()
);
create table loxada_anime.supplier_settlement_money(
 id uuid primary key default gen_random_uuid(),settlement_id uuid not null unique references loxada_anime.supplier_settlement(id),amount_minor bigint not null check(amount_minor>0),currency text not null check(currency='PHP'),provider text not null check(provider='classroom'),provider_object text not null unique,confirmed_by uuid not null references loxada_anime.account(id),confirmed_at timestamptz not null default clock_timestamp()
);
do $$ declare n text;begin foreach n in array array['supplier_payment_control','supplier_obligation','supplier_earning','supplier_settlement','supplier_settlement_money'] loop execute format('alter table loxada_anime.%I enable row level security',n);execute format('revoke all on loxada_anime.%I from public,anon,authenticated',n);end loop;end $$;
-- Idempotent recognition in the transaction of binding or acceptance; no interpretation of legacy prose.
create function loxada_anime.recognize_supplier(p_commitment uuid) returns void language plpgsql set search_path=pg_catalog as $$
declare c loxada_anime.supply_commitment%rowtype;t jsonb;s jsonb;n integer;i integer;amount bigint;adv bigint;d loxada_anime.media_delivery%rowtype;ins loxada_anime.media_inspection%rowtype;full_at timestamptz;earned_at timestamptz;
begin
 select * into strict c from loxada_anime.supply_commitment where id=p_commitment for update;
 t:=c.scope->'terms';s:=t->'payment_schedule';if s is null then return;end if;
 perform loxada_anime.validate_supplier_schedule(t);n:=jsonb_array_length(t->'lines');
 if (select sum((x->>'amount_minor')::bigint) from jsonb_array_elements(t->'lines') x)<>c.amount_minor then raise exception 'Contract total inconsistent';end if;
 select case when count(distinct d.line_no)=n then max(i.created_at) end into full_at from loxada_anime.media_delivery d join loxada_anime.media_inspection i on i.delivery_id=d.id and i.decision='accepted' where d.commitment_id=c.id and d.state='accepted';
 for i in 1..n loop
 amount:=(t->'lines'->(i-1)->>'amount_minor')::bigint;adv:=(s->'advance_by_line'->>(i-1))::bigint;
 if adv>0 then insert into loxada_anime.supplier_obligation(commitment_id,line_no,kind,amount_minor,currency,trigger_kind,trigger_at,evidence) values(c.id,i,'advance',adv,'PHP','binding',c.bound_at,jsonb_build_object('contract_hash',c.evidence_hash,'schedule',s)) on conflict(commitment_id,line_no,kind) do nothing;end if;
 select * into d from loxada_anime.media_delivery where commitment_id=c.id and line_no=i and state='accepted';
 if not found then continue;end if;
 select * into strict ins from loxada_anime.media_inspection where delivery_id=d.id and decision='accepted';
 earned_at:=case when s->>'trigger'='all_accepted' then full_at else ins.created_at end;
 if earned_at is null then continue;end if;
 insert into loxada_anime.supplier_earning(commitment_id,line_no,delivery_id,inspection_id,amount_minor,earned_at) values(c.id,i,d.id,ins.id,amount,earned_at) on conflict(commitment_id,line_no) do nothing;
 if amount>adv then insert into loxada_anime.supplier_obligation(commitment_id,line_no,kind,amount_minor,currency,trigger_kind,trigger_at,delivery_id,evidence) values(c.id,i,'balance',amount-adv,'PHP',s->>'trigger',earned_at,d.id,jsonb_build_object('contract_hash',c.evidence_hash,'inspection_id',ins.id,'schedule',s)) on conflict(commitment_id,line_no,kind) do nothing;end if;
 end loop;
end $$;
create function loxada_anime.supplier_binding_trigger() returns trigger language plpgsql set search_path=pg_catalog as $$
begin perform loxada_anime.recognize_supplier(new.id);return new;end $$;
create function loxada_anime.supplier_acceptance_trigger() returns trigger language plpgsql set search_path=pg_catalog as $$
begin if new.state='accepted' and old.state is distinct from new.state then perform loxada_anime.recognize_supplier(new.commitment_id);end if;return new;end $$;
create trigger anime_supplier_binding after insert on loxada_anime.supply_commitment for each row execute function loxada_anime.supplier_binding_trigger();
create trigger anime_supplier_acceptance after update of state on loxada_anime.media_delivery for each row execute function loxada_anime.supplier_acceptance_trigger();
create function public.anime_supplier_settlement_request(p_obligation uuid,p_key uuid) returns uuid language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;o loxada_anime.supplier_obligation%rowtype;x loxada_anime.supplier_settlement%rowtype;r uuid;
begin
 a:=loxada_link.require_operator();
 select * into strict o from loxada_anime.supplier_obligation where id=p_obligation for update;
 if p_key is null then raise exception 'Operation key required' using errcode='22023';end if;
 select * into x from loxada_anime.supplier_settlement where operation_key=p_key;
 if found then if x.obligation_id<>o.id then raise exception 'Changed settlement operation' using errcode='22023';end if;return x.id;end if;
 select * into x from loxada_anime.supplier_settlement where obligation_id=o.id;if found then return x.id;end if;
 if not exists(select 1 from loxada_anime.supplier_payment_control where classroom_enabled) then raise exception 'Authorized classroom supplier payment is disabled' using errcode='55000';end if;
 -- Hold if a supplier concern on this commitment remains unresolved; no unsupported payout.
 if exists(select 1 from loxada_anime.support_case z join loxada_anime.supply_commitment c on c.id=o.commitment_id where z.state<>'resolved' and ((z.context_kind='inquiry' and z.context_id=c.inquiry_id) or (z.context_kind='delivery' and exists(select 1 from loxada_anime.media_delivery d where d.id=z.context_id and d.commitment_id=c.id)))) then raise exception 'Resolve contractual concern before settlement' using errcode='55000';end if;
 insert into loxada_anime.supplier_settlement(obligation_id,amount_minor,currency,requested_by,operation_key) values(o.id,o.amount_minor,o.currency,a,p_key) returning id into r;return r;
end $$;
create function public.anime_supplier_settlement_confirm(p_settlement uuid,p_confirm boolean) returns uuid language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;x loxada_anime.supplier_settlement%rowtype;o loxada_anime.supplier_obligation%rowtype;r uuid;
begin
 a:=loxada_link.require_operator();select * into strict x from loxada_anime.supplier_settlement where id=p_settlement;
 select * into strict o from loxada_anime.supplier_obligation where id=x.obligation_id for update;
 select id into r from loxada_anime.supplier_settlement_money where settlement_id=x.id;if found then return r;end if;
 if p_confirm is distinct from true or not exists(select 1 from loxada_anime.supplier_payment_control where classroom_enabled) then raise exception 'Explicit authorized classroom confirmation required' using errcode='55000';end if;
 if (x.amount_minor,x.currency) is distinct from (o.amount_minor,o.currency) then raise exception 'Settlement evidence changed' using errcode='55000';end if;
 if exists(select 1 from loxada_anime.support_case z join loxada_anime.supply_commitment c on c.id=o.commitment_id where z.state<>'resolved' and ((z.context_kind='inquiry' and z.context_id=c.inquiry_id) or (z.context_kind='delivery' and exists(select 1 from loxada_anime.media_delivery d where d.id=z.context_id and d.commitment_id=c.id)))) then raise exception 'Resolve contractual concern before confirmation' using errcode='55000';end if;
 insert into loxada_anime.supplier_settlement_money(settlement_id,amount_minor,currency,provider,provider_object,confirmed_by) values(x.id,x.amount_minor,x.currency,'classroom','classroom-supplier:'||x.id::text,a) returning id into r;return r;
end $$;
create function public.anime_supplier_payments() returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare a loxada_anime.account%rowtype;
begin
 a:=loxada_anime.media_actor();
 return jsonb_build_object('enabled',case when a.role='administrator' then (select classroom_enabled from loxada_anime.supplier_payment_control) else false end,'contracts',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'inquiry_id',c.inquiry_id,'subject',q.subject,'supplier',case when a.role='administrator' then u.display_name end,'amount_minor',c.amount_minor,'schedule',c.scope#>'{terms,payment_schedule}','terms',c.scope#>>'{terms,payment_terms}','earned',coalesce((select sum(e.amount_minor) from loxada_anime.supplier_earning e where e.commitment_id=c.id),0),'obligations',coalesce((select jsonb_agg(jsonb_build_object('id',o.id,'line',o.line_no,'kind',o.kind,'amount_minor',o.amount_minor,'trigger_at',o.trigger_at,'settlement_id',s.id,'confirmed_at',m.confirmed_at,'reference',m.provider_object) order by o.line_no,o.kind) from loxada_anime.supplier_obligation o left join loxada_anime.supplier_settlement s on s.obligation_id=o.id left join loxada_anime.supplier_settlement_money m on m.settlement_id=s.id where o.commitment_id=c.id),'[]'::jsonb)) order by c.bound_at desc,c.id) from loxada_anime.supply_commitment c join loxada_anime.supply_inquiry q on q.id=c.inquiry_id join loxada_anime.account u on u.id=q.supplier_id where a.role='administrator' or (c.scope->>'supplier_id'=a.id::text and c.scope->>'supplier_role'=a.role)),'[]'::jsonb));
end $$;
revoke all on function loxada_anime.validate_supplier_schedule(jsonb),loxada_anime.recognize_supplier(uuid),loxada_anime.supplier_binding_trigger(),loxada_anime.supplier_acceptance_trigger(),public.anime_supplier_settlement_request(uuid,uuid),public.anime_supplier_settlement_confirm(uuid,boolean),public.anime_supplier_payments() from public,anon,authenticated;
grant execute on function public.anime_supplier_settlement_request(uuid,uuid),public.anime_supplier_settlement_confirm(uuid,boolean),public.anime_supplier_payments() to authenticated;
