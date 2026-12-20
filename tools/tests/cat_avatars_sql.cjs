const { PGlite } = require('@electric-sql/pglite');
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const root = path.resolve(__dirname, '../..');
const read = file => fs.readFileSync(path.join(root, file), 'utf8');
const migration = read('supabase/migrations/019_cat_avatars.sql');
const fillers = read('supabase/migrations/020_filler_avatars.sql');
const appearance = id => 1 + createHash('md5').update(id).digest().readUInt32BE() % 6;
const user = '00000000-0000-0000-0000-000000000001';
(async () => {
  const db = new PGlite();
  await db.exec(`create role anon; create role authenticated; create role service_role;
    create schema auth; create table auth.users(id uuid primary key);
    create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
    grant usage on schema auth to authenticated; grant execute on function auth.uid() to authenticated;`);
  for (const name of fs.readdirSync(path.join(root, 'supabase/migrations')).filter(n => /^\d{3}_/.test(n) && +n.slice(0, 3) <= 18).sort())
    await db.exec(read('supabase/migrations/' + name));
  await db.query('insert into auth.users values ($1)', [user]);
  await db.exec(migration);
  await db.exec(migration);
  await db.exec(fillers);
  await db.exec(fillers);
  const defaultCat = read('supabase/migrations/021_default_cat.sql');
  await db.exec(defaultCat);
  await db.exec(defaultCat);
  await db.query("select set_config('request.jwt.claim.sub',$1,false)", [user]);
  for (const suffix of ['', '_dev']) {
    const schema = 'leaderboard' + suffix + '_private';
    const call = (id, frame = id) => db.query("select public.leaderboard_sync" + suffix + "(90,true,'en',false,'Whiskers',$1,$2) as r", [id, frame]);
    await db.exec('set role authenticated');
    await assert.rejects(db.query('select * from ' + schema + '.profiles'));
    const withoutProfile = (await db.query("select public.leaderboard_sync" + suffix + "(90,true) as r")).rows[0].r;
    assert.equal(withoutProfile.me.avatar_id, 1);
    assert.equal(withoutProfile.top[0].avatar_id, 1);
    for (const language of ['en', 'ru']) {
      const result = await db.query("select public.leaderboard_sync" + suffix + "(null,true,$1,true) as r", [language]);
      const rows = result.rows[0].r.fillers;
      assert.equal(rows.length, 100);
      for (const row of rows) {
        assert.equal(row.avatar_id, appearance(row.player_id));
        assert.equal(row.avatar_frame_id, appearance('frame:' + row.player_id));
        assert.equal(row.character_id, Math.min(row.avatar_id, 2));
        assert.equal(row.frame_id, row.avatar_frame_id === 6 ? 4 : row.avatar_frame_id);
      }
      for (const field of ['avatar_id', 'avatar_frame_id'])
        assert.equal(new Set(rows.map(row => row[field])).size, 6);
    }
    for (let id = 1; id <= 6; id++) {
      const result = (await call(id)).rows[0].r;
      for (const row of [result.me, result.top[0]]) {
        assert.equal(row.avatar_id, id);
        assert.equal(row.avatar_frame_id, id);
        assert.equal(row.frame_id, id === 6 ? 4 : id);
        assert.equal(row.character_id, Math.min(id, 2));
      }
    }
    for (const id of [0,7]) {
      await assert.rejects(call(id, 1));
      await assert.rejects(call(1, id));
    }
    await db.exec('set role anon');
    await assert.rejects(call(1));
    await db.exec('reset role');
  }
  await db.close();
  console.log('PASS cat avatars, RU/EN fillers, dev/prod, limits, permissions, legacy IDs');
})().catch(e => { console.error(e.message); process.exitCode = 1; });
