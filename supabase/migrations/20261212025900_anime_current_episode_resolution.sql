CREATE OR REPLACE FUNCTION public.anime_support_change(p_case uuid, p_action text, p_message text, p_expected bigint, p_key uuid, p_root uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare a loxada_anime.account%rowtype;c loxada_anime.support_case%rowtype;q jsonb;r jsonb;next_state text;hidden boolean:=false;
begin
 a:=loxada_anime.support_actor();q:=jsonb_build_object('case',p_case,'action',p_action,'message',p_message,'expected',p_expected,'root',p_root);r:=loxada_anime.support_replay(a.id,p_key,q);if r is not null then return r;end if;
 select * into c from loxada_anime.support_case where id=p_case and (a.role='administrator' or participant_id=a.id) for update;
 if not found then raise exception 'Not authorized' using errcode='42501';end if;
 if c.revision is distinct from p_expected then raise exception 'Case changed; refresh' using errcode='40001';end if;
 if length(coalesce(btrim(p_message),'')) not between 1 and 4000 then raise exception 'Actual response or evidence required' using errcode='22023';end if;
 next_state:=c.state;
 if p_action='confirm_resolution' and a.role<>'administrator' and c.state<>'resolved' and c.participant_id=a.id then null;
 elsif p_action='respond' and c.state<>'resolved' then if c.state='awaiting_participant' and a.role<>'administrator' then next_state:='investigating';end if;
 elsif p_action='reopen' and c.state='resolved' then next_state:='open';
 elsif a.role='administrator' and c.state<>'resolved' then
  if p_action='claim' and c.state in ('open','investigating','awaiting_participant') then c.owner_id:=a.id;next_state:='investigating';
  elsif p_action='request_evidence' and c.owner_id=a.id and c.state in ('open','investigating','awaiting_participant') then next_state:='awaiting_participant';
  elsif p_action='group' and c.owner_id=a.id and p_root<>c.id and exists(select 1 from loxada_anime.support_case where id=p_root and root_case_id is null) and not exists(select 1 from loxada_anime.support_case where root_case_id=c.id) then c.root_case_id:=p_root;hidden:=true;
  elsif p_action='resolve' and c.owner_id=a.id and c.context_kind<>'bill' and c.state='investigating' and (c.context_kind<>'episode' or exists(select 1 from loxada_anime.support_event e where e.case_id=c.id and e.actor_id=c.participant_id and e.kind='confirm_resolution' and not exists(select 1 from loxada_anime.support_event later where later.case_id=c.id and (later.created_at,later.id)>(e.created_at,e.id) and later.kind in ('reopen','respond','request_evidence','claim')))) then next_state:='resolved';
  elsif p_action='resolve' and c.owner_id=a.id and c.context_kind='bill' and c.state='investigating' and exists(select 1 from loxada_anime.subscription_bill where id=c.context_id and state in ('paid','cancelled','refunded')) and not exists(select 1 from loxada_anime.refund_proposal p where p.case_id=c.id and p.state not in ('confirmed','withdrawn')) then next_state:='resolved';
  else raise exception 'Case has unresolved obligations or action unavailable' using errcode='55000';end if;
 else raise exception 'Action unavailable' using errcode='55000';end if;
 update loxada_anime.support_case set state=next_state,owner_id=c.owner_id,root_case_id=c.root_case_id,revision=revision+1,updated_at=clock_timestamp() where id=c.id returning * into c;
 insert into loxada_anime.support_event(case_id,actor_id,kind,message,internal) values(c.id,a.id,p_action,btrim(p_message),hidden);
 return loxada_anime.support_receipt(a.id,p_key,q,jsonb_build_object('id',c.id,'revision',c.revision,'state',c.state));
end $function$
;
