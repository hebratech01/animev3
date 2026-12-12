-- Rollback-only test for Anime's outbound signed worker packet preparation.
begin;
do $$
declare effect uuid:=gen_random_uuid();packet jsonb;envelope jsonb;
begin
 if not exists(select 1 from loxada_link.worker_peer_config where peer='hq-v3-classroom' and enabled) then
  raise exception 'HQ worker configuration is not enabled';
 end if;
 if not exists(select 1 from loxada_link.peer_key where peer='hq-v3-classroom' and direction='send' and enabled and 'ping'=any(capabilities)) then
  raise exception 'HQ send ping capability unavailable';
 end if;
 if not exists(select 1 from loxada_link.peer_key where peer='hq-v3-classroom' and direction='receive' and enabled and 'ping'=any(capabilities)) then
  raise exception 'HQ receive ping capability unavailable';
 end if;
 if has_schema_privilege('anon','loxada_http_private','USAGE')
 or has_schema_privilege('authenticated','loxada_http_private','USAGE')
 or has_schema_privilege('service_role','loxada_http_private','USAGE') then
  raise exception 'Private HTTP schema exposed';
 end if;
 insert into loxada_link.job(peer,operation,effect_key,payload,next_at)
 values('hq-v3-classroom','ping',effect::text,'{}'::jsonb,clock_timestamp()-interval '1 day');
 packet:=loxada_link.prepare_peer('hq-v3-classroom');
 if packet is null or packet->>'peer'<>'hq-v3-classroom' or coalesce(packet->>'mac','')!~'^[a-f0-9]{64}$' then
  raise exception 'Prepared packet missing or malformed';
 end if;
 envelope:=(packet->>'raw')::jsonb;
 if envelope->>'sender'<>'anime-v3-classroom' or envelope->>'audience'<>'hq-v3-classroom'
 or envelope->>'operation'<>'ping' or envelope->>'environment'<>'classroom'
 or envelope->'expires' is null or envelope->'nonce' is null then
  raise exception 'Signed envelope scope mismatch';
 end if;
 if not exists(select 1 from loxada_link.attempt where id=(packet->>'attempt_id')::uuid and expires_at>clock_timestamp()) then
  raise exception 'Durable signed attempt missing';
 end if;
 if not exists(select 1 from loxada_link.job where effect_key=effect::text and state='inflight' and attempts=1) then
  raise exception 'Outbox lease not persisted';
 end if;
end $$;
rollback;
