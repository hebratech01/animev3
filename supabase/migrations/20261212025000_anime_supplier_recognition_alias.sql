create or replace function loxada_anime.recognize_supplier(p_commitment uuid) returns void language plpgsql set search_path=pg_catalog as $$
declare c loxada_anime.supply_commitment%rowtype;t jsonb;s jsonb;n integer;i integer;amount bigint;adv bigint;d loxada_anime.media_delivery%rowtype;ins loxada_anime.media_inspection%rowtype;full_at timestamptz;earned_at timestamptz;
begin
 select * into strict c from loxada_anime.supply_commitment where id=p_commitment for update;
 t:=c.scope->'terms';s:=t->'payment_schedule';if s is null then return;end if;
 perform loxada_anime.validate_supplier_schedule(t);n:=jsonb_array_length(t->'lines');
 if (select sum((x->>'amount_minor')::bigint) from jsonb_array_elements(t->'lines') x)<>c.amount_minor then raise exception 'Contract total inconsistent';end if;
 select case when count(distinct md.line_no)=n then max(mi.created_at) end into full_at from loxada_anime.media_delivery md join loxada_anime.media_inspection mi on mi.delivery_id=md.id and mi.decision='accepted' where md.commitment_id=c.id and md.state='accepted';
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
