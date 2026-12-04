
create extension if not exists pgcrypto;

create table public.tournaments (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique check (slug ~ '^[a-z0-9]+(?:-[a-z0-9]+)*$'),
  name text not null,
  location text,
  starts_at timestamptz,
  bracket_size integer not null default 16 check (bracket_size in (4, 8, 16, 32, 64)),
  status text not null default 'draft' check (status in ('draft', 'published', 'live', 'completed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.tournament_admins (
  tournament_id uuid not null references public.tournaments(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (tournament_id, user_id)
);

create table public.pairs (
  id uuid primary key default gen_random_uuid(),
  tournament_id uuid not null references public.tournaments(id) on delete cascade,
  name text not null,
  player_one text not null,
  player_two text not null,
  seed integer,
  country_code text,
  created_at timestamptz not null default now(),
  unique (tournament_id, seed)
);

create table public.matches (
  id uuid primary key default gen_random_uuid(),
  tournament_id uuid not null references public.tournaments(id) on delete cascade,
  round integer not null check (round between 1 and 6),
  position integer not null check (position > 0),
  pair_one_id uuid references public.pairs(id) on delete restrict,
  pair_two_id uuid references public.pairs(id) on delete restrict,
  pair_one_sets integer[] not null default '{}',
  pair_two_sets integer[] not null default '{}',
  winner_id uuid references public.pairs(id) on delete restrict,
  status text not null default 'scheduled' check (status in ('scheduled', 'live', 'completed')),
  court text,
  scheduled_at timestamptz,
  completed_at timestamptz,
  next_match_id uuid references public.matches(id) on delete set null,
  next_slot smallint check (next_slot in (1, 2)),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (tournament_id, round, position),
  check ((next_match_id is null and next_slot is null) or (next_match_id is not null and next_slot is not null)),
  check (winner_id is null or winner_id = pair_one_id or winner_id = pair_two_id)
);

create table public.match_result_history (
  id bigint generated always as identity primary key,
  match_id uuid not null references public.matches(id) on delete cascade,
  tournament_id uuid not null references public.tournaments(id) on delete cascade,
  changed_by uuid references auth.users(id) on delete set null,
  previous_state jsonb not null,
  new_state jsonb not null,
  created_at timestamptz not null default now()
);

create index pairs_tournament_id_idx on public.pairs(tournament_id);
create index matches_tournament_round_position_idx on public.matches(tournament_id, round, position);
create index matches_next_match_id_idx on public.matches(next_match_id);
create index match_result_history_match_id_created_at_idx on public.match_result_history(match_id, created_at desc);

create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create trigger tournaments_set_updated_at
before update on public.tournaments
for each row execute function public.set_updated_at();

create trigger matches_set_updated_at
before update on public.matches
for each row execute function public.set_updated_at();

create or replace function public.is_tournament_admin(p_tournament_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.tournament_admins ta
    where ta.tournament_id = p_tournament_id
      and ta.user_id = (select auth.uid())
  );
$$;

create or replace function public.record_match_result(
  p_match_id uuid,
  p_pair_one_sets integer[],
  p_pair_two_sets integer[],
  p_winner_id uuid
)
returns public.matches
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_match public.matches;
  v_next public.matches;
  v_old jsonb;
  v_new jsonb;
begin
  select * into v_match
  from public.matches
  where id = p_match_id
  for update;

  if not found then
    raise exception 'Match not found';
  end if;

  if not public.is_tournament_admin(v_match.tournament_id) then
    raise exception 'Not authorized';
  end if;

  if v_match.pair_one_id is null or v_match.pair_two_id is null then
    raise exception 'Both pairs must be assigned before recording a result';
  end if;

  if p_winner_id is distinct from v_match.pair_one_id
     and p_winner_id is distinct from v_match.pair_two_id then
    raise exception 'Winner must be one of the pairs in this match';
  end if;

  if coalesce(array_length(p_pair_one_sets, 1), 0) = 0
     or array_length(p_pair_one_sets, 1) is distinct from array_length(p_pair_two_sets, 1) then
    raise exception 'Set scores must be present and have equal length';
  end if;

  if exists (
    select 1 from unnest(p_pair_one_sets || p_pair_two_sets) score
    where score < 0 or score > 99
  ) then
    raise exception 'Set scores must be between 0 and 99';
  end if;

  if v_match.next_match_id is not null then
    select * into v_next
    from public.matches
    where id = v_match.next_match_id
    for update;

    if v_next.status = 'completed' and v_match.winner_id is distinct from p_winner_id then
      raise exception 'Cannot change a result after the next match is completed';
    end if;
  end if;

  v_old := to_jsonb(v_match);

  update public.matches
  set pair_one_sets = p_pair_one_sets,
      pair_two_sets = p_pair_two_sets,
      winner_id = p_winner_id,
      status = 'completed',
      completed_at = now()
  where id = p_match_id
  returning * into v_match;

  if v_match.next_match_id is not null then
    if v_match.next_slot = 1 then
      update public.matches
      set pair_one_id = p_winner_id
      where id = v_match.next_match_id;
    else
      update public.matches
      set pair_two_id = p_winner_id
      where id = v_match.next_match_id;
    end if;
  end if;

  v_new := to_jsonb(v_match);

  insert into public.match_result_history (
    match_id, tournament_id, changed_by, previous_state, new_state
  ) values (
    v_match.id, v_match.tournament_id, (select auth.uid()), v_old, v_new
  );

  return v_match;
end;
$$;

alter table public.tournaments enable row level security;
alter table public.tournament_admins enable row level security;
alter table public.pairs enable row level security;
alter table public.matches enable row level security;
alter table public.match_result_history enable row level security;

create policy "Public tournaments are visible"
on public.tournaments for select
to anon, authenticated
using (status in ('published', 'live', 'completed'));

create policy "Tournament admins can view drafts"
on public.tournaments for select
to authenticated
using (public.is_tournament_admin(id));

create policy "Tournament admins can update tournaments"
on public.tournaments for update
to authenticated
using (public.is_tournament_admin(id))
with check (public.is_tournament_admin(id));

create policy "Public pairs are visible"
on public.pairs for select
to anon, authenticated
using (
  exists (
    select 1 from public.tournaments t
    where t.id = pairs.tournament_id
      and t.status in ('published', 'live', 'completed')
  )
);

create policy "Tournament admins can manage pairs"
on public.pairs for all
to authenticated
using (public.is_tournament_admin(tournament_id))
with check (public.is_tournament_admin(tournament_id));

create policy "Public matches are visible"
on public.matches for select
to anon, authenticated
using (
  exists (
    select 1 from public.tournaments t
    where t.id = matches.tournament_id
      and t.status in ('published', 'live', 'completed')
  )
);

create policy "Tournament admins can manage matches"
on public.matches for all
to authenticated
using (public.is_tournament_admin(tournament_id))
with check (public.is_tournament_admin(tournament_id));

create policy "Admins can see their tournament assignments"
on public.tournament_admins for select
to authenticated
using (user_id = (select auth.uid()));

create policy "Tournament admins can read result history"
on public.match_result_history for select
to authenticated
using (public.is_tournament_admin(tournament_id));

revoke all on public.tournaments, public.tournament_admins, public.pairs, public.matches, public.match_result_history from anon, authenticated;
grant select on public.tournaments, public.pairs, public.matches to anon, authenticated;
grant insert, update, delete on public.pairs, public.matches to authenticated;
grant update on public.tournaments to authenticated;
grant select on public.tournament_admins, public.match_result_history to authenticated;
revoke all on function public.is_tournament_admin(uuid) from public, anon;
grant execute on function public.is_tournament_admin(uuid) to authenticated;
revoke all on function public.record_match_result(uuid, integer[], integer[], uuid) from public, anon;
grant execute on function public.record_match_result(uuid, integer[], integer[], uuid) to authenticated;

alter table public.tournaments replica identity full;
alter table public.pairs replica identity full;
alter table public.matches replica identity full;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'tournaments'
  ) then
    alter publication supabase_realtime add table public.tournaments;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'pairs'
  ) then
    alter publication supabase_realtime add table public.pairs;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'matches'
  ) then
    alter publication supabase_realtime add table public.matches;
  end if;
end
$$;
