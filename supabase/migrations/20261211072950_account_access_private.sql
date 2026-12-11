-- V3 account access, only the authenticated user's active local account.
create schema loxada_anime;
revoke all on schema loxada_anime from public,anon,authenticated,service_role;
create table loxada_anime.account (
 id uuid primary key default gen_random_uuid(), auth_id uuid not null unique references auth.users(id),
 role text not null check(role in ('administrator','subscriber','licensor','production_contractor')),
 display_name text not null check(length(trim(display_name))>0), active boolean not null default true
);
alter table loxada_anime.account enable row level security;
revoke all on loxada_anime.account from public,anon,authenticated,service_role;

create policy own_active_account on loxada_anime.account for select to authenticated
 using (auth_id=(select auth.uid()) and active and coalesce((select auth.jwt()->>'is_anonymous'),'false')='false');
-- No schema USAGE or write privileges; underlying column privileges needed for invoker view.
grant select(id,role,display_name) on loxada_anime.account to authenticated;
create view public.account_access with (security_invoker=true) as
 select id, role, display_name from loxada_anime.account;
revoke all on public.account_access from public,anon,authenticated,service_role;
grant select on public.account_access to authenticated;
notify pgrst, 'reload schema';
