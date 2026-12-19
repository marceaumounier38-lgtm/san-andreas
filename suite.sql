-- =====================================================
-- San Andreas : mosaïques cachées, admins hors classement, score du jeu de tir
-- (SQL Editor > New query > coller > Run). À lancer APRÈS jeux.sql.
-- =====================================================

-- ---------- 1. MOSAÏQUES : difficulté 'mosaique' = 150 pts, invisible, un seul scan ----------
alter table public.defis drop constraint if exists defis_difficulte_check;
alter table public.defis add constraint defis_difficulte_check
  check (difficulte in ('facile','moyen','difficile','tres_difficile','mosaique'));

alter table public.defis drop column points;
alter table public.defis add column points integer generated always as (
  case difficulte
    when 'facile' then 10
    when 'moyen' then 25
    when 'difficile' then 50
    when 'mosaique' then 150
    else 100
  end) stored;
grant select (points) on public.defis to authenticated;

-- les joueurs ne voient plus les mosaïques dans la liste des défis
drop policy if exists "defis actifs lisibles" on public.defis;
create policy "defis actifs lisibles" on public.defis
  for select to authenticated using (actif and difficulte <> 'mosaique');

-- scan : une mosaïque se valide d'un seul scan (150 pts), les autres défis restent en 2 temps
create or replace function public.scanner_defi(p_token text) returns json
language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := auth.uid();
  v_defi public.defis%rowtype;
  v_part public.participations%rowtype;
  v_restant integer;
begin
  if v_user is null then
    raise exception 'non_connecte';
  end if;

  select * into v_defi from public.defis where qr_token = p_token and actif;
  if not found then
    return json_build_object('statut', 'inconnu');
  end if;

  select * into v_part from public.participations
    where user_id = v_user and defi_id = v_defi.id
    for update;

  if v_defi.difficulte = 'mosaique' then
    if found then
      return json_build_object('statut', 'deja_valide', 'titre', v_defi.titre);
    end if;
    insert into public.participations (user_id, defi_id, validated_at) values (v_user, v_defi.id, now());
    update public.profiles set score = score + v_defi.points where id = v_user;
    return json_build_object('statut', 'valide', 'titre', v_defi.titre, 'points', v_defi.points, 'mosaique', true);
  end if;

  if not found then
    insert into public.participations (user_id, defi_id) values (v_user, v_defi.id);
    return json_build_object('statut', 'commence', 'titre', v_defi.titre, 'points', v_defi.points);
  end if;

  if v_part.validated_at is not null then
    return json_build_object('statut', 'deja_valide', 'titre', v_defi.titre);
  end if;

  v_restant := v_defi.duree_min_secondes - extract(epoch from (now() - v_part.started_at))::int;
  if v_restant > 0 then
    return json_build_object('statut', 'trop_tot', 'titre', v_defi.titre, 'secondes_restantes', v_restant);
  end if;

  update public.participations set validated_at = now()
    where user_id = v_user and defi_id = v_defi.id;
  update public.profiles set score = score + v_defi.points where id = v_user;

  return json_build_object('statut', 'valide', 'titre', v_defi.titre, 'points', v_defi.points);
end $$;

-- compteur « mosaïques trouvées / total » (sans rien révéler d'autre)
create or replace function public.mosaiques_stats() returns json
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'non_connecte'; end if;
  return json_build_object(
    'trouvees', (select count(*) from public.participations p
                  join public.defis d on d.id = p.defi_id
                  where p.user_id = auth.uid() and d.difficulte = 'mosaique' and p.validated_at is not null),
    'total', (select count(*) from public.defis where difficulte = 'mosaique' and actif));
end $$;
revoke execute on function public.mosaiques_stats() from public, anon;
grant execute on function public.mosaiques_stats() to authenticated;

-- ---------- 2. LES ADMINS NE FIGURENT PAS AU CLASSEMENT ----------
create or replace view public.classement as
  select id, pseudo, score, rank() over (order by score desc) as rang
  from public.profiles
  where not is_admin;

-- le compteur « joueurs » de l'espace admin ne compte plus les admins
create or replace function public.admin_stats() returns json
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  return json_build_object(
    'joueurs',      (select count(*) from public.profiles where not is_admin),
    'defis_actifs', (select count(*) from public.defis where actif),
    'commences',    (select count(*) from public.participations),
    'valides',      (select count(*) from public.participations where validated_at is not null));
end $$;

-- ---------- 3. SCORE DU JEU DE TIR (San Invaders) ----------
-- Le jeu envoie son score ; la conversion en points (0 à 5) et le plafond se font ICI.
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
    when p_score >= 1500 then 5
    when p_score >= 1000 then 4
    when p_score >= 600  then 3
    when p_score >= 350  then 2
    when p_score >= 150  then 1
    else 0 end;
  v_gain := public.jeu_crediter(v_user, p_jeu, v_pts);
  select points into v_total from public.jeux_points
    where user_id = v_user and jeu = p_jeu and jour = public.jour_paris();
  return json_build_object('points_partie', v_pts, 'gain', v_gain, 'points_jour', coalesce(v_total, 0));
end $$;
revoke execute on function public.jeu_score(text, integer) from public, anon;
grant execute on function public.jeu_score(text, integer) to authenticated;