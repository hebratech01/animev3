begin;
do $$
begin
 if loxada_link.identity() is distinct from 'anime-v3-classroom' then raise exception 'Wrong department'; end if;
 if not exists(select 1 from loxada_link.peer_key where peer='hq-v3-classroom' and direction='send' and enabled and capabilities @> array['anime.authority.intent','anime.authority.terminal','anime.authority.cancel']::text[]) then raise exception 'Anime outbound HQ authority capability missing'; end if;
 if not exists(select 1 from loxada_link.peer_key where peer='hq-v3-classroom' and direction='receive' and enabled and capabilities @> array['anime.authority.grant','anime.authority.no_grant']::text[]) then raise exception 'Anime inbound HQ authority capability missing'; end if;
end $$;
select 'Anime HQ authority peer configuration regression passed' as result;
rollback;
