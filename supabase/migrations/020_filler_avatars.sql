-- Match PlayerProfile.filler_appearance for already cached rosters.
-- RPCs from 019 project the new IDs into the old ranges for older clients.
begin;
set local lock_timeout = '5s';
do $$
declare
  target_schema text;
begin
  foreach target_schema in array array['leaderboard_private', 'leaderboard_dev_private'] loop
    execute format('alter table %I.fillers
      drop constraint fillers_character_id_check,
      add constraint fillers_character_id_check check (character_id between 1 and 6),
      drop constraint fillers_frame_id_check,
      add constraint fillers_frame_id_check check (frame_id between 1 and 6)', target_schema);
    execute format($sql$
      with slots as (
        select pool, slot, 'filler:' || pool || ':' || lpad(slot::text, 3, '0') as id
        from %1$I.fillers
      ), portraits as (
        select pool, slot,
          1 + (('x' || left(md5(id), 8))::bit(32)::bigint %% 6) as cat,
          1 + (('x' || left(md5('frame:' || id), 8))::bit(32)::bigint %% 6) as frame
        from slots
      )
      update %1$I.fillers f set character_id = p.cat, frame_id = p.frame
      from portraits p where f.pool = p.pool and f.slot = p.slot
        and (f.character_id, f.frame_id) is distinct from (p.cat, p.frame)
    $sql$, target_schema);
  end loop;
end;
$$;
commit;
