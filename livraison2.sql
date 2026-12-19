-- =====================================================================
-- livraison2.sql : correction de la file d'attente des admins
-- À lancer dans Supabase (SQL Editor) APRÈS livraison.sql. Peut être relancé.
--
-- Avant : on prenait les 300 premières commandes TOUS LIEUX confondus, puis on
-- triait par lieu. Un jour de gros rush, un lieu pouvait ne pas voir ses commandes.
-- Maintenant : on cherche directement les commandes du lieu de l'admin.
-- Les commandes en cours sans lieu restent montrées à tous les admins.
-- =====================================================================

create or replace function public.admin_file_livraison()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_lieu text;
  v_compteurs jsonb;
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  select lieu into v_lieu from admin_lieux where user_id = auth.uid();

  -- pas encore de lieu : on renvoie juste de quoi choisir
  if v_lieu is null then
    select jsonb_object_agg(x.lieu, jsonb_build_object(
      'commandes', (select count(*) from livraisons l join commandes c on c.id = l.commande_id
                    where l.lieu = x.lieu and c.statut in ('en_attente', 'en_preparation', 'prete')),
      'admins', (select count(*) from admin_lieux a join profiles p on p.id = a.user_id
                 where a.lieu = x.lieu and p.is_admin)))
    into v_compteurs
    from unnest(array['pinede', 'basse_meuh', 'exte']) as x(lieu);
    return jsonb_build_object('lieu', null, 'compteurs', v_compteurs, 'commandes', '[]'::jsonb);
  end if;

  return jsonb_build_object('lieu', v_lieu, 'commandes',
    -- en cours : les plus anciennes d'abord
    (select coalesce(jsonb_agg(to_jsonb(o) order by o.id), '[]'::jsonb) from (
      select c.id, p.pseudo, c.nom_item, c.prix, c.statut, c.created_at, c.updated_at, l.lieu, l.adresse
      from commandes c
      join profiles p on p.id = c.user_id
      left join livraisons l on l.commande_id = c.id
      where c.statut in ('en_attente', 'en_preparation', 'prete')
        and (l.lieu = v_lieu or l.commande_id is null)
      order by c.id limit 300) o)
    ||
    -- terminées depuis moins de 3 h : les plus récentes d'abord
    (select coalesce(jsonb_agg(to_jsonb(f) order by f.updated_at desc), '[]'::jsonb) from (
      select c.id, p.pseudo, c.nom_item, c.prix, c.statut, c.created_at, c.updated_at, l.lieu, l.adresse
      from commandes c
      join profiles p on p.id = c.user_id
      join livraisons l on l.commande_id = c.id
      where c.statut in ('servie', 'annulee') and l.lieu = v_lieu
        and c.updated_at > now() - interval '3 hours'
      order by c.updated_at desc limit 15) f));
end $$;

revoke execute on function public.admin_file_livraison() from public, anon;
grant execute on function public.admin_file_livraison() to authenticated;
