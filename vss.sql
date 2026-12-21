-- =====================================================================
-- vss.sql : contacts des responsables à joindre en cas de VSS
-- À lancer dans Supabase (SQL Editor) APRÈS admin.sql, avant le push de l'appli.
-- Peut être relancé sans risque : les contacts déjà enregistrés sont gardés.
-- Ne jamais écrire de vrais noms ou numéros ici : le dépôt est public.
-- Les contacts s'ajoutent dans l'appli (compte admin, menu à 3 tirets > Aide VSS).
-- =====================================================================

create table if not exists public.vss_contacts (
  id bigint generated always as identity primary key,
  nom text not null check (length(nom) between 1 and 60),
  role text not null default '' check (length(role) <= 80),
  telephone text not null check (telephone ~ '^\+?[0-9]{2,15}$'),
  actif boolean not null default true
);

-- Aucun accès direct à la table : tout passe par les fonctions ci-dessous
alter table public.vss_contacts enable row level security;
revoke all on public.vss_contacts from anon, authenticated;

-- 1. Lecture : un joueur connecté voit les contacts affichés, un admin les voit tous
create or replace function public.vss_liste() returns json
language plpgsql stable security definer set search_path = public as $$
declare v_admin boolean := public.est_admin();
begin
  if auth.uid() is null then raise exception 'non_connecte'; end if;
  return (select coalesce(json_agg(json_build_object(
            'id', c.id, 'nom', c.nom, 'role', c.role, 'telephone', c.telephone, 'actif', c.actif)
            order by c.actif desc, c.id), '[]'::json)
          from vss_contacts c where c.actif or v_admin);
end $$;

-- 2. Ajout (p_id vide) ou modification, réservés aux admins
create or replace function public.admin_vss_enregistrer(
  p_id bigint, p_nom text, p_role text, p_telephone text, p_actif boolean) returns bigint
language plpgsql security definer set search_path = public as $$
declare
  v_id bigint;
  v_tel text := regexp_replace(coalesce(p_telephone, ''), '[^0-9+]', '', 'g');   -- enlève espaces, points, tirets
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  if length(trim(coalesce(p_nom, ''))) = 0 then raise exception 'nom_obligatoire'; end if;
  if v_tel !~ '^\+?[0-9]{2,15}$' then raise exception 'telephone_invalide'; end if;
  if p_id is null then
    insert into vss_contacts (nom, role, telephone, actif)
      values (trim(p_nom), trim(coalesce(p_role, '')), v_tel, coalesce(p_actif, true))
      returning id into v_id;
  else
    update vss_contacts set nom = trim(p_nom), role = trim(coalesce(p_role, '')),
           telephone = v_tel, actif = coalesce(p_actif, true)
      where id = p_id returning id into v_id;
    if v_id is null then raise exception 'contact_inconnu'; end if;
  end if;
  return v_id;
end $$;

-- 3. Suppression, réservée aux admins
create or replace function public.admin_vss_supprimer(p_id bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  delete from vss_contacts where id = p_id;
end $$;

revoke execute on function public.vss_liste() from public, anon;
revoke execute on function public.admin_vss_enregistrer(bigint, text, text, text, boolean) from public, anon;
revoke execute on function public.admin_vss_supprimer(bigint) from public, anon;
grant execute on function public.vss_liste() to authenticated;
grant execute on function public.admin_vss_enregistrer(bigint, text, text, text, boolean) to authenticated;
grant execute on function public.admin_vss_supprimer(bigint) to authenticated;
