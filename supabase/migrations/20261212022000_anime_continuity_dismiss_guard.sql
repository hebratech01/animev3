-- Dismiss is not a deliberate rewatch; invalidate writer without ending the qualifying session.
create or replace function public.anime_watch_dismiss(p_episode uuid,p_expected bigint,p_key uuid) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;p loxada_anime.watch_progress%rowtype;q jsonb;r jsonb;
begin
 a:=loxada_anime.subscription_actor();q:=jsonb_build_object('kind','dismiss','episode',p_episode,'expected',p_expected);
 r:=loxada_anime.watch_replay(a,p_key,q);if r is not null then return r;end if;
 select * into p from loxada_anime.watch_progress where subscriber_id=a and episode_id=p_episode;
 if p.episode_id is null or p_expected is distinct from p.revision then raise exception 'Progress changed; refresh' using errcode='40001';end if;
 update loxada_anime.watch_progress set dismissed=true,revision=revision+1,updated_at=clock_timestamp() where subscriber_id=a and episode_id=p_episode returning * into p;
 update loxada_anime.watch_session set writer=gen_random_uuid() where subscriber_id=a and episode_id=p_episode and closed_at is null;
 return loxada_anime.watch_receipt(a,p_key,q,jsonb_build_object('revision',p.revision,'dismissed',true));
end $$;
create or replace function public.anime_watch_sample(p_session uuid,p_writer uuid,p_expected bigint,p_position integer,p_active_ms integer,p_rate numeric,p_key uuid) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;s loxada_anime.watch_session%rowtype;p loxada_anime.watch_progress%rowtype;d jsonb;q jsonb;r jsonb;t timestamptz;wall numeric;delta integer;from_at timestamptz;accepted boolean:=false;coverage bigint:=0;threshold integer;
begin
 a:=loxada_anime.subscription_actor();t:=clock_timestamp();
 q:=jsonb_build_object('kind','sample','session',p_session,'writer',p_writer,'expected',p_expected,'position',p_position,'active_ms',p_active_ms,'rate',p_rate);
 r:=loxada_anime.watch_replay(a,p_key,q);if r is not null then return r;end if;
 select * into s from loxada_anime.watch_session where id=p_session and subscriber_id=a;
 if not found then raise exception 'Not authorized' using errcode='42501';end if;
 select * into strict p from loxada_anime.watch_progress where subscriber_id=a and episode_id=s.episode_id;
 if s.closed_at is not null or s.writer is distinct from p_writer or s.last_at<=t-interval '30 minutes' or p_expected is distinct from p.revision or p.dismissed then raise exception 'Playback state changed; reopen episode' using errcode='40001';end if;
 d:=loxada_anime.playback_decision(a,s.episode_id,t);
 if d->>'state'<>'available' or d->>'version_id' is distinct from s.version_id::text or d->>'video_id' is distinct from s.asset_id::text or (d->>'duration_seconds')::integer*1000<>s.duration_ms then raise exception 'Playback unavailable' using errcode='55000';end if;
 if p_position is null or p_position<0 or p_position>s.duration_ms or p_active_ms is null or p_active_ms not between 0 and 15000 or p_rate is null or p_rate not between 0.25 and 2 then raise exception 'Invalid observation' using errcode='22023';end if;
 wall:=extract(epoch from(t-s.last_at))*1000;delta:=p_position-s.last_position_ms;
 from_at:=t-p_active_ms*interval '1 millisecond';
 if p_active_ms>=1000 and wall>=p_active_ms and wall<=20000 and delta>0 and delta<=p_active_ms*p_rate+250 and delta>=p_active_ms*p_rate-500
 and loxada_anime.playback_decision(a,s.episode_id,from_at)->>'state'='available'
 and (loxada_anime.playback_decision(a,s.episode_id,from_at)->>'version_id')=s.version_id::text
 and (loxada_anime.playback_decision(a,s.episode_id,from_at)->>'video_id')=s.asset_id::text
 and not exists(select 1 from loxada_anime.watch_observation o where subscriber_id=a and o.observed_from<t and o.observed_until>from_at) then
 insert into loxada_anime.watch_observation(session_id,subscriber_id,operation_key,observed_from,observed_until,media_from_ms,media_until_ms,active_ms) values(s.id,a,p_key,from_at,t,s.last_position_ms,p_position,p_active_ms);accepted:=true;
 end if;
 update loxada_anime.watch_session set last_at=t,last_position_ms=p_position where id=s.id;
 update loxada_anime.watch_progress set position_ms=p_position,revision=revision+1,updated_at=t where subscriber_id=a and episode_id=s.episode_id returning * into p;
 select coalesce(sum(upper(x)-lower(x)),0) into coverage from unnest((select range_agg(int8range(media_from_ms,media_until_ms,'[)')) from loxada_anime.watch_observation where session_id=s.id)) x;
 threshold:=least(60000,(s.duration_ms+1)/2);
 if accepted and coverage>=threshold then insert into loxada_anime.watch_qualification(session_id,qualified_at,rule_version,threshold_ms,covered_ms,evidence_class) values(s.id,t,s.rule_version,threshold,coverage,'server_validated_client_observation') on conflict(session_id) do nothing;end if;
 return loxada_anime.watch_receipt(a,p_key,q,jsonb_build_object('revision',p.revision,'position_ms',p.position_ms,'observed',accepted,'covered_ms',coverage,'qualified',exists(select 1 from loxada_anime.watch_qualification where session_id=s.id)));
end $$;
create or replace function public.anime_personal_anime(p_work uuid default null) returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare a uuid;t timestamptz:=statement_timestamp();
begin
 select id into a from loxada_anime.account where auth_id=loxada_enrollment.subject() and active and role='subscriber';
 if a is null then raise exception 'Not authorized' using errcode='42501';end if;
 return jsonb_build_object(
 'saved',coalesce((select jsonb_agg(jsonb_build_object('work_id',w.work_id,'saved',w.saved,'revision',w.revision,'title',coalesce(v.title,'Unavailable title'),'visible',v.work_id is not null,'cover_id',v.cover_id) order by w.changed_at desc) from loxada_anime.watchlist w left join lateral(select d.work_id,d.title,d.cover_id from loxada_anime.discovery_rows(t) d where d.work_id=w.work_id order by d.season_order nulls first,d.episode_order limit 1) v on true where w.subscriber_id=a and (p_work is null and w.saved or w.work_id=p_work)),'[]'::jsonb),
 'progress',coalesce((select jsonb_agg(jsonb_build_object('episode_id',p.episode_id,'work_id',e.work_id,'revision',p.revision,'position_ms',p.position_ms,'dismissed',p.dismissed,'title',coalesce(v.title,'Unavailable title'),'episode_title',coalesce(v.episode_title,'Unavailable episode'),'updated_at',p.updated_at,'state',d.state->>'state','resume',d.state->>'version_id'=p.version_id::text and d.state->>'video_id'=p.asset_id::text and p.position_ms>0 and p.position_ms<(d.state->>'duration_seconds')::integer*1000 and not p.dismissed) order by p.updated_at desc) from loxada_anime.watch_progress p join loxada_anime.catalog_episode e on e.id=p.episode_id left join lateral(select * from loxada_anime.discovery_rows(t) x where x.episode_id=p.episode_id limit 1) v on true cross join lateral(select loxada_anime.playback_decision(a,p.episode_id,t) state) d where p.subscriber_id=a and (p_work is null or e.work_id=p_work)),'[]'::jsonb),
 'history',coalesce((select jsonb_agg(x order by x->>'last_at' desc) from(select jsonb_build_object('session_id',s.id,'episode_id',s.episode_id,'work_id',e.work_id,'title',coalesce(v.title,'Unavailable title'),'episode_title',coalesce(v.episode_title,'Unavailable episode'),'last_at',(select max(o.observed_until) from loxada_anime.watch_observation o where o.session_id=s.id),'qualified',exists(select 1 from loxada_anime.watch_qualification q where q.session_id=s.id)) x from loxada_anime.watch_session s join loxada_anime.catalog_episode e on e.id=s.episode_id left join lateral(select * from loxada_anime.discovery_rows(t) d where d.episode_id=s.episode_id limit 1) v on true where s.subscriber_id=a and (p_work is null or e.work_id=p_work) and exists(select 1 from loxada_anime.watch_observation o where o.session_id=s.id) order by (select max(o.observed_until) from loxada_anime.watch_observation o where o.session_id=s.id) desc,s.id limit 100) h),'[]'::jsonb));
end $$;
