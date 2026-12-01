import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { PGlite } from "@electric-sql/pglite";

test("group edits enforce membership, idempotency, atomic quotas and organiser access", async () => {
  const db = new PGlite();
  const cup = "11111111-1111-1111-1111-111111111111";
  const group = "22222222-2222-2222-2222-222222222222";
  const other = "22222222-2222-2222-2222-222222222223";
  const a = "33333333-3333-3333-3333-333333333331";
  const b = "33333333-3333-3333-3333-333333333332";
  const match = "44444444-4444-4444-4444-444444444444";
  try {
    await db.exec(await readFile(new URL("./fixtures/player-history-schema.sql",import.meta.url),"utf8"));
    await db.exec(`
      create table group_members(group_id uuid,pair_id uuid);
      create or replace function is_tournament_owner(p_tournament_id uuid) returns boolean language sql as $$select true$$;
      insert into tournaments(id,name,slug,format,participant_count,playoff_participant_count) values ('${cup}','Test','test','group_knockout',4,2);
      insert into tournament_groups(id,tournament_id,code,qualify_count) values ('${group}','${cup}','A',1),('${other}','${cup}','B',1);
      insert into group_members values ('${group}','${a}'),('${group}','${b}'),('${other}','${a}'),('${other}','${b}');
    `);
    await db.exec(await readFile(new URL("../supabase/migrations/20261201090000_group_match_editing.sql",import.meta.url),"utf8"));
    const add = () => db.query("select add_group_match($1,$2,$3,$4)",[group,a,b,match]);
    await add(); await add();
    assert.equal((await db.query("select count(*)::int as n from group_matches")).rows[0].n,1);
    await assert.rejects(db.query("select add_group_match($1,$2,$3,$4)",[group,a,a,"44444444-4444-4444-4444-444444444445"]),/different pairs/);
    await assert.rejects(db.query("select add_group_match($1,$2,$3,$4)",[group,a,other,"44444444-4444-4444-4444-444444444445"]),/different pairs/);
    await db.query("select set_group_qualification($1,$2)",[cup,JSON.stringify({[group]:2,[other]:0})]);
    assert.deepEqual((await db.query("select qualify_count from tournament_groups order by id")).rows.map(r=>r.qualify_count),[2,0]);
    await assert.rejects(db.query("select set_group_qualification($1,$2)",[cup,JSON.stringify({[group]:1,[other]:3})]),/Too many/);
    assert.equal((await db.query("select qualify_count from tournament_groups where id=$1",[group])).rows[0].qualify_count,2);
    await assert.rejects(db.query("select set_group_qualification($1,$2)",[cup,JSON.stringify({[group]:0,[other]:0})]),/between 2/);
    await assert.rejects(db.query("select set_group_qualification($1,$2)",[cup,JSON.stringify({[group]:null,[other]:2})]),/Invalid/);
    await db.exec(`insert into matches(tournament_id,round,position,status,pair_one_sets,pair_two_sets) values ('${cup}',1,1,'live',array[2],array[1])`);
    await assert.rejects(db.query("select set_group_qualification($1,$2)",[cup,JSON.stringify({[group]:1,[other]:1})]),/Reset knockout/);
    await db.exec("create or replace function is_tournament_owner(p_tournament_id uuid) returns boolean language sql as $$select false$$");
    await assert.rejects(add(),/Organiser access/);
    await assert.rejects(db.query("select set_group_qualification($1,$2)",[cup,JSON.stringify({[group]:1,[other]:1})]),/Organiser access/);
  } finally { await db.close(); }
});
