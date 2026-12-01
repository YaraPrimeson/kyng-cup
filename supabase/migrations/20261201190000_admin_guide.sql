create table public.admin_guides (
  slug text primary key,
  content jsonb not null,
  image_data text,
  updated_at timestamptz not null default now()
);
alter table public.admin_guides enable row level security;
revoke all on public.admin_guides from public, anon, authenticated;
grant select on public.admin_guides to authenticated;
grant all on public.admin_guides to service_role;
create policy "Approved admins read guides" on public.admin_guides for select to authenticated
using ((select public.is_global_admin()));
