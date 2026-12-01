-- Confirmation and participant creation commit together. Existing explicit links are preserved.
create or replace function player_private.add_confirmed_registration_pair()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  pair_id uuid;
  next_seed integer;
  pair_count integer;
begin
  if new.status <> 'confirmed' then return new; end if;
  if auth.uid() is null or public.is_tournament_admin(new.tournament_id) is not true then
    raise exception 'Organiser access required' using errcode = '42501';
  end if;
  perform 1 from public.tournaments where id = new.tournament_id for update;
  if exists (select 1 from player_private.registration_pair_links where registration_id = new.id) then
    return new;
  end if;
  select coalesce(max(seed), 0) + 1, count(*) into next_seed, pair_count
    from public.pairs where tournament_id = new.tournament_id;
  if pair_count >= 64 then raise exception 'Tournament supports at most 64 pairs' using errcode = '23514'; end if;
  insert into public.pairs(tournament_id, name, player_one, player_two, seed)
  values (new.tournament_id,
    coalesce(nullif(btrim(new.pair_name), ''), new.player_one_last_name || ' & ' || new.player_two_last_name),
    concat_ws(' ', new.player_one_first_name, new.player_one_last_name),
    concat_ws(' ', new.player_two_first_name, new.player_two_last_name), next_seed)
  returning id into pair_id;
  insert into player_private.registration_pair_links(registration_id, pair_id, tournament_id)
    values (new.id, pair_id, new.tournament_id);
  update public.tournaments set participant_count = greatest(participant_count, pair_count + 1)
    where id = new.tournament_id;
  return new;
end;
$$;
revoke all on function player_private.add_confirmed_registration_pair() from public, anon, authenticated;
create trigger add_confirmed_registration_pair
  after update of status on public.tournament_registrations
  for each row execute function player_private.add_confirmed_registration_pair();
