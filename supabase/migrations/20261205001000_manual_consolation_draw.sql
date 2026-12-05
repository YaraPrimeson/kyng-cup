create or replace function public.confirm_playoff_draw(p_tournament_id uuid,p_pair_ids uuid[])
returns void language plpgsql security definer set search_path='' as $$
declare v_required integer;
begin
  if public.is_tournament_owner(p_tournament_id) is not true then raise exception 'Organiser access required'; end if;
  select playoff_participant_count into v_required from public.tournaments where id=p_tournament_id and format='group_knockout' for update;
  if v_required is null or cardinality(p_pair_ids) is distinct from v_required or (select count(distinct id) from unnest(p_pair_ids) id)<>v_required then raise exception 'Select the configured number of distinct qualifiers'; end if;
  if not exists(select 1 from public.group_matches where tournament_id=p_tournament_id)
    or exists(select 1 from public.group_matches where tournament_id=p_tournament_id and status<>'completed') then raise exception 'Complete every group match first'; end if;
  if (select count(*) from public.group_members gm join public.tournament_groups g on g.id=gm.group_id where g.tournament_id=p_tournament_id and gm.pair_id=any(p_pair_ids))<>v_required then raise exception 'A selected pair is not in this group stage'; end if;
  if exists(select 1 from public.matches where tournament_id=p_tournament_id and bracket_kind='basement'
    and (pair_one_id=any(p_pair_ids) or pair_two_id=any(p_pair_ids))) then raise exception 'A selected pair is already in the consolation draw'; end if;
  perform public.build_knockout_stage(p_tournament_id,p_pair_ids,'playoffs');
  update public.tournaments set status='live',updated_at=now() where id=p_tournament_id;
end; $$;


revoke all on function public.confirm_playoff_draw(uuid,uuid[]) from public,anon;
grant execute on function public.confirm_playoff_draw(uuid,uuid[]) to authenticated;

create function public.set_basement_draw(p_tournament_id uuid,p_pair_ids uuid[])
returns void language plpgsql security definer set search_path='' as $$
begin
  if public.is_tournament_owner(p_tournament_id) is not true then raise exception 'Organiser access required'; end if;
  perform 1 from public.tournaments where id=p_tournament_id and format='group_knockout' for update;
  if not found then raise exception 'Group tournament required'; end if;
  if not exists(select 1 from public.matches where tournament_id=p_tournament_id and bracket_kind='playoffs'
    and (pair_one_id is not null or pair_two_id is not null)) then raise exception 'Confirm the playoff draw first'; end if;
  if exists(select 1 from public.matches where tournament_id=p_tournament_id and bracket_kind='playoffs'
    and (pair_one_id=any(p_pair_ids) or pair_two_id=any(p_pair_ids))) then raise exception 'Select pairs outside the playoffs'; end if;
  perform public.build_knockout_stage(p_tournament_id,p_pair_ids,'basement');
end; $$;
revoke all on function public.set_basement_draw(uuid,uuid[]) from public,anon;
grant execute on function public.set_basement_draw(uuid,uuid[]) to authenticated;

-- The organiser bot and admin page confirm the same playoff-only draw.
do $$
declare
  definition text := pg_get_functiondef('public.telegram_organiser(bigint,text,jsonb)'::regprocedure);
  original text := 'perform public.confirm_group_qualifiers(tournament_id_input,';
begin
  if strpos(definition, original)=0 then raise exception 'Unexpected organiser draw definition'; end if;
  execute replace(definition, original, 'perform public.confirm_playoff_draw(tournament_id_input,');
end; $$;

create function public.save_group_live_score(p_match_id uuid,p_version timestamptz,p_one integer[],p_two integer[])
returns void language plpgsql security definer set search_path='' as $$
declare
  m public.group_matches%rowtype;
  n integer := cardinality(p_one);
  stamp timestamptz;
  sets jsonb := '[]';
  awards integer[] := '{}';
  i integer;
begin
  select * into m from public.group_matches where id=p_match_id for update;
  if not found or public.is_tournament_owner(m.tournament_id) is not true then raise exception 'Organiser access required'; end if;
  if m.status='completed' or m.updated_at is distinct from p_version then raise exception 'Match changed. Reopen the match to edit its current score.'; end if;
  if n is null or n not between 1 and 199 or cardinality(p_two) is distinct from n
    or array_ndims(p_one)<>1 or array_ndims(p_two)<>1 or array_lower(p_one,1)<>1 or array_lower(p_two,1)<>1 then raise exception 'Invalid set scores'; end if;
  for i in 1..n loop
    if p_one[i] is null or p_two[i] is null or p_one[i] not between 0 and 99 or p_two[i] not between 0 and 99 then raise exception 'Invalid game score'; end if;
    if i<n then
      if p_one[i]=p_two[i] then raise exception 'A finished set must have a winner'; end if;
      if i=any(m.awarded_sets) and m.pair_one_sets[i]=p_one[i] and m.pair_two_sets[i]=p_two[i] then
        sets:=sets||jsonb_build_array(jsonb_build_array(p_one[i],p_two[i],true));
        awards:=array_append(awards,i);
      else
        sets:=sets||jsonb_build_array(jsonb_build_array(p_one[i],p_two[i]));
      end if;
    end if;
  end loop;
  update public.group_matches set pair_one_sets=p_one,pair_two_sets=p_two,status='live',updated_at=clock_timestamp() where id=p_match_id;
  update public.group_matches set awarded_sets=awards where id=p_match_id returning updated_at into stamp;
  insert into telegram_ops.live_scores(match_id,group_match,match_version,play,undo)
    values(p_match_id,true,stamp,jsonb_build_object('sets',sets,'one',p_one[n],'two',p_two[n]),null)
    on conflict(match_id) do update set group_match=true,match_version=excluded.match_version,play=excluded.play,undo=null;
end; $$;
revoke all on function public.save_group_live_score(uuid,timestamptz,integer[],integer[]) from public,anon;
grant execute on function public.save_group_live_score(uuid,timestamptz,integer[],integer[]) to authenticated;
