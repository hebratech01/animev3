begin;
do $$
declare dispatch_body text;refund_body text;termination_body text;constraint_body text;
begin
 if loxada_link.identity() is distinct from 'anime-v3-classroom' then raise exception 'Wrong department';end if;
 if not exists(select 1 from loxada_link.peer_key where peer='hq-v3-classroom' and direction='send' and enabled
  and capabilities @> array['anime.refund.request','anime.refund.terminal','anime.termination.request']::text[]) then
  raise exception 'Anime outbound HQ exceptional capabilities missing';end if;
 if not exists(select 1 from loxada_link.peer_key where peer='hq-v3-classroom' and direction='receive' and enabled
  and capabilities @> array['anime.refund.delegation','anime.refund.grant','anime.refund.no_grant','anime.termination.decision']::text[]) then
  raise exception 'Anime inbound HQ exceptional capabilities missing';end if;
 if not exists(select 1 from loxada_link.worker_peer_config where peer='hq-v3-classroom' and enabled) then raise exception 'HQ outbound worker not configured';end if;
 if not exists(select 1 from cron.job where active and command='call loxada_link.run_peer_worker()') then raise exception 'Anime outbound scheduled worker missing';end if;
 select pg_get_functiondef('loxada_link.dispatch(text,text,jsonb)'::regprocedure) into dispatch_body;
 if dispatch_body not like '%anime.refund.no_grant%' then raise exception 'Anime HQ refund decline receiver missing';end if;
 select pg_get_functiondef('public.anime_refund_request(uuid)'::regprocedure) into refund_body;
 select pg_get_functiondef('public.anime_termination_request(uuid)'::regprocedure) into termination_body;
 if refund_body not like '%require_hq_exceptional_capabilities%' or termination_body not like '%require_hq_exceptional_capabilities%' then
  raise exception 'Anime refund/termination capability preflight missing';end if;
 select pg_get_constraintdef(oid) into constraint_body from pg_constraint where conrelid='loxada_anime.refund_proposal'::regclass and conname='refund_proposal_state_check';
 if constraint_body not like '%declined%' then raise exception 'HQ decline state not permitted';end if;
end $$;
select 'Anime HQ exceptional authority capability regression passed' result;
rollback;
