-- =====================================================================
-- remise_a_zero.sql : efface toutes les données de test, juste avant l'ouverture de la campagne
--
--   !!! DÉFINITIF : rien de ce qui est effacé ne peut être récupéré avec ce script !!!
--   Uniquement après remise_a_zero_apercu.sql, une fois son résultat vérifié.
--
-- EFFACÉ : comptes joueurs, scores, participations, mini-jeux, commandes et adresses, achats, annonces,
--          résultats des quartiers, journal des codes, les 4 défis de test de defis.sql.
--          Les téléphones abonnés aux notifications partent avec les comptes joueurs ; ceux des admins restent.
-- GARDÉ  : comptes admin (score remis à 0, avatar gardé sans les articles achetés), vrais défis et leurs QR codes,
--          menu, boutique, programme, contacts VSS, dates des quartiers, mots du Wordle.
-- Le stock du menu n'est PAS remis à neuf : le vérifier ensuite dans l'appli.
--
-- Tout ou rien : à la moindre erreur, rien n'est effacé.
-- =====================================================================
do $$
declare
  -- >>> Pour lancer vraiment : remplacer NON par EFFACER (ne pas enregistrer ce changement dans le dépôt) <<<
  c_confirmation constant text := 'NON';
  -- Sécurité : après cette heure (Paris), le script refuse, pour ne jamais effacer la vraie campagne
  c_limite constant timestamp := '2027-01-27 08:00';
begin
  if c_confirmation <> 'EFFACER' then
    raise exception 'Rien n''a été effacé : remplace NON par EFFACER dans le script pour confirmer.';
  end if;
  if now() at time zone 'Europe/Paris' >= c_limite then
    raise exception 'Rien n''a été effacé : la campagne a commencé (limite : %).', c_limite;
  end if;
  if not exists (select 1 from public.profiles where is_admin) then
    raise exception 'Rien n''a été effacé : aucun compte admin, tout le monde serait supprimé.';
  end if;

  -- personne ne peut jouer ni commander pendant l'effacement
  lock table public.profiles, public.participations, public.jeux_points, public.commandes in exclusive mode;

  delete from public.guerre_resultats where true;
  update public.guerre_jours set fige = false, equipe_id = null where true;
  update public.guerre_reglages set min_actifs = 10 where true;

  delete from public.commandes where true;            -- efface aussi les adresses (livraisons)
  alter table public.commandes alter column id restart with 1;      -- la première vraie commande sera la n° 1
  delete from public.achats where true;
  delete from public.participations where true;
  delete from public.jeux_points where true;
  delete from public.wordle_essais where true;
  delete from public.annonces where true;
  delete from public.codes_changes where true;
  delete from public.admin_lieux where true;          -- chaque admin rechoisira son lieu de travail
  delete from public.defis where titre in ('Selfie avec le taureau', 'Le tour du campus', 'Quiz de la côte', 'Le défi ultime');

  -- comptes joueurs : supprimer le compte de connexion efface aussi le profil
  delete from auth.users u using public.profiles p where p.id = u.id and not p.is_admin;

  update public.profiles
     set score = 0, avatar = avatar - array['lunettes', 'chapeau', 'haut', 'pantalon', 'chaussures']
   where is_admin;

  if exists (select 1 from public.profiles where not is_admin) then
    raise exception 'Rien n''a été effacé : certains comptes joueurs résistent.';
  end if;
end $$;

-- Bilan : tout doit être à 0, sauf les deux dernières lignes
select 'Comptes joueurs' as quoi, count(*) as reste from public.profiles where not is_admin
union all select 'Participations', count(*) from public.participations
union all select 'Mini-jeux', (select count(*) from public.jeux_points) + (select count(*) from public.wordle_essais)
union all select 'Commandes et adresses', (select count(*) from public.commandes) + (select count(*) from public.livraisons)
union all select 'Achats', count(*) from public.achats
union all select 'Téléphones de joueurs abonnés', count(*) from public.push_abonnements a join public.profiles p on p.id = a.user_id where not p.is_admin
union all select 'Quartiers déjà gagnés', count(*) from public.guerre_jours where fige
union all select 'Comptes admin gardés', count(*) from public.profiles where is_admin
union all select 'Défis gardés', count(*) from public.defis;
