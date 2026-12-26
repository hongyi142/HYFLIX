-- Each person's library and settings, one row per thing, so devices can be merged.
create table public.saved (
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  id text not null check (length(id) <= 100),
  data jsonb not null check (pg_column_size(data) <= 20000),
  primary key (user_id, id)
);
alter table public.saved enable row level security;
revoke all on public.saved from anon, authenticated;
grant select, insert, update, delete on public.saved to authenticated;
create policy "only your own" on public.saved for all to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- Watch parties run over Realtime. Anyone signed in who knows the code can take part.
create policy "hear a party" on realtime.messages for select to authenticated using (realtime.topic() like 'party:%' and extension in ('broadcast', 'presence'));
create policy "speak in a party" on realtime.messages for insert to authenticated with check (realtime.topic() like 'party:%' and extension in ('broadcast', 'presence'));
