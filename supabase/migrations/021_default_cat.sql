-- Only change missing-profile fallbacks from 019. Keep saved IDs, grants and RLS.
begin;
do $$
declare
  rpc regprocedure;
  definition text;
  old_default constant text := 'coalesce(profile.character_id, 6)';
  new_default constant text := 'coalesce(profile.character_id, 1)';
begin
  foreach rpc in array array[
    'public.leaderboard_sync(bigint,boolean,text,boolean,text,integer,integer)'::regprocedure,
    'public.leaderboard_sync_dev(bigint,boolean,text,boolean,text,integer,integer)'::regprocedure,
    'public.tournament_profiles(text)'::regprocedure,
    'public.tournament_profiles_dev(text)'::regprocedure
  ] loop
    definition := replace(pg_get_functiondef(rpc), old_default, new_default);
    if array_length(string_to_array(definition, new_default), 1) <> 3 then
      raise exception 'Expected two avatar fallbacks in %', rpc;
    end if;
    execute definition;
  end loop;
end;
$$;
commit;
