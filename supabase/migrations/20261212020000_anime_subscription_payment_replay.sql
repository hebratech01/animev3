do $$ begin if loxada_link.identity() is distinct from 'anime-v3-classroom' then raise exception 'Wrong department';end if;end $$;
create table loxada_anime.subscription_payment_delivery(
 provider_event text primary key,money_id uuid not null references loxada_anime.subscription_money(id),received_at timestamptz not null default clock_timestamp()
);
alter table loxada_anime.subscription_payment_delivery enable row level security;
revoke all on loxada_anime.subscription_payment_delivery from public,anon,authenticated;
insert into loxada_anime.subscription_payment_delivery(provider_event,money_id) select provider_event,id from loxada_anime.subscription_money;
create or replace function loxada_anime.subscription_confirm(p_bill uuid,p_object text,p_event text,p_minor bigint,p_currency text,p_confirmed timestamptz,p_activation timestamptz) returns text language plpgsql set search_path=pg_catalog as $$
declare b loxada_anime.subscription_bill%rowtype;m loxada_anime.subscription_money%rowtype;previous loxada_anime.subscription_period%rowtype;start_at timestamptz;end_at timestamptz;anchor integer;mid uuid;eligible boolean;delivery loxada_anime.subscription_payment_delivery%rowtype;
begin
 select * into strict b from loxada_anime.subscription_bill where id=p_bill;
 perform 1 from loxada_anime.account where id=b.subscriber_id for update;
 select * into strict b from loxada_anime.subscription_bill where id=p_bill for update;
 if length(coalesce(p_object,''))=0 or length(coalesce(p_event,''))=0 or p_minor is null or p_minor<=0 or p_currency is null or p_confirmed is null or p_activation is null or p_activation<p_confirmed then raise exception 'Invalid trusted outcome' using errcode='22023';end if;
 -- Serialize trusted provider identifiers independent of subscriber locks; both keys ordered.
 perform pg_advisory_xact_lock(hashtextextended('anime-classroom-event:'||p_event,0));
 perform pg_advisory_xact_lock(hashtextextended('anime-classroom-object:'||p_object,0));
 select * into delivery from loxada_anime.subscription_payment_delivery where provider_event=p_event;
 if found then
  select * into strict m from loxada_anime.subscription_money where id=delivery.money_id;
  if (m.bill_id,m.provider_object,m.amount_minor,m.currency) is distinct from (b.id,p_object,p_minor,p_currency) then raise exception 'Conflicting payment event' using errcode='22023';end if;
  return b.state;
 end if;
 select * into m from loxada_anime.subscription_money where provider='classroom' and (provider_object=p_object or provider_event=p_event);
 if found then
  if (m.bill_id,m.provider_object,m.amount_minor,m.currency) is distinct from (b.id,p_object,p_minor,p_currency) then raise exception 'Conflicting payment identity' using errcode='22023';end if;
  insert into loxada_anime.subscription_payment_delivery(provider_event,money_id) values(p_event,m.id);
  return b.state;
 end if;
 eligible:=b.state='pending' and b.amount_minor=p_minor and b.currency=p_currency and not exists(select 1 from loxada_anime.subscription_money where bill_id=b.id and allocated);
 insert into loxada_anime.subscription_money(bill_id,provider,provider_object,provider_event,amount_minor,currency,confirmed_at,allocated) values(b.id,'classroom',p_object,p_event,p_minor,p_currency,p_confirmed,eligible) returning id into mid;
 insert into loxada_anime.subscription_payment_delivery(provider_event,money_id) values(p_event,mid);
 if not eligible then update loxada_anime.subscription_bill set state='reconciliation' where id=b.id;return 'reconciliation';end if;
 if not exists(select 1 from loxada_anime.account where id=b.subscriber_id and active and role='subscriber') then update loxada_anime.subscription_bill set state='paid_unfulfilled' where id=b.id;return 'paid_unfulfilled';end if;
 select * into previous from loxada_anime.subscription_period where subscriber_id=b.subscriber_id order by ends_at desc limit 1;
 if previous.ends_at>p_activation then start_at:=previous.ends_at;anchor:=previous.anchor_day;else start_at:=p_activation;anchor:=extract(day from p_activation at time zone 'Asia/Manila')::integer;end if;
 end_at:=loxada_anime.subscription_month_end(start_at,anchor);
 if exists(select 1 from loxada_anime.subscription_period where subscriber_id=b.subscriber_id and starts_at<end_at and ends_at>start_at) then update loxada_anime.subscription_bill set state='paid_unfulfilled' where id=b.id;return 'paid_unfulfilled';end if;
 insert into loxada_anime.subscription_period(subscriber_id,bill_id,version_id,money_id,starts_at,ends_at,anchor_day,previous_id,activated_at) values(b.subscriber_id,b.id,b.version_id,mid,start_at,end_at,anchor,previous.id,p_activation);
 update loxada_anime.subscription_bill set state='paid' where id=b.id;return 'paid';
end $$;

revoke all on function loxada_anime.subscription_confirm(uuid,text,text,bigint,text,timestamptz,timestamptz) from public,anon,authenticated;