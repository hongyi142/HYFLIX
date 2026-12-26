-- Checks that everything HYFLIX keeps for a person has its place in the database. Changes nothing, shows no one's data.
-- Run it in the Supabase SQL editor, or:
--   npx --no-install supabase db query --remote --read-only -f supabase/check.sql
-- Every row should say ok. Problems come first.
with
-- What AppState._settings() in lib/state.dart saves in the row "set". Add new settings here too.
wanted(k) as (values
  ('quality'), ('audio'), ('sub'), ('subSize'), ('subColour'), ('dlQuality'), ('torrents'), ('speed'),
  ('sourceOrder'), ('vodFirst'), ('vodOff'),
  ('autoNext'), ('skipIntros'), ('subShade'), ('cover'), ('advancedFilters'), ('wifiOnly'), ('cleanUp'), ('recent')
),
own(t) as (values ('saved'), ('torbox_keys')),
cache(t) as (values ('tmdb_cache'), ('source_cache')),
tables as (select c.relname::text t, c.oid, c.relrowsecurity rls from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'),
people as (select count(*) n from auth.users),
sets as (select data from public.saved where id = 'set'),
checks(part, ok, detail) as (
  select 'table ' || t, tables.oid is not null, case when tables.oid is null then 'missing' else 'there' end
  from (table own union all table cache) w left join tables using (t)
  union all
  select t || ': only your own rows', coalesce(rls, false) and exists (
      select from pg_policies p where p.schemaname = 'public' and p.tablename = t and p.cmd = 'ALL' and p.roles = '{authenticated}'
        and p.qual ~ 'user_id = .*auth\.uid' and p.with_check ~ 'user_id = .*auth\.uid')
    and (select count(*) = 1 from pg_policies p where p.schemaname = 'public' and p.tablename = t),
    'row security and its one policy'
  from own left join tables using (t)
  union all
  select t || ': signed-in people can use it', (select bool_and(has_table_privilege('authenticated', oid, x)) from unnest('{select,insert,update,delete}'::text[]) x), 'read, add, change, remove'
  from own join tables using (t)
  union all
  select t || ': closed to visitors', not has_table_privilege('anon', oid, 'select,insert,update,delete'), 'no access without signing in'
  from (table own union all table cache) w join tables using (t)
  union all
  select t || ': closed to people', rls and not has_table_privilege('authenticated', oid, 'select,insert,update,delete'), 'only for the functions'
  from cache join tables using (t)
  union all
  select t || ': functions can use it', (select bool_and(has_table_privilege('service_role', oid, x)) from unnest('{select,insert,update,delete}'::text[]) x), 'read and write'
  from cache join tables using (t)
  union all
  select 'torbox_keys: the torbox function can read it', has_table_privilege('service_role', oid, 'select'), 'for TorBox in a browser'
  from tables where t = 'torbox_keys'
  union all
  select t || ': one row per person' || case t when 'saved' then ' and thing' else '' end, exists (
      select from pg_constraint c where c.conrelid = tables.oid and c.contype = 'p'
        and pg_get_constraintdef(c.oid) = case t when 'saved' then 'PRIMARY KEY (user_id, id)' else 'PRIMARY KEY (user_id)' end), 'primary key'
  from own join tables using (t)
  union all
  select t || ': goes with the account', exists (
      select from pg_constraint c where c.conrelid = tables.oid and c.contype = 'f' and c.confrelid = 'auth.users'::regclass and c.confdeltype = 'c'), 'removed when the account is deleted'
  from own join tables using (t)
  union all
  select 'watch party: ' || lower(c), (select count(*) > 0 from pg_policies p where p.schemaname = 'realtime' and p.tablename = 'messages' and p.cmd = c and p.roles = '{authenticated}'
      and coalesce(p.qual, p.with_check) like '%party:%'), 'realtime policy'
  from unnest('{SELECT,INSERT}'::text[]) c
  union all
  select 'email pictures', exists (select from storage.buckets where id = 'email' and public), 'public bucket'
  union all
  select 'people with saved settings', (select count(*) from sets) > 0 or people.n = 0, (select count(*) from sets) || ' of ' || people.n || ' accounts'
  from people
  union all
  select 'setting ' || k, count(data) filter (where data ? k) > 0 or count(data) = 0, 'saved for ' || count(data) filter (where data ? k) || ' of ' || count(data)
  from wanted left join sets on true group by k
  union all
  select 'settings this check does not know', count(*) = 0, coalesce(string_agg(distinct k, ', '), 'none')
  from sets, jsonb_object_keys(data) k where k not in (table wanted)
  union all
  select 'saved ' || w, true, (select count(*) || ' rows, ' || count(distinct user_id) || ' people' from public.saved where id like w || '/%')
  from unnest('{list,folder,hist,video,cover}'::text[]) w
  union all
  select 'TorBox keys', true, (select count(*) from public.torbox_keys) || ' saved'
  union all
  select 'app language', true, count(*) filter (where raw_user_meta_data ? 'lang') || ' of ' || count(*) || ' accounts chose one'
  from auth.users
)
select case when ok then 'ok' else 'PROBLEM' end as result, part, detail from checks order by coalesce(ok, false), part;
