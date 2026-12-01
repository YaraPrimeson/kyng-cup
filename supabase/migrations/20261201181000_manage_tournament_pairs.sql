-- Roster changes are atomic and owner-authorized. Played tournaments keep their history.
create or replace function public.manage_tournament_pair(
  p_tournament_id uuid, p_pair_id uuid default null, p_name text default null,
  p_player_one text default null, p_player_two text default null, p_group_id uuid default null
) returns uuid language plpgsql security definer set search_path='' as $$
declare
  t public.tournaments%rowtype;
  result_id uuid;
  v_group_id uuid;
  member_count integer;
  pair_count integer;
  next_number integer;
  opponent record;
  ids uuid[];
begin
  if auth.uid() is null or public.is_tournament_owner(p_tournament_id) is not true then
    raise exception 'Organiser access required' using errcode='42501';
  end if;
  select * into t from public.tournaments where id=p_tournament_id for update;
  if not found then raise exception 'Tournament not found'; end if;
  perform 1 from public.matches where tournament_id=t.id order by id for update;
  perform 1 from public.group_matches where tournament_id=t.id order by id for update;
  if t.status='completed'
    or exists(select 1 from public.matches where tournament_id=t.id and (status<>'scheduled' or cardinality(pair_one_sets)>0 or cardinality(pair_two_sets)>0))
    or exists(select 1 from public.group_matches where tournament_id=t.id and (status<>'scheduled' or cardinality(pair_one_sets)>0 or cardinality(pair_two_sets)>0)) then
    raise exception 'Reset match results before changing participants';
  end if;
  if t.format='group_knockout' and exists(select 1 from public.matches where tournament_id=t.id and (pair_one_id is not null or pair_two_id is not null)) then
    raise exception 'Reset the playoff draw before changing participants';
  end if;
  select count(*) into pair_count from public.pairs where tournament_id=t.id;
  if p_pair_id is null then
    if pair_count>=64 then raise exception 'Tournament supports at most 64 pairs'; end if;
    if nullif(btrim(p_name),'') is null or nullif(btrim(p_player_one),'') is null or nullif(btrim(p_player_two),'') is null
      or greatest(length(p_name),length(p_player_one),length(p_player_two))>100 then raise exception 'Fill in all three names (up to 100 characters)'; end if;
    if t.format='group_knockout' and not exists(select 1 from public.tournament_groups where id=p_group_id and tournament_id=t.id) then
      raise exception 'Select a group from this tournament';
    end if;
    select coalesce(max(seed),0)+1 into next_number from public.pairs where tournament_id=t.id;
    insert into public.pairs(tournament_id,name,player_one,player_two,seed)
    values(t.id,btrim(p_name),btrim(p_player_one),btrim(p_player_two),next_number) returning id into result_id;
    if t.format='group_knockout' then
      select coalesce(max(position),0)+1 into next_number from public.group_members where group_id=p_group_id;
      insert into public.group_members(group_id,pair_id,position) values(p_group_id,result_id,next_number);
      select coalesce(max(position),0) into next_number from public.group_matches where group_id=p_group_id;
      for opponent in select pair_id from public.group_members where group_id=p_group_id and pair_id<>result_id order by position loop
        next_number:=next_number+1;
        insert into public.group_matches(tournament_id,group_id,position,pair_one_id,pair_two_id)
          values(t.id,p_group_id,next_number,opponent.pair_id,result_id);
      end loop;
    end if;
  else
    if not exists(select 1 from public.pairs where id=p_pair_id and tournament_id=t.id) then raise exception 'Pair not found'; end if;
    if pair_count<=2 then raise exception 'Keep at least two pairs'; end if;
    select gm.group_id into v_group_id from public.group_members gm join public.tournament_groups g on g.id=gm.group_id
      where gm.pair_id=p_pair_id and g.tournament_id=t.id;
    if v_group_id is not null then
      select count(*) into member_count from public.group_members gm where gm.group_id=v_group_id;
      if member_count<=greatest(2,(select qualify_count from public.tournament_groups where id=v_group_id)) then
        raise exception 'Keep at least two pairs and enough qualifiers in each group';
      end if;
    end if;
    delete from public.group_matches where tournament_id=t.id and (pair_one_id=p_pair_id or pair_two_id=p_pair_id);
    if t.format='knockout' then delete from public.matches where tournament_id=t.id; end if;
    -- Keep the application, but remove the participant link and return it to review.
    update public.tournament_registrations set status='reviewing' where id in
      (select registration_id from player_private.registration_pair_links where pair_id=p_pair_id and tournament_id=t.id);
    delete from public.pairs where id=p_pair_id and tournament_id=t.id;
    result_id:=p_pair_id;
  end if;
  select array_agg(id order by seed nulls last,id) into ids from public.pairs where tournament_id=t.id;
  update public.tournaments set participant_count=cardinality(ids) where id=t.id;
  if t.format='knockout' then perform public.build_knockout_stage(t.id,ids,'playoffs'); end if;
  insert into public.activity_log(tournament_id,entity_type,entity_id,action,changed_by)
    values(t.id,'pair',result_id,case when p_pair_id is null then 'add_pair' else 'remove_pair' end,auth.uid());
  return result_id;
end;
$$;
revoke all on function public.manage_tournament_pair(uuid,uuid,text,text,text,uuid) from public,anon;
grant execute on function public.manage_tournament_pair(uuid,uuid,text,text,text,uuid) to authenticated;
