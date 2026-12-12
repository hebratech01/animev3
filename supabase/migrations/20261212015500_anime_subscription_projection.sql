-- Read projections and retry of confirmed but unfulfilled service, without a second charge.
create function public.anime_subscription_status() returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare a uuid;v loxada_anime.subscription_plan_version%rowtype;c loxada_anime.subscription_control%rowtype;t timestamptz:=statement_timestamp();
begin
 select id into a from loxada_anime.account where auth_id=loxada_enrollment.subject() and active and role='subscriber';
 if a is null then raise exception 'Not authorized' using errcode='42501';end if;
 v:=loxada_anime.subscription_current(t);select * into strict c from loxada_anime.subscription_control;
 return jsonb_build_object('plan',case when v.id is null then null else to_jsonb(v)-array['proposed_by','operation_key'] end,'payment_enabled',c.classroom_payment_enabled,'active',loxada_anime.subscription_active(a,t),
 'paid_through',(select max(ends_at) from loxada_anime.subscription_period where subscriber_id=a and ends_at>t),
 'periods',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'bill_id',p.bill_id,'version_id',p.version_id,'starts_at',p.starts_at,'ends_at',p.ends_at,'anchor_day',p.anchor_day,'activated_at',p.activated_at) order by p.starts_at desc) from loxada_anime.subscription_period p where p.subscriber_id=a),'[]'::jsonb),
 'bills',coalesce((select jsonb_agg(jsonb_build_object('id',b.id,'state',b.state,'amount_minor',b.amount_minor,'currency',b.currency,'terms',b.accepted_terms,'accepted_at',b.accepted_at) order by b.accepted_at desc) from loxada_anime.subscription_bill b where b.subscriber_id=a),'[]'::jsonb));
end $$;
create function public.anime_subscription_admin() returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare c loxada_anime.subscription_control%rowtype;
begin
 perform loxada_link.require_operator();select * into strict c from loxada_anime.subscription_control;
 return jsonb_build_object('publication_enabled',c.plan_publication_enabled,'payment_enabled',c.classroom_payment_enabled,
 'versions',coalesce((select jsonb_agg(to_jsonb(v)-array['operation_key','proposed_by']||jsonb_build_object('published',p.id is not null,'approval_evidence',p.approval_evidence,'effective_end',least(v.effective_until,(select min(z.effective_from) from loxada_anime.subscription_publication x join loxada_anime.subscription_plan_version z on z.id=x.version_id where z.effective_from>v.effective_from))) order by v.effective_from desc,v.id) from loxada_anime.subscription_plan_version v left join loxada_anime.subscription_publication p on p.version_id=v.id),'[]'::jsonb),
 'exceptions',coalesce((select jsonb_agg(jsonb_build_object('id',b.id,'subscriber',a.display_name,'state',b.state,'amount_minor',b.amount_minor,'currency',b.currency,'money',coalesce((select jsonb_agg(to_jsonb(m)-array['provider_event'] order by m.recorded_at) from loxada_anime.subscription_money m where m.bill_id=b.id),'[]'::jsonb)) order by b.accepted_at) from loxada_anime.subscription_bill b join loxada_anime.account a on a.id=b.subscriber_id where b.state in ('reconciliation','paid_unfulfilled')),'[]'::jsonb));
end $$;
-- Recovery is deterministic only for a single correctly allocated verified classroom payment.
create function public.anime_subscription_recover(p_bill uuid) returns uuid language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;b loxada_anime.subscription_bill%rowtype;m loxada_anime.subscription_money%rowtype;prev loxada_anime.subscription_period%rowtype;r uuid;t timestamptz;st timestamptz;en timestamptz;anchor integer;
begin
 a:=loxada_link.require_operator();select * into strict b from loxada_anime.subscription_bill where id=p_bill;
 perform 1 from loxada_anime.account where id=b.subscriber_id for update;
 select * into strict b from loxada_anime.subscription_bill where id=p_bill for update;
 select id into r from loxada_anime.subscription_period where bill_id=b.id;
 if b.state='paid' and r is not null then return r;end if;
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
revoke all on function public.anime_subscription_status(),public.anime_subscription_admin(),public.anime_subscription_recover(uuid) from public,anon,authenticated;
grant execute on function public.anime_subscription_status(),public.anime_subscription_admin(),public.anime_subscription_recover(uuid) to authenticated;
