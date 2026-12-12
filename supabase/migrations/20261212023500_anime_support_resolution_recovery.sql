create or replace function public.anime_support_change(p_case uuid,p_action text,p_message text,p_expected bigint,p_key uuid,p_root uuid default null) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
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
  elsif p_action='resolve' and c.owner_id=a.id and c.context_kind<>'bill' and c.state='investigating' and (c.context_kind<>'episode' or exists(select 1 from loxada_anime.support_event e where e.case_id=c.id and e.actor_id=c.participant_id and e.kind='confirm_resolution')) then next_state:='resolved';
  elsif p_action='resolve' and c.owner_id=a.id and c.context_kind='bill' and c.state='investigating' and exists(select 1 from loxada_anime.subscription_bill where id=c.context_id and state in ('paid','cancelled','refunded')) and not exists(select 1 from loxada_anime.refund_proposal p where p.case_id=c.id and p.state not in ('confirmed','withdrawn')) then next_state:='resolved';
  else raise exception 'Case has unresolved obligations or action unavailable' using errcode='55000';end if;
 else raise exception 'Action unavailable' using errcode='55000';end if;
 update loxada_anime.support_case set state=next_state,owner_id=c.owner_id,root_case_id=c.root_case_id,revision=revision+1,updated_at=clock_timestamp() where id=c.id returning * into c;
 insert into loxada_anime.support_event(case_id,actor_id,kind,message,internal) values(c.id,a.id,p_action,btrim(p_message),hidden);
 return loxada_anime.support_receipt(a.id,p_key,q,jsonb_build_object('id',c.id,'revision',c.revision,'state',c.state));
end $$;
create or replace function public.anime_subscription_recover(p_bill uuid) returns uuid language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;b loxada_anime.subscription_bill%rowtype;m loxada_anime.subscription_money%rowtype;prev loxada_anime.subscription_period%rowtype;r uuid;t timestamptz;st timestamptz;en timestamptz;anchor integer;
begin
 a:=loxada_link.require_operator();select * into strict b from loxada_anime.subscription_bill where id=p_bill;
 perform 1 from loxada_anime.account where id=b.subscriber_id for update;
 select * into strict b from loxada_anime.subscription_bill where id=p_bill for update;
 select id into r from loxada_anime.subscription_period where bill_id=b.id;
 if b.state='paid' and r is not null then return r;end if;
 if exists(select 1 from loxada_anime.refund_execution r join loxada_anime.refund_proposal p on p.id=r.proposal_id where p.bill_id=b.id) then raise exception 'Refund execution or confirmed refund prevents activation' using errcode='55000';end if;
 if b.state<>'paid_unfulfilled' or not exists(select 1 from loxada_anime.account where id=b.subscriber_id and active and role='subscriber') then raise exception 'Recovery prerequisites unavailable' using errcode='55000';end if;
 select * into strict m from loxada_anime.subscription_money where bill_id=b.id and allocated and amount_minor=b.amount_minor and currency=b.currency;
 if (select count(*) from loxada_anime.subscription_money where bill_id=b.id)<>1 then raise exception 'Payment requires independent reconciliation' using errcode='55000';end if;
 t:=clock_timestamp();select * into prev from loxada_anime.subscription_period where subscriber_id=b.subscriber_id order by ends_at desc limit 1;
 if prev.ends_at>t then st:=prev.ends_at;anchor:=prev.anchor_day;else st:=t;anchor:=extract(day from t at time zone 'Asia/Manila')::integer;end if;
 en:=loxada_anime.subscription_month_end(st,anchor);
 if exists(select 1 from loxada_anime.subscription_period where subscriber_id=b.subscriber_id and starts_at<en and ends_at>st) then raise exception 'Interval conflict' using errcode='55000';end if;
 insert into loxada_anime.subscription_period(subscriber_id,bill_id,version_id,money_id,starts_at,ends_at,anchor_day,previous_id,activated_at) values(b.subscriber_id,b.id,b.version_id,m.id,st,en,anchor,prev.id,t) returning id into r;
 update loxada_anime.subscription_bill set state='paid' where id=b.id;return r;
end $$;

create function public.anime_case_recover(p_case uuid,p_expected bigint,p_key uuid) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare a loxada_anime.account%rowtype;c loxada_anime.support_case%rowtype;r uuid;q jsonb;x jsonb;
begin
 a:=loxada_anime.support_actor();if a.role<>'administrator' then raise exception 'Not authorized' using errcode='42501';end if;
 q:=jsonb_build_object('kind','recover','case',p_case,'expected',p_expected);
 x:=loxada_anime.support_replay(a.id,p_key,q);if x is not null then return x;end if;
 c:=loxada_anime.refund_lock(p_case);
 if c.owner_id is distinct from a.id or c.state<>'investigating' or c.revision is distinct from p_expected or exists(select 1 from loxada_anime.refund_proposal p where p.bill_id=c.context_id and p.state not in ('withdrawn','confirmed')) then raise exception 'Assigned case and unconflicted recovery required' using errcode='55000';end if;
 r:=public.anime_subscription_recover(c.context_id);
 update loxada_anime.support_case set revision=revision+1,updated_at=clock_timestamp() where id=c.id returning * into c;
 insert into loxada_anime.support_event(case_id,actor_id,kind,message) values(c.id,a.id,'service_recovered','Verified paid interval activation recovered without another charge. Confirm resolution of the reported concern.');
 return loxada_anime.support_receipt(a.id,p_key,q,jsonb_build_object('period',r,'revision',c.revision));
end $$;
create function public.anime_refund_withdraw(p_proposal uuid,p_reason text) returns uuid language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;p loxada_anime.refund_proposal%rowtype;c loxada_anime.support_case%rowtype;g loxada_anime.refund_grant%rowtype;
begin
 a:=loxada_link.require_operator();select * into strict p from loxada_anime.refund_proposal where id=p_proposal;c:=loxada_anime.refund_lock(p.case_id);select * into strict p from loxada_anime.refund_proposal where id=p.id for update;
 if a is distinct from p.proposer and a is distinct from c.owner_id then raise exception 'Not authorized' using errcode='42501';end if;
 if p.state='withdrawn' then return p.id;end if;
 if length(coalesce(btrim(p_reason),'')) not between 1 and 4000 or p.state not in ('proposed','assessed','authorized') or exists(select 1 from loxada_anime.refund_execution where proposal_id=p.id) then raise exception 'Await authoritative outcome; cannot withdraw execution' using errcode='55000';end if;
 if p.state='authorized' then
 select * into strict g from loxada_anime.refund_grant where proposal_id=p.id;
 perform loxada_link.enqueue('hq-v3-classroom','anime.refund.terminal',g.id::text,jsonb_build_object('authority_id',g.id,'proposal_id',p.id,'evidence_hash',g.evidence_hash,'amount_minor',g.amount_minor::text,'currency',g.currency,'disposition','never_consumed','operation_id',null));
 end if;
 update loxada_anime.refund_proposal set state='withdrawn' where id=p.id;
 update loxada_anime.support_case set state='investigating',revision=revision+1,updated_at=clock_timestamp() where id=c.id;
 insert into loxada_anime.support_event(case_id,actor_id,kind,message,internal) values(c.id,a,'refund_withdrawn',btrim(p_reason),true);
 return p.id;
end $$;
create function public.anime_refund_receipts() returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare a uuid;begin
 select id into a from loxada_anime.account where auth_id=loxada_enrollment.subject() and active and role='subscriber';
 if a is null then raise exception 'Not authorized' using errcode='42501';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'bill_id',p.bill_id,'case_id',p.case_id,'amount_minor',r.amount_minor,'currency',r.currency,'confirmed_at',r.confirmed_at,'provider_object',r.provider_object) order by r.confirmed_at desc) from loxada_anime.refund_execution r join loxada_anime.refund_proposal p on p.id=r.proposal_id join loxada_anime.subscription_bill b on b.id=p.bill_id where b.subscriber_id=a and r.state='confirmed'),'[]'::jsonb);
end $$;
revoke all on function public.anime_case_recover(uuid,bigint,uuid),public.anime_refund_withdraw(uuid,text),public.anime_refund_receipts() from public,anon,authenticated;
grant execute on function public.anime_case_recover(uuid,bigint,uuid),public.anime_refund_withdraw(uuid,text),public.anime_refund_receipts() to authenticated;
