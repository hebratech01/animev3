create function public.anime_playback_states(p_work uuid) returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare a uuid;t timestamptz:=statement_timestamp();
begin
 select id into a from loxada_anime.account where auth_id=loxada_enrollment.subject() and active and role='subscriber';
 if a is null then raise exception 'Not authorized' using errcode='42501';end if;
 return coalesce((select jsonb_object_agg(e.episode_id::text,loxada_anime.playback_decision(a,e.episode_id,t)->>'state') from loxada_anime.discovery_rows(t) e where e.work_id=p_work),'{}'::jsonb);
end $$;
revoke all on function public.anime_playback_states(uuid) from public,anon,authenticated;
grant execute on function public.anime_playback_states(uuid) to authenticated;