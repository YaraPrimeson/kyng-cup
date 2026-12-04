alter table public.tournaments add column is_test boolean not null default false;

create policy "Visitors see public tournaments only" on public.tournaments
  as restrictive for select to anon using (not is_test);
create policy "Only organisers see test tournaments" on public.tournaments
  as restrictive for select to authenticated using (not is_test or (select public.is_global_admin()));

-- Keep legacy draft galleries and registrations under their existing policies.
create function player_private.is_test_tournament(target uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.tournaments where id = target and is_test)
$$;
revoke all on function player_private.is_test_tournament(uuid) from public;
grant execute on function player_private.is_test_tournament(uuid) to anon, authenticated;
create policy "Test isolation anon" on public.pairs
  as restrictive for select to anon using (not player_private.is_test_tournament(tournament_id));
create policy "Test isolation authenticated" on public.pairs
  as restrictive for select to authenticated using (not player_private.is_test_tournament(tournament_id) or (select public.is_global_admin()));
create policy "Test isolation anon" on public.matches
  as restrictive for select to anon using (not player_private.is_test_tournament(tournament_id));
create policy "Test isolation authenticated" on public.matches
  as restrictive for select to authenticated using (not player_private.is_test_tournament(tournament_id) or (select public.is_global_admin()));
create policy "Test isolation anon" on public.group_matches
  as restrictive for select to anon using (not player_private.is_test_tournament(tournament_id));
create policy "Test isolation authenticated" on public.group_matches
  as restrictive for select to authenticated using (not player_private.is_test_tournament(tournament_id) or (select public.is_global_admin()));
create policy "Test isolation anon" on public.tournament_groups
  as restrictive for select to anon using (not player_private.is_test_tournament(tournament_id));
create policy "Test isolation authenticated" on public.tournament_groups
  as restrictive for select to authenticated using (not player_private.is_test_tournament(tournament_id) or (select public.is_global_admin()));
create policy "Test isolation anon" on public.tournament_galleries
  as restrictive for select to anon using (not player_private.is_test_tournament(tournament_id));
create policy "Test isolation authenticated" on public.tournament_galleries
  as restrictive for select to authenticated using (not player_private.is_test_tournament(tournament_id) or (select public.is_global_admin()));
create policy "Test isolation anon" on public.tournament_gallery_photos
  as restrictive for select to anon using (not player_private.is_test_tournament(tournament_id));
create policy "Test isolation authenticated" on public.tournament_gallery_photos
  as restrictive for select to authenticated using (not player_private.is_test_tournament(tournament_id) or (select public.is_global_admin()));
create policy "Test isolation anon" on public.tournament_registrations
  as restrictive for select to anon using (not player_private.is_test_tournament(tournament_id));
create policy "Test isolation authenticated" on public.tournament_registrations
  as restrictive for select to authenticated using (not player_private.is_test_tournament(tournament_id) or (select public.is_global_admin()));


-- Reuse the regular setup transaction, including its organiser check and validation.
create function public.create_test_tournament_setup(p_name text, p_slug text, p_location text,
  p_starts_at timestamptz, p_ends_at timestamptz, p_sport text, p_status text,
  p_format text, p_pairs jsonb, p_groups jsonb) returns uuid
language plpgsql security invoker set search_path = '' as $$
declare
  tournament uuid;
begin
  if p_status is distinct from 'test' or not public.is_global_admin() then
    raise exception 'Organiser access required';
  end if;
  tournament := public.create_tournament_setup(p_name,p_slug,p_location,p_starts_at,p_ends_at,
    p_sport,'published',p_format,p_pairs,p_groups);
  update public.tournaments set is_test = true where id = tournament;
  if not found then raise exception 'Could not set test visibility'; end if;
  return tournament;
end $$;
revoke all on function public.create_test_tournament_setup(text,text,text,timestamptz,timestamptz,text,text,text,jsonb,jsonb) from public, anon;
grant execute on function public.create_test_tournament_setup(text,text,text,timestamptz,timestamptz,text,text,text,jsonb,jsonb) to authenticated;

-- These projections run with definer privileges. Apply the same visibility filter
-- at their tournament join, preserving the installed return types and grants.
do $$
declare
  rule record;
  definition text;
begin
  for rule in select * from (values
    ('public.get_my_match_history()', 'JOIN public.tournaments t ON t.id=r.tournament_id'),
    ('public.get_my_repeat_registration(uuid)', 'join public.tournaments t on t.id = r.tournament_id'),
    ('public.get_my_season_ranking()', 'join public.tournaments t on t.id = l.tournament_id'),
    ('public.get_my_upcoming_matches()', 'join public.tournaments t on t.id = m.tournament_id'),
    ('gallery_internal.published_album_cards()', 'join public.tournaments t on t.id = g.tournament_id')
  ) as joins(signature, clause)
  loop
    definition := pg_get_functiondef(rule.signature::regprocedure);
    if position(rule.clause in definition) = 0 then
      raise exception 'Review tournament visibility in %', rule.signature;
    end if;
    execute replace(definition,rule.clause,rule.clause || ' and not t.is_test');
  end loop;
end $$;
