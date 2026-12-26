-- The torbox function looks up the signed-in person's key for browsers. Reading is all it needs.
grant select on public.torbox_keys to service_role;
