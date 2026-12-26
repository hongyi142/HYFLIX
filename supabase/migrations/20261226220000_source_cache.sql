-- Recent answers from the video and torrent sources, so the same search is not made again.
-- Only the sources function touches this table.
create table public.source_cache (
  key text primary key,
  body jsonb not null,
  at timestamptz not null default now()
);
alter table public.source_cache enable row level security;
revoke all on public.source_cache from anon, authenticated;
grant all on public.source_cache to service_role;
create index source_cache_at on public.source_cache (at);
