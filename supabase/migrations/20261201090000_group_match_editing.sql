create or replace function public.add_group_match(p_group_id uuid, p_pair_one_id uuid, p_pair_two_id uuid, p_match_id uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_tournament uuid; v_existing public.group_matches; v_position integer;
begin
  select tournament_id into v_tournament from public.tournament_groups where id=p_group_id;
  if v_tournament is null or public.is_tournament_owner(v_tournament) is not true then raise exception 'Organiser access required'; end if;
  perform 1 from public.tournaments where id=v_tournament for update;
  perform 1 from public.tournament_groups where id=p_group_id for update;
  select * into v_existing from public.group_matches where id=p_match_id;
  if found then
    if v_existing.group_id=p_group_id and v_existing.pair_one_id=p_pair_one_id and v_existing.pair_two_id=p_pair_two_id then return p_match_id; end if;
    raise exception 'Match request conflicts with an existing match';
  end if;
  if p_match_id is null or p_pair_one_id is null or p_pair_two_id is null or p_pair_one_id=p_pair_two_id
    or (select count(*) from public.group_members where group_id=p_group_id and pair_id in (p_pair_one_id,p_pair_two_id))<>2
    then raise exception 'Select two different pairs from this group'; end if;
  select coalesce(max(position),0)+1 into v_position from public.group_matches where group_id=p_group_id;
  insert into public.group_matches(id,tournament_id,group_id,position,pair_one_id,pair_two_id)
    values(p_match_id,v_tournament,p_group_id,v_position,p_pair_one_id,p_pair_two_id);
  return p_match_id;
end; $$;
revoke all on function public.add_group_match(uuid,uuid,uuid,uuid) from public,anon;
grant execute on function public.add_group_match(uuid,uuid,uuid,uuid) to authenticated;

create or replace function public.set_group_qualification(p_tournament_id uuid, p_counts jsonb)
returns void language plpgsql security definer set search_path='' as $$
declare v_group record; v_count integer; v_total integer:=0;
begin
  if public.is_tournament_owner(p_tournament_id) is not true then raise exception 'Organiser access required'; end if;
  perform 1 from public.tournaments where id=p_tournament_id and format='group_knockout' for update;
  if not found then raise exception 'Group tournament required'; end if;
  if jsonb_typeof(p_counts) is distinct from 'object' then raise exception 'Provide a count for every group'; end if;
  if exists(select 1 from public.matches where tournament_id=p_tournament_id and (status<>'scheduled' or cardinality(pair_one_sets)>0 or cardinality(pair_two_sets)>0))
    then raise exception 'Reset knockout results before changing qualification'; end if;
  if (select count(*) from jsonb_object_keys(p_counts))<>(select count(*) from public.tournament_groups where tournament_id=p_tournament_id)
    then raise exception 'Provide a count for every group'; end if;
  for v_group in select id from public.tournament_groups where tournament_id=p_tournament_id for update loop
    if not(p_counts ? v_group.id::text) or (p_counts->>v_group.id::text) !~ '^[0-9]+$' or p_counts->>v_group.id::text is null then raise exception 'Invalid qualifier count'; end if;
    v_count:=(p_counts->>v_group.id::text)::integer;
    if v_count>(select count(*) from public.group_members where group_id=v_group.id) then raise exception 'Too many qualifiers for this group'; end if;
    v_total:=v_total+v_count;
    update public.tournament_groups set qualify_count=v_count where id=v_group.id;
  end loop;
  if v_total<2 or v_total>64 then raise exception 'Select between 2 and 64 qualifiers in total'; end if;
  update public.tournaments set playoff_participant_count=v_total,updated_at=now() where id=p_tournament_id;
end; $$;
revoke all on function public.set_group_qualification(uuid,jsonb) from public,anon;
grant execute on function public.set_group_qualification(uuid,jsonb) to authenticated;
