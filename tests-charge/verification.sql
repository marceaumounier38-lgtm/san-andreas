-- À lancer dans san-andreas-test après les tests. Ne modifie rien.
-- Toutes les lignes doivent afficher « OK ».
select controle, erreurs, case when erreurs = 0 then 'OK' else 'PROBLÈME' end as resultat
from (
  select 'Scores exacts (aucun point compté deux fois)' as controle, count(*) as erreurs
  from public.profiles p
  where p.score <>
      coalesce((select sum(d.points) from public.participations x join public.defis d on d.id = x.defi_id
                where x.user_id = p.id and x.validated_at is not null), 0)
    + coalesce((select sum(j.points) from public.jeux_points j where j.user_id = p.id), 0)
  union all
  select 'Stock limité : stock restant + commandes = 50', count(*)
  from public.menu_items m
  where m.nom = 'Test stock limité'
    and m.stock + (select count(*) from public.commandes c where c.item_id = m.id and c.statut <> 'annulee') <> 50
  union all
  select 'Jamais plus de 2 commandes en cours par joueur', count(*) from (
    select user_id from public.commandes where statut in ('en_attente', 'en_preparation', 'prete')
    group by user_id having count(*) > 2) t
  union all
  select 'Chaque commande a un lieu de livraison', count(*)
  from public.commandes c left join public.livraisons l on l.commande_id = c.id where l.commande_id is null
) v;
