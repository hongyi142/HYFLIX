-- Each person's own TorBox key, so it follows them to other devices.
create table public.torbox_keys (
  user_id uuid primary key default auth.uid() references auth.users on delete cascade,
  key text not null check (length(key) between 1 and 200)
);
alter table public.torbox_keys enable row level security;
revoke all on public.torbox_keys from anon, authenticated;
grant select, insert, update, delete on public.torbox_keys to authenticated;
create policy "only your own" on public.torbox_keys for all to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
