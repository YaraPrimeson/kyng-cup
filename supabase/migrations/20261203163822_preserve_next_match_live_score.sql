-- A score correction with the same winner must not invalidate the next
-- match's live draft. Keep the existing locks and winner-change checks.
do $$
declare
  definition text := pg_get_functiondef('public.record_match_result(uuid,integer[],integer[],uuid)'::regprocedure);
  slot text;
  original text;
begin
  foreach slot in array array['pair_one_id', 'pair_two_id'] loop
    original := format('update public.matches set %I = p_winner_id, updated_at = now() where id = v_match.next_match_id;', slot);
    if strpos(definition, original) = 0 then
      raise exception 'Unexpected record_match_result definition for %', slot;
    end if;
    definition := replace(definition, original, format(
      'update public.matches set %1$I = p_winner_id, updated_at = now() where id = v_match.next_match_id and %1$I is distinct from p_winner_id;', slot
    ));
  end loop;
  execute definition;
end;
$$;
