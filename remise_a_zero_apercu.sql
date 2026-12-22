-- =====================================================================
-- remise_a_zero_apercu.sql : montre ce que remise_a_zero.sql va effacer et garder
-- NE MODIFIE RIEN. À lancer autant de fois qu'on veut, et toujours juste avant remise_a_zero.sql.
--
-- Vérifier surtout la ligne « Comptes admin » : tous ces comptes seront GARDÉS, tous les autres EFFACÉS.
-- =====================================================================
select action, quoi, nombre, detail from (
  select 1 as ordre, 'GARDÉ' as action, 'Comptes admin' as quoi, count(*) as nombre,
         coalesce(string_agg(pseudo, ', ' order by lower(pseudo)), 'AUCUN : la remise à zéro refusera de se lancer') as detail
    from public.profiles where is_admin
  union all
  select 2, 'GARDÉ', 'Vrais défis et mosaïques', count(*), string_agg(titre || case when actif then '' else ' (désactivé)' end, ', ' order by id)
    from public.defis where titre not in ('Selfie avec le taureau', 'Le tour du campus', 'Quiz de la côte', 'Le défi ultime')
  union all
  select 3, 'GARDÉ', 'Articles du menu', count(*),
         string_agg(nom || ' (stock ' || coalesce(stock::text, 'illimité') || case when actif then '' else ', désactivé' end || ')', ', ' order by id)
    from public.menu_items
  union all
  select 4, 'GARDÉ', 'Articles de la boutique', count(*), string_agg(nom || ' ' || prix || ' pts', ', ' order by prix) from public.boutique_articles
  union all
  select 5, 'GARDÉ', 'Événements du programme', count(*), string_agg(titre || case when visible then '' else ' (masqué)' end, ', ' order by debut) from public.programme
  union all
  select 6, 'GARDÉ', 'Contacts VSS', count(*), count(*) filter (where actif) || ' affichés aux joueurs' from public.vss_contacts
  union all
  select 7, 'GARDÉ', 'Dates des quartiers', count(*), string_agg(territoire || ' ' || to_char(jour, 'DD/MM/YYYY'), ', ' order by jour) from public.guerre_jours
  union all
  select 10, 'EFFACÉ', 'Comptes joueurs', count(*), 'avec leurs scores, équipes et avatars' from public.profiles where not is_admin
  union all
  select 11, 'EFFACÉ', 'Défis de test', count(*), string_agg(titre, ', ' order by id)
    from public.defis where titre in ('Selfie avec le taureau', 'Le tour du campus', 'Quiz de la côte', 'Le défi ultime')
  union all
  select 12, 'EFFACÉ', 'Défis commencés ou réussis', count(*), 'joueurs et admins' from public.participations
  union all
  select 13, 'EFFACÉ', 'Résultats des mini-jeux', (select count(*) from public.jeux_points) + (select count(*) from public.wordle_essais), 'joueurs et admins'
  union all
  select 14, 'EFFACÉ', 'Commandes', count(*),
         count(*) filter (where statut in ('en_attente', 'en_preparation', 'prete')) || ' encore en cours ; adresses de livraison comprises' from public.commandes
  union all
  select 15, 'EFFACÉ', 'Achats de la boutique', count(*), 'joueurs et admins' from public.achats
  union all
  select 16, 'EFFACÉ', 'Annonces', count(*), string_agg(texte, ' | ' order by id) from public.annonces
  union all
  select 17, 'EFFACÉ', 'Résultats des quartiers', count(*), 'minimum de joueurs actifs remis à 10 (actuellement ' || (select min_actifs from public.guerre_reglages) || ')'
    from public.guerre_jours where fige
  union all
  select 18, 'EFFACÉ', 'Journal des codes oubliés', count(*), null from public.codes_changes
  union all
  select 19, 'EFFACÉ', 'Téléphones de joueurs abonnés aux notifications', count(*), 'ceux des admins sont gardés'
    from public.push_abonnements a join public.profiles p on p.id = a.user_id where not p.is_admin
) apercu order by ordre;
