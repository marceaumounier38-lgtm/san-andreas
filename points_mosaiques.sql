-- =====================================================================
-- points_mosaiques.sql : chaque mosaïque a ses propres points (avant : 150 pour toutes)
-- À lancer dans Supabase (SQL Editor) APRÈS admin.sql et suite.sql, AVANT le push de l'appli.
-- Peut être relancé sans risque : les points déjà réglés sont gardés.
-- À relancer si admin.sql ou suite.sql est relancé.
--
-- Barème : petite mosaïque = 50 points, grande = 15. Réglable mosaïque par mosaïque dans l'espace admin.
-- Les mosaïques déjà créées passent à 50 : corriger les grandes dans l'appli.
-- Les points déjà gagnés par les joueurs ne changent pas.
-- =====================================================================
begin;

-- 1. Les points choisis par l'admin (utilisés seulement si le défi est une mosaïque).
--    Les joueurs n'ont pas le droit de lire cette colonne.
alter table public.defis add column if not exists points_mosaique integer not null default 50
  check (points_mosaique between 1 and 500);

-- 2. La colonne « points » est calculée par la base : barème fixe pour les défis, réglage ci-dessus pour les mosaïques.
--    scanner_defi (suite.sql) lit cette colonne : le téléphone du joueur n'envoie jamais de points.
alter table public.defis drop column if exists points;
alter table public.defis add column points integer generated always as (
  case difficulte
    when 'facile' then 10
    when 'moyen' then 25
    when 'difficile' then 50
    when 'mosaique' then points_mosaique
    else 100
  end) stored;
grant select (points) on public.defis to authenticated;

-- 3. Créer ou modifier un défi, avec les points de la mosaïque en plus.
--    p_points vide = on ne change rien (ou 50 à la création) : l'ancienne version de l'appli continue de marcher.
drop function if exists public.admin_enregistrer_defi(bigint, text, text, text, integer, boolean);
create or replace function public.admin_enregistrer_defi(
  p_id bigint, p_titre text, p_description text, p_difficulte text, p_duree integer, p_actif boolean,
  p_points integer default null)
returns bigint
language plpgsql security definer set search_path = public as $$
declare v_id bigint;
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  if p_difficulte = 'mosaique' and p_points not between 1 and 500 then raise exception 'points_invalides'; end if;
  if p_difficulte is distinct from 'mosaique' then p_points := null; end if;
  if p_id is null then
    insert into public.defis (titre, description, difficulte, duree_min_secondes, actif, points_mosaique)
    values (p_titre, nullif(p_description, ''), p_difficulte,
            greatest(coalesce(p_duree, 0), 0), coalesce(p_actif, true), coalesce(p_points, 50))
    returning public.defis.id into v_id;
  else
    update public.defis
       set titre = p_titre, description = nullif(p_description, ''), difficulte = p_difficulte,
           duree_min_secondes = greatest(coalesce(p_duree, 0), 0), actif = coalesce(p_actif, true),
           points_mosaique = coalesce(p_points, points_mosaique)
     where public.defis.id = p_id
    returning public.defis.id into v_id;
  end if;
  return v_id;
end $$;
revoke execute on function public.admin_enregistrer_defi(bigint, text, text, text, integer, boolean, integer) from public, anon;
grant execute on function public.admin_enregistrer_defi(bigint, text, text, text, integer, boolean, integer) to authenticated;

-- 4. Compteur « trouvées / total », avec le minimum et le maximum de points pour la carte « Invaders cachés »
create or replace function public.mosaiques_stats() returns json
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'non_connecte'; end if;
  return json_build_object(
    'trouvees', (select count(*) from public.participations p
                  join public.defis d on d.id = p.defi_id
                  where p.user_id = auth.uid() and d.difficulte = 'mosaique' and p.validated_at is not null),
    'total', (select count(*) from public.defis where difficulte = 'mosaique' and actif),
    'points_min', (select min(points) from public.defis where difficulte = 'mosaique' and actif),
    'points_max', (select max(points) from public.defis where difficulte = 'mosaique' and actif));
end $$;
revoke execute on function public.mosaiques_stats() from public, anon;
grant execute on function public.mosaiques_stats() to authenticated;

commit;

notify pgrst, 'reload schema';   -- l'appli voit tout de suite la nouvelle version des fonctions

-- Vérification : la liste des mosaïques et leurs points
select id, titre, points, actif from public.defis where difficulte = 'mosaique' order by points desc, titre;
