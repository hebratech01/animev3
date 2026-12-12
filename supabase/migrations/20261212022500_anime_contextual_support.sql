-- FR-22/CMD07; exact participant context, separate case obligations, append-only timeline.
do $$ begin if loxada_link.identity() is distinct from 'anime-v3-classroom' then raise exception 'Wrong department';end if;end $$;
create table loxada_anime.support_case(
 id uuid primary key default gen_random_uuid(),participant_id uuid not null references loxada_anime.account(id),
 opened_by uuid not null references loxada_anime.account(id),context_kind text not null check(context_kind in ('general','episode','bill','inquiry','delivery')),context_id uuid,
 subject text not null check(length(subject) between 1 and 200),state text not null default 'open' check(state in ('open','investigating','awaiting_participant','awaiting_authority','executing','resolved')),
 owner_id uuid references loxada_anime.account(id),root_case_id uuid references loxada_anime.support_case(id),revision bigint not null default 1,created_at timestamptz not null default clock_timestamp(),updated_at timestamptz not null default clock_timestamp(),
 check((context_kind='general')=(context_id is null))
);
create index anime_support_participant on loxada_anime.support_case(participant_id,updated_at desc);
create table loxada_anime.support_event(
 id uuid primary key default gen_random_uuid(),case_id uuid not null references loxada_anime.support_case(id),actor_id uuid not null references loxada_anime.account(id),kind text not null,
 message text not null check(length(message) between 1 and 4000),internal boolean not null default false,created_at timestamptz not null default clock_timestamp()
);
create index anime_support_event_case on loxada_anime.support_event(case_id,created_at,id);
create table loxada_anime.support_operation(
 actor_id uuid not null references loxada_anime.account(id),operation_key uuid not null,request jsonb not null,result jsonb not null,primary key(actor_id,operation_key)
);
do $$ declare n text;begin foreach n in array array['support_case','support_event','support_operation'] loop execute format('alter table loxada_anime.%I enable row level security',n);execute format('revoke all on loxada_anime.%I from public,anon,authenticated',n);end loop;end $$;
create function loxada_anime.support_actor() returns loxada_anime.account language plpgsql set search_path=pg_catalog as $$
declare a loxada_anime.account%rowtype;begin select * into a from loxada_anime.account where auth_id=loxada_enrollment.subject() and active and role in ('administrator','subscriber','licensor','production_contractor') for update;if not found then raise exception 'Not authorized' using errcode='42501';end if;return a;end $$;
create function loxada_anime.support_replay(p_actor uuid,p_key uuid,p_request jsonb) returns jsonb language plpgsql set search_path=pg_catalog as $$
declare o loxada_anime.support_operation%rowtype;begin if p_key is null then raise exception 'Operation identity required' using errcode='22023';end if;select * into o from loxada_anime.support_operation where actor_id=p_actor and operation_key=p_key;if found then if o.request is distinct from p_request then raise exception 'Changed operation' using errcode='22023';end if;return o.result;end if;return null;end $$;
create function loxada_anime.support_receipt(p_actor uuid,p_key uuid,p_request jsonb,p_result jsonb) returns jsonb language plpgsql set search_path=pg_catalog as $$
begin insert into loxada_anime.support_operation values(p_actor,p_key,p_request,p_result);return p_result;end $$;
create function public.anime_support_open(p_kind text,p_context uuid,p_subject text,p_message text,p_key uuid) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare a loxada_anime.account%rowtype;owner uuid;q jsonb;r jsonb;c uuid;
begin
 a:=loxada_anime.support_actor();q:=jsonb_build_object('kind',p_kind,'context',p_context,'subject',p_subject,'message',p_message);r:=loxada_anime.support_replay(a.id,p_key,q);if r is not null then return r;end if;
 if length(coalesce(btrim(p_subject),'')) not between 1 and 200 or length(coalesce(btrim(p_message),'')) not between 1 and 4000 then raise exception 'Issue and evidence required' using errcode='22023';end if;
 if p_kind='general' and p_context is null then owner:=a.id;
 elsif p_kind='bill' then select subscriber_id into owner from loxada_anime.subscription_bill where id=p_context and (a.role='administrator' or subscriber_id=a.id);
 elsif p_kind='inquiry' then select supplier_id into owner from loxada_anime.supply_inquiry where id=p_context and (a.role='administrator' or supplier_id=a.id);
 elsif p_kind='delivery' then select supplier_id into owner from loxada_anime.media_delivery where id=p_context and (a.role='administrator' or supplier_id=a.id);
 elsif p_kind='episode' and a.role='subscriber' and (exists(select 1 from loxada_anime.discovery_rows(statement_timestamp()) where episode_id=p_context) or exists(select 1 from loxada_anime.watch_progress where subscriber_id=a.id and episode_id=p_context)) then owner:=a.id;
 end if;
 if owner is null then raise exception 'Context unavailable or not authorized' using errcode='42501';end if;
 insert into loxada_anime.support_case(participant_id,opened_by,context_kind,context_id,subject,owner_id) values(owner,a.id,p_kind,p_context,btrim(p_subject),case when a.role='administrator' then a.id end) returning id into c;
 insert into loxada_anime.support_event(case_id,actor_id,kind,message) values(c,a.id,'opened',btrim(p_message));
 return loxada_anime.support_receipt(a.id,p_key,q,jsonb_build_object('id',c,'revision',1));
end $$;
create function public.anime_support_change(p_case uuid,p_action text,p_message text,p_expected bigint,p_key uuid,p_root uuid default null) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare a loxada_anime.account%rowtype;c loxada_anime.support_case%rowtype;q jsonb;r jsonb;next_state text;hidden boolean:=false;
begin
 a:=loxada_anime.support_actor();q:=jsonb_build_object('case',p_case,'action',p_action,'message',p_message,'expected',p_expected,'root',p_root);r:=loxada_anime.support_replay(a.id,p_key,q);if r is not null then return r;end if;
 select * into c from loxada_anime.support_case where id=p_case and (a.role='administrator' or participant_id=a.id) for update;
 if not found then raise exception 'Not authorized' using errcode='42501';end if;
 if c.revision is distinct from p_expected then raise exception 'Case changed; refresh' using errcode='40001';end if;
 if length(coalesce(btrim(p_message),'')) not between 1 and 4000 then raise exception 'Actual response or evidence required' using errcode='22023';end if;
 next_state:=c.state;
 if p_action='respond' and c.state<>'resolved' then if c.state='awaiting_participant' and a.role<>'administrator' then next_state:='investigating';end if;
 elsif p_action='reopen' and c.state='resolved' then next_state:='open';
 elsif a.role='administrator' and c.state<>'resolved' then
  if p_action='claim' and c.state in ('open','investigating','awaiting_participant') then c.owner_id:=a.id;next_state:='investigating';
  elsif p_action='request_evidence' and c.owner_id=a.id and c.state in ('open','investigating','awaiting_participant') then next_state:='awaiting_participant';
  elsif p_action='group' and c.owner_id=a.id and p_root<>c.id and exists(select 1 from loxada_anime.support_case where id=p_root and root_case_id is null) and not exists(select 1 from loxada_anime.support_case where root_case_id=c.id) then c.root_case_id:=p_root;hidden:=true;
  elsif p_action='resolve' and c.owner_id=a.id and c.context_kind<>'bill' and c.state='investigating' then next_state:='resolved';
  elsif p_action='resolve' and c.owner_id=a.id and c.context_kind='bill' and c.state='investigating' and exists(select 1 from loxada_anime.subscription_bill where id=c.context_id and state in ('paid','cancelled')) then next_state:='resolved';
  else raise exception 'Case has unresolved obligations or action unavailable' using errcode='55000';end if;
 else raise exception 'Action unavailable' using errcode='55000';end if;
 update loxada_anime.support_case set state=next_state,owner_id=c.owner_id,root_case_id=c.root_case_id,revision=revision+1,updated_at=clock_timestamp() where id=c.id returning * into c;
 insert into loxada_anime.support_event(case_id,actor_id,kind,message,internal) values(c.id,a.id,p_action,btrim(p_message),hidden);
 return loxada_anime.support_receipt(a.id,p_key,q,jsonb_build_object('id',c.id,'revision',c.revision,'state',c.state));
end $$;
create function public.anime_support_workspace(p_case uuid default null) returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare a loxada_anime.account%rowtype;
begin
 select * into a from loxada_anime.account where auth_id=loxada_enrollment.subject() and active and role in ('administrator','subscriber','licensor','production_contractor');if not found then raise exception 'Not authorized' using errcode='42501';end if;
 return jsonb_build_object('actor',a.id,'role',a.role,'cases',coalesce((select jsonb_agg(x order by x->>'updated_at' desc) from(select jsonb_build_object('id',c.id,'context_kind',c.context_kind,'context_id',c.context_id,'subject',c.subject,'state',c.state,'revision',c.revision,'updated_at',c.updated_at,'mine',c.owner_id=a.id,'participant',case when a.role='administrator' then u.display_name end,'root',case when a.role='administrator' then c.root_case_id end,'events',case when p_case is not null then coalesce((select jsonb_agg(jsonb_build_object('kind',e.kind,'message',e.message,'staff',r.role='administrator','internal',e.internal,'at',e.created_at) order by e.created_at,e.id) from loxada_anime.support_event e join loxada_anime.account r on r.id=e.actor_id where e.case_id=c.id and (a.role='administrator' or not e.internal)),'[]'::jsonb) else '[]'::jsonb end) x from loxada_anime.support_case c join loxada_anime.account u on u.id=c.participant_id where (a.role='administrator' or c.participant_id=a.id) and (p_case is null or c.id=p_case) order by c.updated_at desc,c.id limit 100) v),'[]'::jsonb));
end $$;
revoke all on function loxada_anime.support_actor(),loxada_anime.support_replay(uuid,uuid,jsonb),loxada_anime.support_receipt(uuid,uuid,jsonb,jsonb),public.anime_support_open(text,uuid,text,text,uuid),public.anime_support_change(uuid,text,text,bigint,uuid,uuid),public.anime_support_workspace(uuid) from public,anon,authenticated;
grant execute on function public.anime_support_open(text,uuid,text,text,uuid),public.anime_support_change(uuid,text,text,bigint,uuid,uuid),public.anime_support_workspace(uuid) to authenticated;
