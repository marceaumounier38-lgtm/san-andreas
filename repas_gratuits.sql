-- =====================================================================
-- repas_gratuits.sql : tous les articles du menu (repas) sont gratuits
-- À lancer dans Supabase (SQL Editor) APRÈS menu.sql. Peut être relancé sans risque.
-- (Si menu.sql est relancé un jour, relancer ce script ensuite.)
-- La boutique de l'avatar n'est pas concernée. Les commandes déjà passées ne changent pas.
-- =====================================================================

-- 1. Les articles existants passent à 0, et la base refuse désormais tout autre prix
update public.menu_items set prix = 0 where prix <> 0;
alter table public.menu_items drop constraint if exists menu_items_gratuit;
alter table public.menu_items add constraint menu_items_gratuit check (prix = 0);

-- 2. Même fonction que dans menu.sql, mais le prix envoyé est ignoré : toujours 0
create or replace function public.admin_menu_enregistrer(
  p_id bigint, p_nom text, p_description text, p_categorie text,
  p_prix integer, p_score_min integer, p_stock integer, p_actif boolean) returns bigint
language plpgsql security definer set search_path = public as $$
declare v_id bigint;
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  if p_nom is null or length(trim(p_nom)) = 0 then raise exception 'nom_obligatoire'; end if;
  if p_id is null then
    insert into public.menu_items (nom, description, categorie, prix, score_min, stock, actif)
      values (trim(p_nom), coalesce(trim(p_description), ''), p_categorie,
              0, coalesce(p_score_min, 0), p_stock, coalesce(p_actif, true))
      returning id into v_id;
  else
    update public.menu_items set nom = trim(p_nom), description = coalesce(trim(p_description), ''),
           categorie = p_categorie, prix = 0, score_min = coalesce(p_score_min, 0),
           stock = p_stock, actif = coalesce(p_actif, true)
    where id = p_id returning id into v_id;
    if v_id is null then raise exception 'article_inconnu'; end if;
  end if;
  return v_id;
end $$;

revoke execute on function public.admin_menu_enregistrer(bigint, text, text, text, integer, integer, integer, boolean) from public, anon;
grant execute on function public.admin_menu_enregistrer(bigint, text, text, text, integer, integer, integer, boolean) to authenticated;
