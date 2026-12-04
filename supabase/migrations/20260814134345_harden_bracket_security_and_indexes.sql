
create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated;

create or replace function private.is_tournament_admin(p_tournament_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, private, pg_temp
as $$
  select exists (
    select 1
    from public.tournament_admins ta
    where ta.tournament_id = p_tournament_id
      and ta.user_id = (select auth.uid())
  );
$$;

revoke all on function private.is_tournament_admin(uuid) from public, anon;
grant execute on function private.is_tournament_admin(uuid) to authenticated;

drop policy "Public tournaments are visible" on public.tournaments;
drop policy "Tournament admins can view drafts" on public.tournaments;
drop policy "Tournament admins can update tournaments" on public.tournaments;
create policy "Visible tournaments can be read"
on public.tournaments for select
to anon, authenticated
using (
  status in ('published', 'live', 'completed')
  or (select auth.role()) = 'authenticated'
     and private.is_tournament_admin(id)
);
create policy "Tournament admins can update tournaments"
on public.tournaments for update
to authenticated
using (private.is_tournament_admin(id))
with check (private.is_tournament_admin(id));

drop policy "Public pairs are visible" on public.pairs;
drop policy "Tournament admins can manage pairs" on public.pairs;
create policy "Visible tournament pairs can be read"
on public.pairs for select
to anon, authenticated
using (
  exists (
    select 1 from public.tournaments t
    where t.id = pairs.tournament_id
      and (
        t.status in ('published', 'live', 'completed')
        or ((select auth.role()) = 'authenticated' and private.is_tournament_admin(t.id))
      )
  )
);
create policy "Tournament admins can insert pairs"
on public.pairs for insert
to authenticated
with check (private.is_tournament_admin(tournament_id));
create policy "Tournament admins can update pairs"
on public.pairs for update
to authenticated
using (private.is_tournament_admin(tournament_id))
with check (private.is_tournament_admin(tournament_id));
create policy "Tournament admins can delete pairs"
on public.pairs for delete
to authenticated
using (private.is_tournament_admin(tournament_id));

drop policy "Public matches are visible" on public.matches;
drop policy "Tournament admins can manage matches" on public.matches;
create policy "Visible tournament matches can be read"
on public.matches for select
to anon, authenticated
using (
  exists (
    select 1 from public.tournaments t
    where t.id = matches.tournament_id
      and (
        t.status in ('published', 'live', 'completed')
        or ((select auth.role()) = 'authenticated' and private.is_tournament_admin(t.id))
      )
  )
);
create policy "Tournament admins can insert matches"
on public.matches for insert
to authenticated
with check (private.is_tournament_admin(tournament_id));
create policy "Tournament admins can update matches"
on public.matches for update
to authenticated
using (private.is_tournament_admin(tournament_id))
with check (private.is_tournament_admin(tournament_id));
create policy "Tournament admins can delete matches"
on public.matches for delete
to authenticated
using (private.is_tournament_admin(tournament_id));

drop policy "Tournament admins can read result history" on public.match_result_history;
create policy "Tournament admins can read result history"
on public.match_result_history for select
to authenticated
using (private.is_tournament_admin(tournament_id));
create policy "Tournament admins can insert result history"
on public.match_result_history for insert
to authenticated
with check (
  private.is_tournament_admin(tournament_id)
  and changed_by = (select auth.uid())
);

create or replace function public.record_match_result(
  p_match_id uuid,
  p_pair_one_sets integer[],
  p_pair_two_sets integer[],
  p_winner_id uuid
)
returns public.matches
language plpgsql
security invoker
set search_path = public, private, pg_temp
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

  if not private.is_tournament_admin(v_match.tournament_id) then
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
      update public.matches set pair_one_id = p_winner_id
      where id = v_match.next_match_id;
    else
      update public.matches set pair_two_id = p_winner_id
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

grant insert on public.match_result_history to authenticated;
grant usage, select on sequence public.match_result_history_id_seq to authenticated;

drop function public.is_tournament_admin(uuid);

create index if not exists tournament_admins_user_id_idx
  on public.tournament_admins(user_id);
create index if not exists matches_pair_one_id_idx
  on public.matches(pair_one_id);
create index if not exists matches_pair_two_id_idx
  on public.matches(pair_two_id);
create index if not exists matches_winner_id_idx
  on public.matches(winner_id);
create index if not exists match_result_history_tournament_id_idx
  on public.match_result_history(tournament_id);
create index if not exists match_result_history_changed_by_idx
  on public.match_result_history(changed_by);
