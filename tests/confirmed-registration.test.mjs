import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';

test('confirming adds and links the next pair once, preserves explicit links and rejects unauthorised changes', async()=>{
 const db=new PGlite();
 const cup='11111111-1111-1111-1111-111111111111', reg='22222222-2222-2222-2222-222222222222';
 try {
  await db.exec(await readFile(new URL('./fixtures/player-history-schema.sql',import.meta.url),'utf8'));
  await db.exec(`create or replace function public.is_tournament_admin(p_tournament_id uuid) returns boolean language sql as $$select true$$;
   select set_config('request.jwt.claim.sub','33333333-3333-3333-3333-333333333333',false);
   insert into tournaments(id,slug,name,participant_count,playoff_participant_count) values('${cup}','test','Test',2,2);
   insert into pairs(tournament_id,name,player_one,player_two,seed) values('${cup}','Existing','One','Two',1),('${cup}','Existing 2','Three','Four',2);
   insert into tournament_registrations(id,tournament_id,player_one_first_name,player_one_last_name,player_one_email,player_one_phone,player_one_level,player_two_first_name,player_two_last_name,player_two_level)
   values('${reg}','${cup}','First','Player','test@example.invalid','123456789','advanced','Second','Player','intermediate');`);
  await db.exec(await readFile(new URL('../supabase/migrations/20261030120000_player_match_history.sql',import.meta.url),'utf8'));
  await db.exec(await readFile(new URL('../supabase/migrations/20261201100000_confirmed_registration_participant.sql',import.meta.url),'utf8'));
  const confirm=()=>db.query('update tournament_registrations set status=$1 where id=$2',['confirmed',reg]);
  await confirm(); await confirm();
  assert.equal((await db.query('select count(*)::int n from pairs')).rows[0].n,3);
  assert.equal((await db.query('select participant_count from tournaments')).rows[0].participant_count,3);
  const linked=(await db.query('select p.* from pairs p join player_private.registration_pair_links l on l.pair_id=p.id')).rows[0];
  assert.equal(linked.seed,3); assert.equal(linked.player_one,'First Player');assert.equal(linked.player_two,'Second Player');
  await db.query("update tournament_registrations set status='reviewing' where id=$1",[reg]);await confirm();
  assert.equal((await db.query('select count(*)::int n from pairs')).rows[0].n,3);
  await db.exec('create or replace function public.is_tournament_admin(p_tournament_id uuid) returns boolean language sql as $$select false$$');
  await assert.rejects(confirm(),/Organiser access/);
 } finally {await db.close();}
});
