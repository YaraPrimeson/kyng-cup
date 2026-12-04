create or replace function telegram_ops.match_action(p_tournament uuid,p_match uuid,p_group boolean,p_action text,p jsonb)
returns text language plpgsql set search_path='' as $$
declare
  target telegram_ops.match_rows%rowtype;
  before_play jsonb;
  after_play jsonb;
  previous_undo jsonb;
  stamp timestamptz := clock_timestamp();
  final_sets jsonb;
  one_sets integer[];
  two_sets integer[];
  awards integer[];
  wins integer[];
  winner uuid;
  tournament_status text;
begin
  if p_group then
    perform 1 from public.group_matches where id=p_match and tournament_id=p_tournament for update;
  else
    perform 1 from public.matches where id=p_match and tournament_id=p_tournament for update;
  end if;
  select * into target from telegram_ops.match_rows where id=p_match and tournament_id=p_tournament
    and (group_id is not null)=p_group;
  if not found or target.pair_one_id is null or target.pair_two_id is null then return 'Для матча нужны две пары.'; end if;
  if target.updated_at is distinct from (p->>'version')::timestamptz then return 'Матч уже обновился. Открыты свежие данные.'; end if;
  select status into tournament_status from public.tournaments where id=p_tournament;
  if tournament_status='completed' and p_action<>'correct' then return 'Турнир завершён.'; end if;
  if p_action='start' and target.status<> 'scheduled' then return 'Матч уже начат.'; end if;
  if p_action='correct' and target.status<>'completed' then return 'Матч ещё не завершён.'; end if;
  if p_action not in ('start','correct') and target.status<>'live' then return 'Начните матч, чтобы вести счёт.'; end if;
  before_play:=telegram_ops.play(p_match,p_group,target.updated_at,target.pair_one_sets,target.pair_two_sets,target.awarded_sets);
  after_play:=before_play;
  if p_action='undo' then
    select undo into after_play from telegram_ops.live_scores where match_id=p_match and group_match=p_group and match_version=target.updated_at;
    if after_play is null then return 'Действие уже отменено или счёт изменился.'; end if;
  elsif p_action in ('finish','finishwithset','finishsets','correct') then
    if p_action='correct' then
      if nullif(btrim(p->>'reason'),'') is null or length(p->>'reason')>300 then return 'Укажите причину правки до 300 символов.'; end if;
      final_sets:=p->'sets';
      if jsonb_typeof(final_sets) is distinct from 'array' or jsonb_array_length(final_sets)>198 then return 'Проверьте счёт сетов.'; end if;
      -- Preserve markers for unchanged manually awarded sets.
      select jsonb_agg(
        case when (before_play->'sets'->(i-1)->>2)='true'
          and (before_play->'sets'->(i-1))-2=item then item||'true'::jsonb else item end order by i)
      into final_sets from jsonb_array_elements(final_sets) with ordinality v(item,i1)
      cross join lateral (select i1::integer as i) idx;
    else
      if p_action='finishwithset' then
        after_play:=telegram_demo.next_match_play(before_play,p_group,'set',null,null);
        if after_play?'error' then return after_play->>'error'; end if;
      elsif p_action='finish' and ((before_play->>'one')::integer<>0 or (before_play->>'two')::integer<>0) then
        return 'Выберите, учитывать ли текущий сет.';
      end if;
      final_sets:=after_play->'sets';
    end if;
    select array_agg((item->>0)::integer order by i),array_agg((item->>1)::integer order by i),
      coalesce(array_agg(i::integer order by i) filter(where item->>2='true'),'{}')
      into one_sets,two_sets,awards from jsonb_array_elements(final_sets) with ordinality v(item,i);
    wins:=telegram_demo.wins(final_sets);
    if wins[1]=wins[2] then return 'Укажите решающий сет. Для завершения нужна победившая пара.'; end if;
    winner:=case when wins[1]>wins[2] then target.pair_one_id else target.pair_two_id end;
    -- Group score changes can change qualification even with the same winner.
    if p_action='correct' and p_group and exists(
      select 1 from public.matches where tournament_id=p_tournament and (pair_one_id is not null or pair_two_id is not null)
    ) then return 'Сетки уже подтверждены. Измените групповой результат в админке и проверьте состав сеток.'; end if;
    if p_group then
      perform public.record_group_match_result(p_match,one_sets,two_sets,winner);
      update public.group_matches set awarded_sets=awards,updated_at=stamp where id=p_match;
    else
      perform public.record_match_result(p_match,one_sets,two_sets,winner);
      update public.matches set awarded_sets=awards,updated_at=stamp where id=p_match;
      -- The shared web RPC closes the tournament at the main final. The Telegram
      -- workflow closes it explicitly after both brackets are complete.
      update public.tournaments set status=tournament_status,updated_at=stamp
        where id=p_tournament and status is distinct from tournament_status;
    end if;
    delete from telegram_ops.live_scores where match_id=p_match and group_match=p_group;
    insert into public.activity_log(tournament_id,entity_type,entity_id,action,changed_by,before_state,after_state)
    values(p_tournament,'match',p_match,case when p_action='correct' then 'telegram_correct' else 'telegram_finish' end,
      (select auth.uid()),before_play,jsonb_build_object('sets',final_sets,'winner_id',winner,'reason',p->>'reason'));
    return null;
  elsif p_action in ('setplus1','setplus2') then
    -- Use the recorded games when they award the set to the selected pair.
    -- A tied score or an override is recorded as a technical 1:0 or 0:1.
    wins := telegram_demo.wins(before_play->'sets');
    if wins[right(p_action,1)::integer] >= 99 then
      return 'Достигнут предел в 99 сетов для пары.';
    end if;
    declare
      a integer := (before_play->>'one')::integer;
      b integer := (before_play->>'two')::integer;
    begin
      if (p_action='setplus1' and a<=b) or (p_action='setplus2' and b<=a) then
        a := (p_action='setplus1')::integer;
        b := (p_action='setplus2')::integer;
      end if;
      after_play := jsonb_build_object('sets', (before_play->'sets') || jsonb_build_array(jsonb_build_array(a,b)),
        'one',0,'two',0);
    end;
    previous_undo := before_play;
  elsif p_action<>'start' then
    after_play:=telegram_demo.next_match_play(before_play,p_group,p_action,(p->>'one')::integer,(p->>'two')::integer);
    if after_play?'error' then return after_play->>'error'; end if;
    if after_play=before_play then return null; end if;
    previous_undo:=before_play;
  end if;
  -- Publish completed sets and the current game score to the shared match row.
  final_sets := after_play->'sets';
  if (after_play->>'one')::integer <> 0 or (after_play->>'two')::integer <> 0 then
    final_sets := final_sets || jsonb_build_array(jsonb_build_array((after_play->>'one')::integer,(after_play->>'two')::integer));
  end if;
  select coalesce(array_agg((item->>0)::integer order by i),'{}'),
    coalesce(array_agg((item->>1)::integer order by i),'{}'),
    coalesce(array_agg(i::integer order by i) filter(where item->>2='true'),'{}')
    into one_sets,two_sets,awards from jsonb_array_elements(final_sets) with ordinality v(item,i);
  if p_group then
    update public.group_matches set status='live',pair_one_sets=one_sets,pair_two_sets=two_sets,updated_at=stamp where id=p_match;
    update public.group_matches set awarded_sets=awards where id=p_match returning updated_at into stamp;
  else
    update public.matches set status='live',pair_one_sets=one_sets,pair_two_sets=two_sets,updated_at=stamp where id=p_match;
    update public.matches set awarded_sets=awards where id=p_match returning updated_at into stamp;
  end if;
  -- BEFORE UPDATE triggers can replace updated_at: use the actual persisted version.
  insert into telegram_ops.live_scores values(p_match,p_group,stamp,after_play,previous_undo)
    on conflict(match_id) do update set group_match=excluded.group_match,match_version=stamp,play=after_play,undo=previous_undo;
  if p_action='undo' then
    insert into public.activity_log(tournament_id,entity_type,entity_id,action,changed_by,before_state,after_state)
    values(p_tournament,'match',p_match,'telegram_undo',(select auth.uid()),before_play,after_play);
  end if;
  return null;
end;
$$;
