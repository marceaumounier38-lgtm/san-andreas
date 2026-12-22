-- =====================================================================
-- infos.sql : annonces de l'accueil et programme de la semaine
-- À lancer dans Supabase (SQL Editor) APRÈS admin.sql, avant le push de l'appli.
-- Peut être relancé sans risque : annonces et événements déjà enregistrés sont gardés.
-- Les vrais événements se saisissent dans l'appli (compte admin), jamais ici : le dépôt est public.
-- =====================================================================

create table if not exists public.annonces (
  id bigint generated always as identity primary key,
  texte text not null check (length(texte) between 1 and 200),
  creee_le timestamptz not null default now(),
  fin timestamptz                      -- vide = affichée jusqu'à ce qu'un admin la supprime
);

create table if not exists public.programme (
  id bigint generated always as identity primary key,
  titre text not null check (length(titre) between 1 and 80),
  lieu text not null default '' check (length(lieu) <= 80),
  description text not null default '' check (length(description) <= 300),
  debut timestamptz not null,
  fin timestamptz check (fin > debut), -- facultative
  visible boolean not null default false
);

-- Aucun accès direct aux tables : tout passe par les fonctions ci-dessous
alter table public.annonces enable row level security;
alter table public.programme enable row level security;
revoke all on public.annonces, public.programme from anon, authenticated;

-- 1. Lecture : annonces en cours + programme. Seuls les admins reçoivent les événements masqués.
create or replace function public.infos() returns json
language plpgsql stable security definer set search_path = public as $$
declare v_admin boolean := public.est_admin();
begin
  if auth.uid() is null then raise exception 'non_connecte'; end if;
  return json_build_object(
    'annonces', (select coalesce(json_agg(json_build_object(
                   'id', a.id, 'texte', a.texte, 'fin', a.fin) order by a.id desc), '[]'::json)
                 from annonces a where a.fin is null or a.fin > now()),
    'programme', (select coalesce(json_agg(json_build_object(
                   'id', p.id, 'titre', p.titre, 'lieu', p.lieu, 'description', p.description,
                   'debut', p.debut, 'fin', p.fin, 'visible', p.visible) order by p.debut, p.id), '[]'::json)
                 from programme p where p.visible or v_admin));
end $$;

-- 2. Publier une annonce (p_heures vide = sans limite de durée)
create or replace function public.admin_annonce_publier(p_texte text, p_heures integer) returns bigint
language plpgsql security definer set search_path = public as $$
declare v_id bigint;
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  if p_heures is not null and p_heures not between 1 and 168 then raise exception 'duree_invalide'; end if;
  insert into annonces (texte, fin)
    values (trim(coalesce(p_texte, '')), now() + make_interval(hours => p_heures))
    returning id into v_id;
  return v_id;
end $$;

create or replace function public.admin_annonce_supprimer(p_id bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  delete from annonces where id = p_id;
end $$;

-- 3. Ajouter (p_id vide) ou modifier un événement. Les heures reçues sont celles de Paris.
create or replace function public.admin_programme_enregistrer(
  p_id bigint, p_titre text, p_lieu text, p_description text,
  p_debut timestamp, p_fin timestamp, p_visible boolean) returns bigint
language plpgsql security definer set search_path = public as $$
declare
  v_id bigint;
  v_debut timestamptz := p_debut at time zone 'Europe/Paris';
  v_fin timestamptz := p_fin at time zone 'Europe/Paris';
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  if p_id is null then
    insert into programme (titre, lieu, description, debut, fin, visible)
      values (trim(p_titre), trim(coalesce(p_lieu, '')), trim(coalesce(p_description, '')),
              v_debut, v_fin, coalesce(p_visible, false))
      returning id into v_id;
  else
    update programme set titre = trim(p_titre), lieu = trim(coalesce(p_lieu, '')),
           description = trim(coalesce(p_description, '')), debut = v_debut, fin = v_fin,
           visible = coalesce(p_visible, false)
      where id = p_id returning id into v_id;
    if v_id is null then raise exception 'evenement_inconnu'; end if;
  end if;
  return v_id;
end $$;

create or replace function public.admin_programme_supprimer(p_id bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  delete from programme where id = p_id;
end $$;

revoke execute on function public.infos() from public, anon;
revoke execute on function public.admin_annonce_publier(text, integer) from public, anon;
revoke execute on function public.admin_annonce_supprimer(bigint) from public, anon;
revoke execute on function public.admin_programme_enregistrer(bigint, text, text, text, timestamp, timestamp, boolean) from public, anon;
revoke execute on function public.admin_programme_supprimer(bigint) from public, anon;
grant execute on function public.infos() to authenticated;
grant execute on function public.admin_annonce_publier(text, integer) to authenticated;
grant execute on function public.admin_annonce_supprimer(bigint) to authenticated;
grant execute on function public.admin_programme_enregistrer(bigint, text, text, text, timestamp, timestamp, boolean) to authenticated;
grant execute on function public.admin_programme_supprimer(bigint) to authenticated;
