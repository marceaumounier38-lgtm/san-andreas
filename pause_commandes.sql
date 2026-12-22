-- =====================================================================
-- pause_commandes.sql : un admin ouvre ou ferme les commandes d'un seul coup
-- À lancer dans Supabase (SQL Editor) APRÈS menu.sql et admin.sql, avant le push de l'appli.
-- Peut être relancé sans risque : l'état en cours (ouvert ou fermé) est gardé.
--
-- Le blocage est posé sur la table des commandes (déclencheur) : il s'applique à tout le monde,
-- quelle que soit la fonction utilisée, et reste en place si menu.sql ou livraison*.sql sont relancés.
-- Les commandes déjà passées continuent normalement.
-- =====================================================================

-- Une seule ligne, toujours la même (id = true)
create table if not exists public.etat_cuisine (
  id boolean primary key default true check (id),
  ouvertes boolean not null default true,
  message text not null default '' check (length(message) <= 120)
);
insert into public.etat_cuisine (id) values (true) on conflict (id) do nothing;

alter table public.etat_cuisine enable row level security;
revoke all on public.etat_cuisine from anon, authenticated;

-- 1. Lecture par les joueurs connectés
create or replace function public.etat_commandes() returns json
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'non_connecte'; end if;
  return (select json_build_object('ouvertes', ouvertes, 'message', message) from etat_cuisine);
end $$;

-- 2. Ouvrir ou fermer, réservé aux admins
create or replace function public.admin_etat_commandes(p_ouvertes boolean, p_message text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  update etat_cuisine set ouvertes = p_ouvertes,
         message = case when p_ouvertes then '' else trim(coalesce(p_message, '')) end
   where id;
end $$;

-- 3. Le verrou : aucune nouvelle commande quand c'est fermé.
--    L'erreur annule toute l'opération, donc le stock n'est pas consommé.
create or replace function public.bloquer_si_ferme() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not (select ouvertes from etat_cuisine) then raise exception 'commandes_fermees'; end if;
  return new;
end $$;

drop trigger if exists commandes_fermees on public.commandes;
create trigger commandes_fermees before insert on public.commandes
  for each row execute function public.bloquer_si_ferme();

revoke execute on function public.etat_commandes() from public, anon;
revoke execute on function public.admin_etat_commandes(boolean, text) from public, anon;
revoke execute on function public.bloquer_si_ferme() from public, anon, authenticated;
grant execute on function public.etat_commandes() to authenticated;
grant execute on function public.admin_etat_commandes(boolean, text) to authenticated;
