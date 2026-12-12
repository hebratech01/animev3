create or replace function loxada_anime.completion_snapshot(p_commitment uuid) returns jsonb language plpgsql stable set search_path=pg_catalog as $$
declare c loxada_anime.supply_commitment%rowtype;t jsonb;n integer;terminated jsonb;surviving bigint;accepted_count integer;earned bigint;due bigint;paid bigint;open_cases integer;rights_end date;complete boolean;
begin
 select * into strict c from loxada_anime.supply_commitment where id=p_commitment;t:=c.scope->'terms';n:=jsonb_array_length(t->'lines');
 select evidence->'remaining',surviving_minor into terminated,surviving from loxada_anime.contract_termination where commitment_id=c.id and state='effective';
 terminated:=coalesce(terminated,'[]');surviving:=coalesce(surviving,c.amount_minor);
 select count(distinct line_no) into accepted_count from loxada_anime.media_delivery where commitment_id=c.id and state='accepted';
 select coalesce(sum(amount_minor),0) into earned from loxada_anime.supplier_earning where commitment_id=c.id;
 select coalesce(sum(o.amount_minor),0),coalesce(sum(m.amount_minor),0) into due,paid from loxada_anime.supplier_obligation o left join loxada_anime.supplier_settlement s on s.obligation_id=o.id left join loxada_anime.supplier_settlement_money m on m.settlement_id=s.id where o.commitment_id=c.id;
 select max((x.line->>'rights_until')::date) into rights_end from jsonb_array_elements(t->'lines') with ordinality x(line,i) where not exists(select 1 from jsonb_array_elements(terminated) z where (z->>'line_no')::integer=x.i);
 select greatest(rights_end,max(r.valid_until)) into rights_end from loxada_anime.catalog_right r where r.commitment_id=c.id;
 open_cases:=loxada_anime.contract_open_cases(c.id);
 complete:=t ? 'payment_schedule' and accepted_count+jsonb_array_length(terminated)=n and earned=surviving and due=surviving and paid=due and open_cases=0 and not exists(select 1 from loxada_anime.contract_termination where commitment_id=c.id and state in ('proposed','agreed','requested'));
 return jsonb_build_object('contract_minor',c.amount_minor,'surviving_minor',surviving,'contracted_lines',n,'accepted_lines',accepted_count,'terminated_lines',jsonb_array_length(terminated),'earned_minor',earned,'due_minor',due,'paid_minor',paid,'open_cases',open_cases,'structured_terms',t ? 'payment_schedule','supply_financial_ready',complete,'rights_until',rights_end,'rights_elapsed',rights_end is null or rights_end<=(statement_timestamp() at time zone 'Asia/Manila')::date,
 'acceptance_evidence',coalesce((select jsonb_agg(jsonb_build_object('line',e.line_no,'delivery',e.delivery_id,'inspection',e.inspection_id,'amount_minor',e.amount_minor) order by e.line_no) from loxada_anime.supplier_earning e where e.commitment_id=c.id),'[]'::jsonb),
 'settlement_evidence',coalesce((select jsonb_agg(jsonb_build_object('obligation',o.id,'money',m.id,'amount_minor',m.amount_minor) order by o.id) from loxada_anime.supplier_obligation o join loxada_anime.supplier_settlement s on s.obligation_id=o.id join loxada_anime.supplier_settlement_money m on m.settlement_id=s.id where o.commitment_id=c.id),'[]'::jsonb));
end $$;
 
-- Serialize relevant support changes against contract closure and termination evidence.
create function loxada_anime.lock_contract_case() returns trigger language plpgsql set search_path=pg_catalog as $$
begin
 if new.context_kind='inquiry' then perform 1 from loxada_anime.supply_commitment where inquiry_id=new.context_id for update;
 elsif new.context_kind='delivery' then perform 1 from loxada_anime.supply_commitment c join loxada_anime.media_delivery d on d.commitment_id=c.id where d.id=new.context_id for update of c;end if;
 return new;
end $$;
create trigger anime_contract_case_lock before insert or update on loxada_anime.support_case for each row execute function loxada_anime.lock_contract_case();
revoke all on function loxada_anime.lock_contract_case() from public,anon,authenticated;
