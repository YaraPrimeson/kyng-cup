
drop policy "Visible tournaments can be read" on public.tournaments;
create policy "Anonymous users can read visible tournaments"
on public.tournaments for select to anon
using (status in ('published', 'live', 'completed'));
create policy "Authenticated users can read visible or managed tournaments"
on public.tournaments for select to authenticated
using (
  status in ('published', 'live', 'completed')
  or private.is_tournament_admin(id)
);

drop policy "Visible tournament pairs can be read" on public.pairs;
create policy "Anonymous users can read visible tournament pairs"
on public.pairs for select to anon
using (
  exists (
    select 1 from public.tournaments t
    where t.id = pairs.tournament_id
      and t.status in ('published', 'live', 'completed')
  )
);
create policy "Authenticated users can read visible or managed pairs"
on public.pairs for select to authenticated
using (
  exists (
    select 1 from public.tournaments t
    where t.id = pairs.tournament_id
      and (
        t.status in ('published', 'live', 'completed')
        or private.is_tournament_admin(t.id)
      )
  )
);

drop policy "Visible tournament matches can be read" on public.matches;
create policy "Anonymous users can read visible tournament matches"
on public.matches for select to anon
using (
  exists (
    select 1 from public.tournaments t
    where t.id = matches.tournament_id
      and t.status in ('published', 'live', 'completed')
  )
);
create policy "Authenticated users can read visible or managed matches"
on public.matches for select to authenticated
using (
  exists (
    select 1 from public.tournaments t
    where t.id = matches.tournament_id
      and (
        t.status in ('published', 'live', 'completed')
        or private.is_tournament_admin(t.id)
      )
  )
);
