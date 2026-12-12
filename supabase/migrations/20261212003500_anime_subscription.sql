-- FR-18/AN08 P04. No default price or enabled payment channel.
do $$ begin if loxada_link.identity() is distinct from 'anime-v3-classroom' then raise exception 'Wrong department';end if;end $$;
create table loxada_anime.subscription_control(
 singleton boolean primary key default true check(singleton),plan_publication_enabled boolean not null default false,classroom_payment_enabled boolean not null default false,
 authorization_reference text,check(not(plan_publication_enabled or classroom_payment_enabled) or length(btrim(coalesce(authorization_reference,'')))>0)
);
insert into loxada_anime.subscription_control(singleton) values(true);
create table loxada_anime.subscription_plan_version(
 id uuid primary key default gen_random_uuid(),name text not null,amount_minor bigint not null check(amount_minor between 1 and 999999999999),
 currency text not null default 'PHP' check(currency='PHP'),billing_unit text not null default 'month' check(billing_unit='month'),billing_interval integer not null default 1 check(billing_interval=1),
 catalog_scope text not null default 'eligible_catalog' check(catalog_scope='eligible_catalog'),benefits text not null,terms text not null,effective_from timestamptz not null,effective_until timestamptz,
 proposed_by uuid not null references loxada_anime.account(id),operation_key uuid not null unique,created_at timestamptz not null default clock_timestamp(),
 check(effective_until is null or effective_until>effective_from)
);
create table loxada_anime.subscription_publication(
 id uuid primary key default gen_random_uuid(),version_id uuid not null unique references loxada_anime.subscription_plan_version(id),approved_by uuid not null references loxada_anime.account(id),
 authority_reference text not null,approval_evidence text not null,operation_key uuid not null unique,created_at timestamptz not null default clock_timestamp()
);
create table loxada_anime.subscription_bill(
 id uuid primary key default gen_random_uuid(),subscriber_id uuid not null references loxada_anime.account(id),version_id uuid not null references loxada_anime.subscription_plan_version(id),
 amount_minor bigint not null check(amount_minor>0),currency text not null check(currency='PHP'),accepted_terms jsonb not null,
 operation_key uuid not null,accepted_at timestamptz not null default clock_timestamp(),state text not null default 'pending' check(state in ('pending','cancelled','paid','reconciliation','paid_unfulfilled')),
 unique(subscriber_id,operation_key)
);
create unique index anime_subscription_one_pending on loxada_anime.subscription_bill(subscriber_id) where state in ('pending','reconciliation','paid_unfulfilled');
create table loxada_anime.subscription_money(
 id uuid primary key default gen_random_uuid(),bill_id uuid not null references loxada_anime.subscription_bill(id),
 provider text not null check(provider='classroom'),provider_object text not null,provider_event text not null,
 amount_minor bigint not null check(amount_minor>0),currency text not null,confirmed_at timestamptz not null,
 allocated boolean not null,recorded_at timestamptz not null default clock_timestamp(),
 unique(provider,provider_object),unique(provider,provider_event)
);
create unique index anime_subscription_one_allocated_money on loxada_anime.subscription_money(bill_id) where allocated;
create table loxada_anime.subscription_period(
 id uuid primary key default gen_random_uuid(),subscriber_id uuid not null references loxada_anime.account(id),bill_id uuid not null unique references loxada_anime.subscription_bill(id),
 version_id uuid not null references loxada_anime.subscription_plan_version(id),money_id uuid not null unique references loxada_anime.subscription_money(id),
 starts_at timestamptz not null,ends_at timestamptz not null check(ends_at>starts_at),anchor_day integer not null check(anchor_day between 1 and 31),
 previous_id uuid references loxada_anime.subscription_period(id),activated_at timestamptz not null default clock_timestamp()
);
create index anime_subscription_period_owner on loxada_anime.subscription_period(subscriber_id,ends_at desc);
do $$ declare t text;begin foreach t in array array['subscription_control','subscription_plan_version','subscription_publication','subscription_bill','subscription_money','subscription_period'] loop execute format('alter table loxada_anime.%I enable row level security',t);execute format('revoke all on loxada_anime.%I from public,anon,authenticated',t);end loop;end $$;
create function loxada_anime.subscription_actor() returns uuid language plpgsql set search_path=pg_catalog as $$
declare a uuid;begin select id into a from loxada_anime.account where auth_id=loxada_enrollment.subject() and active and role='subscriber' for update;if a is null then raise exception 'Not authorized' using errcode='42501';end if;return a;end $$;
-- The latest published start supersedes earlier terms prospectively; expired latest never falls back.
create function loxada_anime.subscription_current(p_at timestamptz) returns loxada_anime.subscription_plan_version language sql stable set search_path=pg_catalog as $$
 select v.* from (select p.* from loxada_anime.subscription_plan_version p join loxada_anime.subscription_publication x on x.version_id=p.id where p.effective_from<=p_at order by p.effective_from desc limit 1) v where v.effective_until is null or v.effective_until>p_at
$$;
create function loxada_anime.subscription_month_end(p_start timestamptz,p_anchor integer) returns timestamptz language sql immutable strict set search_path=pg_catalog as $$
 select (date_trunc('month',p_start at time zone 'Asia/Manila')+interval '1 month'+ (least(p_anchor,extract(day from date_trunc('month',p_start at time zone 'Asia/Manila')+interval '2 months - 1 day')::integer)-1)*interval '1 day'+((p_start at time zone 'Asia/Manila')::time)) at time zone 'Asia/Manila'
$$;
create function public.anime_plan_draft(p_name text,p_minor bigint,p_benefits text,p_terms text,p_start timestamptz,p_end timestamptz,p_key uuid) returns uuid language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;v loxada_anime.subscription_plan_version%rowtype;r uuid;
begin
 a:=loxada_link.require_operator();
 if p_key is null or length(coalesce(btrim(p_name),'')) not between 1 and 200 or p_minor is null or p_minor not between 1 and 999999999999 or length(coalesce(btrim(p_benefits),'')) not between 1 and 4000 or length(coalesce(btrim(p_terms),'')) not between 1 and 8000 or p_start is null or (p_end is not null and p_end<=p_start) then raise exception 'Exact positive price, benefits, terms and effective window required' using errcode='22023';end if;
 select * into v from loxada_anime.subscription_plan_version where operation_key=p_key;
 if found then if (v.name,v.amount_minor,v.benefits,v.terms,v.effective_from,v.effective_until) is distinct from (btrim(p_name),p_minor,btrim(p_benefits),btrim(p_terms),p_start,p_end) then raise exception 'Changed plan draft' using errcode='22023';end if;return v.id;end if;
 insert into loxada_anime.subscription_plan_version(name,amount_minor,benefits,terms,effective_from,effective_until,proposed_by,operation_key) values(btrim(p_name),p_minor,btrim(p_benefits),btrim(p_terms),p_start,p_end,a,p_key) returning id into r;return r;
end $$;
create function public.anime_plan_publish(p_version uuid,p_evidence text,p_key uuid) returns uuid language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;v loxada_anime.subscription_plan_version%rowtype;c loxada_anime.subscription_control%rowtype;x loxada_anime.subscription_publication%rowtype;r uuid;
begin
 a:=loxada_link.require_operator();select * into strict c from loxada_anime.subscription_control for update;
 select * into strict v from loxada_anime.subscription_plan_version where id=p_version;
 if p_key is null or length(coalesce(btrim(p_evidence),'')) not between 1 and 4000 then raise exception 'Approval evidence required' using errcode='22023';end if;
 select * into x from loxada_anime.subscription_publication where operation_key=p_key;
 if found then if (x.version_id,x.approval_evidence) is distinct from (v.id,btrim(p_evidence)) then raise exception 'Changed approval' using errcode='22023';end if;return x.id;end if;
 if not c.plan_publication_enabled then raise exception 'Plan publication authority is not configured' using errcode='55000';end if;
 if v.effective_from<clock_timestamp() then raise exception 'Use a prospective effective time; prepare a new version' using errcode='22023';end if;
 if exists(select 1 from loxada_anime.subscription_publication p join loxada_anime.subscription_plan_version z on z.id=p.version_id where z.effective_from>=v.effective_from) then raise exception 'A later or same-time version is already published' using errcode='22023';end if;
 insert into loxada_anime.subscription_publication(version_id,approved_by,authority_reference,approval_evidence,operation_key) values(v.id,a,c.authorization_reference,btrim(p_evidence),p_key) returning id into r;return r;
end $$;
create function public.anime_subscription_accept(p_version uuid,p_amount bigint,p_key uuid) returns uuid language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;v loxada_anime.subscription_plan_version%rowtype;b loxada_anime.subscription_bill%rowtype;c loxada_anime.subscription_control%rowtype;r uuid;
begin
 a:=loxada_anime.subscription_actor();select * into strict c from loxada_anime.subscription_control for share;
 if p_key is null then raise exception 'Operation key required' using errcode='22023';end if;
 select * into b from loxada_anime.subscription_bill where subscriber_id=a and operation_key=p_key;
 if found then if (b.version_id,b.amount_minor) is distinct from (p_version,p_amount) then raise exception 'Changed billing operation' using errcode='22023';end if;return b.id;end if;
 if not c.classroom_payment_enabled then raise exception 'Payment is not configured' using errcode='55000';end if;
 v:=loxada_anime.subscription_current(clock_timestamp());
 if v.id is null or (v.id,v.amount_minor) is distinct from (p_version,p_amount) then raise exception 'Plan changed; review current terms' using errcode='40001';end if;
 if exists(select 1 from loxada_anime.subscription_bill where subscriber_id=a and state in ('pending','reconciliation','paid_unfulfilled')) then raise exception 'Resolve existing billing first' using errcode='55000';end if;
 insert into loxada_anime.subscription_bill(subscriber_id,version_id,amount_minor,currency,accepted_terms,operation_key) values(a,v.id,v.amount_minor,v.currency,to_jsonb(v)-array['proposed_by','operation_key'],p_key) returning id into r;return r;
end $$;
create function public.anime_subscription_cancel(p_bill uuid) returns uuid language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;b loxada_anime.subscription_bill%rowtype;
begin
 a:=loxada_anime.subscription_actor();select * into b from loxada_anime.subscription_bill where id=p_bill and subscriber_id=a for update;
 if not found then raise exception 'Not authorized' using errcode='42501';end if;
 if b.state='cancelled' then return b.id;end if;
 if b.state<>'pending' or exists(select 1 from loxada_anime.subscription_money where bill_id=b.id) then raise exception 'Payment outcome needs reconciliation' using errcode='55000';end if;
 update loxada_anime.subscription_bill set state='cancelled' where id=b.id;return b.id;
end $$;
-- Trusted internal effect; not exposed to clients. Only classroom money namespace.
create function loxada_anime.subscription_confirm(p_bill uuid,p_object text,p_event text,p_minor bigint,p_currency text,p_confirmed timestamptz,p_activation timestamptz) returns text language plpgsql set search_path=pg_catalog as $$
declare b loxada_anime.subscription_bill%rowtype;m loxada_anime.subscription_money%rowtype;previous loxada_anime.subscription_period%rowtype;start_at timestamptz;end_at timestamptz;anchor integer;mid uuid;eligible boolean;
begin
 select * into strict b from loxada_anime.subscription_bill where id=p_bill;
 perform 1 from loxada_anime.account where id=b.subscriber_id for update;
 select * into strict b from loxada_anime.subscription_bill where id=p_bill for update;
 if length(coalesce(p_object,''))=0 or length(coalesce(p_event,''))=0 or p_minor is null or p_minor<=0 or p_currency is null or p_confirmed is null or p_activation is null or p_activation<p_confirmed then raise exception 'Invalid trusted outcome' using errcode='22023';end if;
 select * into m from loxada_anime.subscription_money where provider='classroom' and (provider_object=p_object or provider_event=p_event);
 if found then if (m.bill_id,m.provider_object,m.amount_minor,m.currency) is distinct from (b.id,p_object,p_minor,p_currency) then raise exception 'Conflicting payment identity' using errcode='22023';end if;return b.state;end if;
 eligible:=b.state='pending' and b.amount_minor=p_minor and b.currency=p_currency and not exists(select 1 from loxada_anime.subscription_money where bill_id=b.id and allocated);
 insert into loxada_anime.subscription_money(bill_id,provider,provider_object,provider_event,amount_minor,currency,confirmed_at,allocated) values(b.id,'classroom',p_object,p_event,p_minor,p_currency,p_confirmed,eligible) returning id into mid;
 if not eligible then update loxada_anime.subscription_bill set state='reconciliation' where id=b.id;return 'reconciliation';end if;
 if not exists(select 1 from loxada_anime.account where id=b.subscriber_id and active and role='subscriber') then update loxada_anime.subscription_bill set state='paid_unfulfilled' where id=b.id;return 'paid_unfulfilled';end if;
 select * into previous from loxada_anime.subscription_period where subscriber_id=b.subscriber_id order by ends_at desc limit 1;
 if previous.ends_at>p_activation then start_at:=previous.ends_at;anchor:=previous.anchor_day;else start_at:=p_activation;anchor:=extract(day from p_activation at time zone 'Asia/Manila')::integer;end if;
 end_at:=loxada_anime.subscription_month_end(start_at,anchor);
 if exists(select 1 from loxada_anime.subscription_period where subscriber_id=b.subscriber_id and starts_at<end_at and ends_at>start_at) then update loxada_anime.subscription_bill set state='paid_unfulfilled' where id=b.id;return 'paid_unfulfilled';end if;
 insert into loxada_anime.subscription_period(subscriber_id,bill_id,version_id,money_id,starts_at,ends_at,anchor_day,previous_id,activated_at) values(b.subscriber_id,b.id,b.version_id,mid,start_at,end_at,anchor,previous.id,p_activation);
 update loxada_anime.subscription_bill set state='paid' where id=b.id;return 'paid';
end $$;
create function public.anime_subscription_classroom_pay(p_bill uuid,p_confirm boolean) returns text language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;b loxada_anime.subscription_bill%rowtype;c loxada_anime.subscription_control%rowtype;t timestamptz;
begin
 a:=loxada_anime.subscription_actor();select * into b from loxada_anime.subscription_bill where id=p_bill and subscriber_id=a for update;
 if not found then raise exception 'Not authorized' using errcode='42501';end if;
 if p_confirm is distinct from true then raise exception 'Explicit classroom payment consent required' using errcode='22023';end if;
 if b.state='paid' then return b.state;end if;
 select * into strict c from loxada_anime.subscription_control for share;
 if not c.classroom_payment_enabled then raise exception 'Classroom payment unavailable' using errcode='55000';end if;
 if b.state<>'pending' then raise exception 'Resolve billing before payment' using errcode='55000';end if;
 t:=clock_timestamp();
 return loxada_anime.subscription_confirm(b.id,'classroom:'||b.id::text,'confirm:'||b.id::text,b.amount_minor,b.currency,t,t);
end $$;
create function loxada_anime.subscription_active(p_subscriber uuid,p_at timestamptz) returns boolean language sql stable set search_path=pg_catalog as $$
 select exists(select 1 from loxada_anime.subscription_period p join loxada_anime.account a on a.id=p.subscriber_id where p.subscriber_id=p_subscriber and a.active and a.role='subscriber' and p.starts_at<=p_at and p.ends_at>p_at)
$$;
revoke all on function loxada_anime.subscription_actor(),loxada_anime.subscription_current(timestamptz),loxada_anime.subscription_month_end(timestamptz,integer),loxada_anime.subscription_confirm(uuid,text,text,bigint,text,timestamptz,timestamptz),loxada_anime.subscription_active(uuid,timestamptz) from public,anon,authenticated;
revoke all on function public.anime_plan_draft(text,bigint,text,text,timestamptz,timestamptz,uuid),public.anime_plan_publish(uuid,text,uuid),public.anime_subscription_accept(uuid,bigint,uuid),public.anime_subscription_cancel(uuid),public.anime_subscription_classroom_pay(uuid,boolean) from public,anon,authenticated;
grant execute on function public.anime_plan_draft(text,bigint,text,text,timestamptz,timestamptz,uuid),public.anime_plan_publish(uuid,text,uuid),public.anime_subscription_accept(uuid,bigint,uuid),public.anime_subscription_cancel(uuid),public.anime_subscription_classroom_pay(uuid,boolean) to authenticated;
