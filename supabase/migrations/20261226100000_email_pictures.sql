-- Pictures inside HYFLIX's emails. Anyone can see them, only the project can change them.
insert into storage.buckets (id, name, public) values ('email', 'email', true) on conflict (id) do nothing;
