do $$ begin if loxada_link.identity() is distinct from 'anime-v3-classroom' then raise exception 'Wrong department';end if;end $$;
alter table loxada_anime.catalog_release add column requested_immediate boolean not null default false;
create or replace function public.anime_catalog_release(p_version uuid,p_start timestamptz,p_withdraw boolean,p_reason text,p_key uuid,p_expected bigint) returns uuid
language plpgsql security definer set search_path=pg_catalog as $$
declare a uuid;v loxada_anime.catalog_version%rowtype;old loxada_anime.catalog_release%rowtype;current_no bigint;rid uuid;immediate boolean;
begin
 a:=loxada_link.require_operator();select * into strict v from loxada_anime.catalog_version where id=p_version;
 perform 1 from loxada_anime.catalog_episode where id=v.episode_id for update;
 if p_key is null or p_withdraw is null or p_expected is null or length(coalesce(btrim(p_reason),'')) not between 1 and 4000 or (p_withdraw and p_start is not null)  then raise exception 'Release decision and actual schedule required' using errcode='22023';end if;
 immediate:=not p_withdraw and p_start is null;
 select * into old from loxada_anime.catalog_release where operation_key=p_key;
 if found then if (old.version_id,case when old.requested_immediate then null else old.starts_at end,old.action,old.reason,old.requested_immediate) is distinct from (v.id,p_start,case when p_withdraw then 'withdraw' else 'schedule' end,btrim(p_reason),immediate) then raise exception 'Changed release operation' using errcode='22023';end if;return old.id;end if;
 select coalesce(max(revision),0) into current_no from loxada_anime.catalog_release where episode_id=v.episode_id;
 if p_expected<>current_no then raise exception 'Release decision changed' using errcode='40001';end if;
 if immediate then p_start:=clock_timestamp();elsif not p_withdraw and p_start<=clock_timestamp() then raise exception 'Choose a future schedule or release now' using errcode='22023';end if;
 -- Until scheduled replacement timeline is implemented, do not silently interrupt an effective episode.
 if not p_withdraw and not immediate and p_start>clock_timestamp() and loxada_anime.catalog_release_state(v.episode_id,clock_timestamp())='released' then raise exception 'An episode is currently released; schedule replacement only after explicit withdrawal or release the replacement now' using errcode='22023';end if;
 if not p_withdraw and not loxada_anime.catalog_eligible(v.id,greatest(p_start,clock_timestamp())) then raise exception 'Release requires current readiness and rights covering the scheduled time' using errcode='22023';end if;
 if p_withdraw and not exists(select 1 from loxada_anime.catalog_release where episode_id=v.episode_id and version_id=v.id and revision=current_no and action='schedule') then raise exception 'Only current release can be withdrawn' using errcode='22023';end if;
 insert into loxada_anime.catalog_release(episode_id,version_id,actor_id,action,starts_at,reason,operation_key,requested_immediate) values(v.episode_id,v.id,a,case when p_withdraw then 'withdraw' else 'schedule' end,p_start,btrim(p_reason),p_key,immediate) returning id into rid;
 return rid;
end $$;

revoke all on function public.anime_catalog_release(uuid,timestamptz,boolean,text,uuid,bigint) from public,anon,authenticated;
grant execute on function public.anime_catalog_release(uuid,timestamptz,boolean,text,uuid,bigint) to authenticated;