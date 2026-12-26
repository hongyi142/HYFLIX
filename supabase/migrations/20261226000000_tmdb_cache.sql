-- Recent TMDB answers, so popular pages load without asking TMDB again.
-- Only the tmdb function touches this table.
create table public.tmdb_cache (
  key text primary key,
  body jsonb not null,
  at timestamptz not null default now()
);
alter table public.tmdb_cache enable row level security;
revoke all on public.tmdb_cache from anon, authenticated;
grant all on public.tmdb_cache to service_role;
create index tmdb_cache_at on public.tmdb_cache (at);
