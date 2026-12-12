-- FR-AN10 / CMD24 / I16: personal state and observed consumption are distinct.
do $$ begin if loxada_link.identity() is distinct from 'anime-v3-classroom' then raise exception 'Wrong department';end if;end $$;
create table loxada_anime.watchlist(
 subscriber_id uuid not null references loxada_anime.account(id),work_id uuid not null references loxada_anime.catalog_work(id),saved boolean not null,revision bigint not null default 1,changed_at timestamptz not null default clock_timestamp(),primary key(subscriber_id,work_id)
);
create table loxada_anime.watch_progress(
 subscriber_id uuid not null references loxada_anime.account(id),episode_id uuid not null references loxada_anime.catalog_episode(id),version_id uuid not null references loxada_anime.catalog_version(id),asset_id uuid not null references loxada_anime.media_asset(id),
 position_ms integer not null default 0 check(position_ms>=0),revision bigint not null default 1,dismissed boolean not null default false,updated_at timestamptz not null default clock_timestamp(),primary key(subscriber_id,episode_id)
);
create table loxada_anime.watch_session(
 id uuid primary key default gen_random_uuid(),subscriber_id uuid not null references loxada_anime.account(id),episode_id uuid not null references loxada_anime.catalog_episode(id),version_id uuid not null references loxada_anime.catalog_version(id),asset_id uuid not null references loxada_anime.media_asset(id),
 duration_ms integer not null check(duration_ms>0),started_at timestamptz not null,last_at timestamptz not null,closed_at timestamptz,writer uuid not null,last_position_ms integer not null check(last_position_ms>=0),
 rule_version text not null default 'AN-VIEW-1',unique(id,subscriber_id)
);
create unique index anime_one_open_watch_session on loxada_anime.watch_session(subscriber_id,episode_id) where closed_at is null;
create index anime_watch_session_owner on loxada_anime.watch_session(subscriber_id,last_at desc);
create table loxada_anime.watch_command(
 subscriber_id uuid not null references loxada_anime.account(id),operation_key uuid not null,request jsonb not null,result jsonb not null,created_at timestamptz not null default clock_timestamp(),primary key(subscriber_id,operation_key)
);
create table loxada_anime.watch_observation(
 id uuid primary key default gen_random_uuid(),session_id uuid not null,subscriber_id uuid not null,operation_key uuid not null,
 observed_from timestamptz not null,observed_until timestamptz not null,media_from_ms integer not null,media_until_ms integer not null,active_ms integer not null,
 foreign key(session_id,subscriber_id) references loxada_anime.watch_session(id,subscriber_id),
 unique(subscriber_id,operation_key),check(observed_until>observed_from and media_until_ms>media_from_ms and media_from_ms>=0 and active_ms>0)
);
create index anime_observation_owner_time on loxada_anime.watch_observation(subscriber_id,observed_until);
create index anime_observation_session on loxada_anime.watch_observation(session_id);
create table loxada_anime.watch_qualification(
 session_id uuid primary key references loxada_anime.watch_session(id),qualified_at timestamptz not null,rule_version text not null,threshold_ms integer not null,covered_ms bigint not null,
 evidence_class text not null check(evidence_class='server_validated_client_observation')
);
do $$ declare n text;begin foreach n in array array['watchlist','watch_progress','watch_session','watch_command','watch_observation','watch_qualification'] loop execute format('alter table loxada_anime.%I enable row level security',n);execute format('revoke all on loxada_anime.%I from public,anon,authenticated',n);end loop;end $$;
create function loxada_anime.watch_replay(p_actor uuid,p_key uuid,p_request jsonb) returns jsonb language plpgsql set search_path=pg_catalog as $$
declare c loxada_anime.watch_command%rowtype;
begin
 if p_key is null then raise exception 'Operation identity required' using errcode='22023';end if;
 select * into c from loxada_anime.watch_command where subscriber_id=p_actor and operation_key=p_key;
 if found then if c.request is distinct from p_request then raise exception 'Changed operation' using errcode='22023';end if;return c.result;end if;return null;
end $$;
create function loxada_anime.watch_receipt(p_actor uuid,p_key uuid,p_request jsonb,p_result jsonb) returns jsonb language plpgsql set search_path=pg_catalog as $$
begin insert into loxada_anime.watch_command(subscriber_id,operation_key,request,result) values(p_actor,p_key,p_request,p_result);return p_result;end $$;
create function public.anime_watchlist_set(p_work uuid,p_saved boolean,p_expected bigint,p_key uuid) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;w loxada_anime.watchlist%rowtype;q jsonb;r jsonb;
begin
 a:=loxada_anime.subscription_actor();q:=jsonb_build_object('kind','save','work',p_work,'saved',p_saved,'expected',p_expected);
 r:=loxada_anime.watch_replay(a,p_key,q);if r is not null then return r;end if;
 select * into w from loxada_anime.watchlist where subscriber_id=a and work_id=p_work;
 if p_saved is null or p_expected is null or p_expected<>coalesce(w.revision,0) then raise exception 'Watchlist changed; refresh' using errcode='40001';end if;
 if p_saved and not exists(select 1 from loxada_anime.discovery_rows(statement_timestamp()) where work_id=p_work) then raise exception 'Title unavailable' using errcode='22023';end if;
 if not p_saved and w.work_id is null then raise exception 'Saved title not found' using errcode='22023';end if;
 insert into loxada_anime.watchlist(subscriber_id,work_id,saved) values(a,p_work,p_saved) on conflict(subscriber_id,work_id) do update set saved=excluded.saved,revision=watchlist.revision+1,changed_at=clock_timestamp() returning * into w;
 return loxada_anime.watch_receipt(a,p_key,q,jsonb_build_object('saved',w.saved,'revision',w.revision));
end $$;
-- Read without creating a session. Session begins only on an actual play/restart command.
create function public.anime_watch_context(p_episode uuid) returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare a uuid;d jsonb;p loxada_anime.watch_progress%rowtype;next_id uuid;w uuid;
begin
 select id into a from loxada_anime.account where auth_id=loxada_enrollment.subject() and active and role='subscriber';
 if a is null then raise exception 'Not authorized' using errcode='42501';end if;
 d:=loxada_anime.playback_decision(a,p_episode,statement_timestamp());
 select * into p from loxada_anime.watch_progress where subscriber_id=a and episode_id=p_episode;
 select work_id into w from loxada_anime.catalog_episode where id=p_episode;
 if d->>'state'='available' then
 select e.id into next_id from loxada_anime.catalog_episode e left join loxada_anime.catalog_season s on s.id=e.season_id
 join loxada_anime.catalog_episode cur on cur.id=p_episode left join loxada_anime.catalog_season cs on cs.id=cur.season_id
 where e.work_id=cur.work_id and (coalesce(s.sort_order,0),e.sort_order)>(coalesce(cs.sort_order,0),cur.sort_order)
 and loxada_anime.playback_decision(a,e.id,statement_timestamp())->>'state'='available' order by coalesce(s.sort_order,0),e.sort_order,e.id limit 1;
 end if;
 return jsonb_build_object('revision',coalesce(p.revision,0),'position_ms',case when d->>'version_id'=p.version_id::text and d->>'video_id'=p.asset_id::text and not p.dismissed then p.position_ms else 0 end,'dismissed',coalesce(p.dismissed,false),'next_episode',next_id);
end $$;
create function public.anime_watch_begin(p_episode uuid,p_version uuid,p_asset uuid,p_writer uuid,p_restart boolean,p_expected bigint,p_key uuid) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;d jsonb;p loxada_anime.watch_progress%rowtype;s loxada_anime.watch_session%rowtype;t timestamptz;q jsonb;r jsonb;pos integer;dur integer;changed boolean;
begin
 a:=loxada_anime.subscription_actor();t:=clock_timestamp();
 q:=jsonb_build_object('kind','begin','episode',p_episode,'version',p_version,'asset',p_asset,'writer',p_writer,'restart',p_restart,'expected',p_expected);
 r:=loxada_anime.watch_replay(a,p_key,q);if r is not null then return r;end if;
 d:=loxada_anime.playback_decision(a,p_episode,t);
 if d->>'state'<>'available' or d->>'version_id' is distinct from p_version::text or d->>'video_id' is distinct from p_asset::text then raise exception 'Playback unavailable' using errcode='55000';end if;
 if p_writer is null or p_restart is null or p_expected is null or (d->>'duration_seconds')::integer>2147483 then raise exception 'Invalid playback context' using errcode='22023';end if;
 dur:=(d->>'duration_seconds')::integer*1000;
 select * into p from loxada_anime.watch_progress where subscriber_id=a and episode_id=p_episode;
 if coalesce(p.revision,0)<>p_expected then raise exception 'Progress changed; refresh before resuming' using errcode='40001';end if;
 changed:=p.version_id is distinct from p_version or p.asset_id is distinct from p_asset;
 pos:=case when p_restart or changed or p.dismissed then 0 else least(coalesce(p.position_ms,0),dur) end;
 if pos>=dur then pos:=0;end if;
 select * into s from loxada_anime.watch_session where subscriber_id=a and episode_id=p_episode and closed_at is null;
 if s.id is not null and (p_restart or changed or s.last_at<=t-interval '30 minutes' or s.duration_ms<>dur) then update loxada_anime.watch_session set closed_at=t where id=s.id;s.id:=null;end if;
 if s.id is null then insert into loxada_anime.watch_session(subscriber_id,episode_id,version_id,asset_id,duration_ms,started_at,last_at,writer,last_position_ms) values(a,p_episode,p_version,p_asset,dur,t,t,p_writer,pos) returning * into s;
 else update loxada_anime.watch_session set writer=p_writer,last_at=t,last_position_ms=pos where id=s.id returning * into s;end if;
 insert into loxada_anime.watch_progress(subscriber_id,episode_id,version_id,asset_id,position_ms,dismissed) values(a,p_episode,p_version,p_asset,pos,false) on conflict(subscriber_id,episode_id) do update set version_id=excluded.version_id,asset_id=excluded.asset_id,position_ms=excluded.position_ms,dismissed=false,revision=watch_progress.revision+1,updated_at=t returning * into p;
 return loxada_anime.watch_receipt(a,p_key,q,jsonb_build_object('session',s.id,'revision',p.revision,'position_ms',pos,'duration_ms',dur));
end $$;
create function public.anime_watch_dismiss(p_episode uuid,p_expected bigint,p_key uuid) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;p loxada_anime.watch_progress%rowtype;q jsonb;r jsonb;
begin
 a:=loxada_anime.subscription_actor();q:=jsonb_build_object('kind','dismiss','episode',p_episode,'expected',p_expected);
 r:=loxada_anime.watch_replay(a,p_key,q);if r is not null then return r;end if;
 select * into p from loxada_anime.watch_progress where subscriber_id=a and episode_id=p_episode;
 if p.episode_id is null or p_expected is distinct from p.revision then raise exception 'Progress changed; refresh' using errcode='40001';end if;
 update loxada_anime.watch_progress set dismissed=true,revision=revision+1,updated_at=clock_timestamp() where subscriber_id=a and episode_id=p_episode returning * into p;
 update loxada_anime.watch_session set closed_at=clock_timestamp() where subscriber_id=a and episode_id=p_episode and closed_at is null;
 return loxada_anime.watch_receipt(a,p_key,q,jsonb_build_object('revision',p.revision,'dismissed',true));
end $$;
-- p_active_ms = reported foreground continuously playing elapsed time; zero = position only.
-- Server bounds wall time, media advance, rate and overlapping activity. Client observations are not tamper-proof.
create function public.anime_watch_sample(p_session uuid,p_writer uuid,p_expected bigint,p_position integer,p_active_ms integer,p_rate numeric,p_key uuid) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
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
 if p_active_ms>0 and wall>=p_active_ms and wall<=20000 and delta>0 and delta<=p_active_ms*p_rate+250 and delta>=p_active_ms*p_rate-500
 and loxada_anime.playback_decision(a,s.episode_id,from_at)->>'state'='available'
 and (loxada_anime.playback_decision(a,s.episode_id,from_at)->>'version_id')=s.version_id::text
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
create function public.anime_personal_anime(p_work uuid default null) returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare a uuid;t timestamptz:=statement_timestamp();
begin
 select id into a from loxada_anime.account where auth_id=loxada_enrollment.subject() and active and role='subscriber';
 if a is null then raise exception 'Not authorized' using errcode='42501';end if;
 return jsonb_build_object(
 'saved',coalesce((select jsonb_agg(jsonb_build_object('work_id',w.work_id,'saved',w.saved,'revision',w.revision,'title',coalesce(v.title,'Unavailable title'),'visible',v.work_id is not null,'cover_id',v.cover_id) order by w.changed_at desc) from loxada_anime.watchlist w left join lateral(select d.work_id,d.title,d.cover_id from loxada_anime.discovery_rows(t) d where d.work_id=w.work_id order by d.season_order nulls first,d.episode_order limit 1) v on true where w.subscriber_id=a and (p_work is null and w.saved or w.work_id=p_work)),'[]'::jsonb),
 'progress',coalesce((select jsonb_agg(jsonb_build_object('episode_id',p.episode_id,'work_id',e.work_id,'revision',p.revision,'position_ms',p.position_ms,'dismissed',p.dismissed,'title',coalesce(v.title,'Unavailable title'),'episode_title',coalesce(v.episode_title,'Unavailable episode'),'updated_at',p.updated_at,'state',d.state->>'state','resume',d.state->>'version_id'=p.version_id::text and d.state->>'video_id'=p.asset_id::text and p.position_ms>0 and p.position_ms<(d.state->>'duration_seconds')::integer*1000 and not p.dismissed) order by p.updated_at desc) from loxada_anime.watch_progress p join loxada_anime.catalog_episode e on e.id=p.episode_id left join lateral(select * from loxada_anime.discovery_rows(t) x where x.episode_id=p.episode_id limit 1) v on true cross join lateral(select loxada_anime.playback_decision(a,p.episode_id,t) state) d where p.subscriber_id=a and (p_work is null or e.work_id=p_work)),'[]'::jsonb),
 'history',coalesce((select jsonb_agg(x order by x->>'last_at' desc) from(select jsonb_build_object('session_id',s.id,'episode_id',s.episode_id,'work_id',e.work_id,'title',coalesce(v.title,'Unavailable title'),'episode_title',coalesce(v.episode_title,'Unavailable episode'),'last_at',s.last_at,'qualified',exists(select 1 from loxada_anime.watch_qualification q where q.session_id=s.id)) x from loxada_anime.watch_session s join loxada_anime.catalog_episode e on e.id=s.episode_id left join lateral(select * from loxada_anime.discovery_rows(t) d where d.episode_id=s.episode_id limit 1) v on true where s.subscriber_id=a and (p_work is null or e.work_id=p_work) and exists(select 1 from loxada_anime.watch_observation o where o.session_id=s.id) order by s.last_at desc limit 100) h),'[]'::jsonb));
end $$;
revoke all on function loxada_anime.watch_replay(uuid,uuid,jsonb),loxada_anime.watch_receipt(uuid,uuid,jsonb,jsonb),public.anime_watchlist_set(uuid,boolean,bigint,uuid),public.anime_watch_context(uuid),public.anime_watch_begin(uuid,uuid,uuid,uuid,boolean,bigint,uuid),public.anime_watch_dismiss(uuid,bigint,uuid),public.anime_watch_sample(uuid,uuid,bigint,integer,integer,numeric,uuid),public.anime_personal_anime(uuid) from public,anon,authenticated;
grant execute on function public.anime_watchlist_set(uuid,boolean,bigint,uuid),public.anime_watch_context(uuid),public.anime_watch_begin(uuid,uuid,uuid,uuid,boolean,bigint,uuid),public.anime_watch_dismiss(uuid,bigint,uuid),public.anime_watch_sample(uuid,uuid,bigint,integer,integer,numeric,uuid),public.anime_personal_anime(uuid) to authenticated;
