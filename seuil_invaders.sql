-- San Invaders : nouveaux seuils (350 = 1 pt, 600 = 2, 1000 = 3, 1500 = 4, 2000 = 5)
-- SQL Editor > New query > coller > Run. Peut être relancé sans risque.

create or replace function public.jeu_score(p_jeu text, p_score integer) returns json
language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := auth.uid();
  v_pts integer;
  v_gain integer;
  v_total integer;
begin
  if v_user is null then raise exception 'non_connecte'; end if;
  if p_jeu <> 'invaders' then raise exception 'jeu_inconnu'; end if;
  v_pts := case
    when p_score >= 2000 then 5
    when p_score >= 1500 then 4
    when p_score >= 1000 then 3
    when p_score >= 600  then 2
    when p_score >= 350  then 1
    else 0 end;
  v_gain := public.jeu_crediter(v_user, p_jeu, v_pts);
  select points into v_total from public.jeux_points
    where user_id = v_user and jeu = p_jeu and jour = public.jour_paris();
  return json_build_object('points_partie', v_pts, 'gain', v_gain, 'points_jour', coalesce(v_total, 0));
end $$;
revoke execute on function public.jeu_score(text, integer) from public, anon;
grant execute on function public.jeu_score(text, integer) to authenticated;