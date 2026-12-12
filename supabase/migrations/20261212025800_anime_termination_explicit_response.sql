create or replace function public.anime_termination_respond(p_termination uuid,p_hash text,p_action text) returns text language plpgsql security definer set search_path=pg_catalog as $$
declare a loxada_anime.account%rowtype;c loxada_anime.supply_commitment%rowtype;t loxada_anime.contract_termination%rowtype;opposite boolean;e jsonb;
begin
 a:=loxada_anime.media_actor();select * into strict t from loxada_anime.contract_termination where id=p_termination;
 c:=loxada_anime.media_scope(t.commitment_id);perform 1 from loxada_anime.account where id=a.id for update;perform 1 from loxada_anime.supply_commitment where id=c.id for update;
 select * into strict t from loxada_anime.contract_termination where id=t.id for update;
 if p_hash is distinct from t.evidence_hash or coalesce(p_action,'') not in ('agree','decline','withdraw') then raise exception 'Exact proposal required' using errcode='22023';end if;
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
