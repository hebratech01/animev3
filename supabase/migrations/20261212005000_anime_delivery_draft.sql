do $$ begin if loxada_link.identity() is distinct from 'anime-v3-classroom' then raise exception 'Wrong department';end if;end $$;
create function public.anime_save_delivery_draft(p_delivery uuid,p_metadata jsonb) returns uuid
language plpgsql security definer set search_path=pg_catalog as $$
declare a loxada_anime.account%rowtype;d loxada_anime.media_delivery%rowtype;
begin
 a:=loxada_anime.media_actor();
 select * into d from loxada_anime.media_delivery where id=p_delivery for update;
 if not found or d.supplier_id<>a.id or a.role not in ('licensor','production_contractor') then raise exception 'Not authorized' using errcode='42501';end if;
 perform loxada_anime.media_scope(d.commitment_id);
 if d.state<>'draft' or jsonb_typeof(p_metadata) is distinct from 'object' or p_metadata-array['episode_title','synopsis','track_manifest','delivery_notes']<>'{}'::jsonb or exists(select 1 from jsonb_each(p_metadata) t(k,v) where jsonb_typeof(v)<>'string' or length(v#>>'{}')>4000) then raise exception 'Invalid editable draft' using errcode='22023';end if;
 update loxada_anime.media_delivery set metadata=p_metadata where id=d.id;
 return d.id;
end $$;
revoke all on function public.anime_save_delivery_draft(uuid,jsonb) from public,anon,authenticated;
grant execute on function public.anime_save_delivery_draft(uuid,jsonb) to authenticated;
