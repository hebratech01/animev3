-- Activate only the exact HQ acquisition-authority operations implemented by the HQ peer.
do $$
declare n_send integer; n_receive integer;
begin
 if loxada_link.identity() is distinct from 'anime-v3-classroom' then raise exception 'Wrong department'; end if;
 select count(*) into n_send from loxada_link.peer_key
 where peer='hq-v3-classroom' and direction='send' and enabled
   and valid_from<=clock_timestamp() and valid_until>clock_timestamp();
 select count(*) into n_receive from loxada_link.peer_key
 where peer='hq-v3-classroom' and direction='receive' and enabled
   and valid_from<=clock_timestamp() and valid_until>clock_timestamp();
 if n_send<>1 or n_receive<>1 then raise exception 'HQ signed peer keys must be active in both directions'; end if;
end $$;
update loxada_link.peer_key
set capabilities=array(select distinct x from unnest(capabilities || array['anime.authority.intent','anime.authority.terminal','anime.authority.cancel']::text[]) x order by x)
where peer='hq-v3-classroom' and direction='send' and enabled;
update loxada_link.peer_key
set capabilities=array(select distinct x from unnest(capabilities || array['anime.authority.grant','anime.authority.no_grant']::text[]) x order by x)
where peer='hq-v3-classroom' and direction='receive' and enabled;
do $$
begin
 if not exists(select 1 from loxada_link.peer_key where peer='hq-v3-classroom' and direction='send' and enabled and capabilities @> array['anime.authority.intent','anime.authority.terminal','anime.authority.cancel']::text[])
 or not exists(select 1 from loxada_link.peer_key where peer='hq-v3-classroom' and direction='receive' and enabled and capabilities @> array['anime.authority.grant','anime.authority.no_grant']::text[]) then
  raise exception 'HQ authority capabilities not fully activated';
 end if;
end $$;
