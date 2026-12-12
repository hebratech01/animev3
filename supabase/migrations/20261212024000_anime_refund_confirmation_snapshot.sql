create or replace function public.anime_refund_confirm(p_execution uuid,p_confirm boolean) returns uuid language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;p loxada_anime.refund_proposal%rowtype;c loxada_anime.support_case%rowtype;r loxada_anime.refund_execution%rowtype;b loxada_anime.subscription_bill%rowtype;t timestamptz;
begin
 a:=loxada_link.require_operator();select * into strict r from loxada_anime.refund_execution where id=p_execution;select * into strict p from loxada_anime.refund_proposal where id=r.proposal_id;c:=loxada_anime.refund_lock(p.case_id);select * into strict r from loxada_anime.refund_execution where id=r.id for update;
 if r.state='confirmed' then return r.id;end if;
 if p_confirm is distinct from true or not exists(select 1 from loxada_anime.refund_control where singleton and classroom_enabled) then raise exception 'Explicit classroom confirmation required' using errcode='55000';end if;
 -- No material evidence change between execution intent and local simulator confirmation.
 if c.revision<>p.case_revision or (loxada_anime.refund_snapshot(p.bill_id,p.money_id)-'refunds'::text) is distinct from ((p.evidence->'snapshot')-'refunds'::text) then raise exception 'Changed evidence; hold for reconciliation' using errcode='55000';end if;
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
