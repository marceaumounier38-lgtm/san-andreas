-- =====================================================================
-- liste.sql : membres de la liste, et responsable de livraison à appeler pour chaque lieu
-- À lancer dans Supabase (SQL Editor) APRÈS admin.sql et livraison.sql, avant le push de l'appli.
-- Relançable sans perte : les membres déjà saisis sont gardés.
-- Ne jamais écrire de vrais noms ou numéros ici : le dépôt est public.
-- Les membres s'ajoutent dans l'appli (compte admin, menu à 3 tirets > La liste).
-- =====================================================================

create table if not exists public.membres (
  id bigint generated always as identity primary key,
  nom text not null check (length(nom) between 1 and 60),
  role text not null default '' check (length(role) <= 80),
  telephone text check (telephone ~ '^\+?[0-9]{9,15}$'),     -- facultatif, jamais montré dans la liste
  visible boolean not null default true
);

-- Un seul responsable à la fois par lieu
create table if not exists public.responsables (
  lieu text primary key check (lieu in ('pinede', 'basse_meuh', 'exte')),
  membre_id bigint not null references public.membres(id) on delete cascade
);

-- Aucun accès direct aux tables : tout passe par les fonctions ci-dessous
alter table public.membres enable row level security;
alter table public.responsables enable row level security;
revoke all on public.membres, public.responsables from anon, authenticated;

-- 1. La liste : un joueur reçoit les noms et les rôles. Seuls les admins reçoivent les numéros.
create or replace function public.liste_membres() returns json
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'non_connecte'; end if;
  if public.est_admin() then
    return json_build_object(
      'membres', (select coalesce(json_agg(json_build_object('id', m.id, 'nom', m.nom, 'role', m.role,
                    'telephone', m.telephone, 'visible', m.visible) order by m.id), '[]'::json) from membres m),
      'responsables', (select coalesce(json_object_agg(r.lieu, r.membre_id), '{}'::json) from responsables r));
  end if;
  return json_build_object('membres',
    (select coalesce(json_agg(json_build_object('id', m.id, 'nom', m.nom, 'role', m.role) order by m.id), '[]'::json)
     from membres m where m.visible));
end $$;

-- 2. Responsables à appeler : seulement pour les lieux où le joueur a une commande en cours
create or replace function public.mes_responsables() returns json
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'non_connecte'; end if;
  return (select coalesce(json_object_agg(r.lieu, json_build_object('nom', m.nom, 'telephone', m.telephone)), '{}'::json)
          from responsables r join membres m on m.id = r.membre_id
          where m.telephone is not null and exists (
            select 1 from livraisons l join commandes c on c.id = l.commande_id
            where l.lieu = r.lieu and c.user_id = auth.uid()
              and c.statut in ('en_attente', 'en_preparation', 'prete')));
end $$;

-- 3. Ajouter (p_id vide) ou modifier un membre, réservé aux admins
create or replace function public.admin_membre_enregistrer(
  p_id bigint, p_nom text, p_role text, p_telephone text, p_visible boolean) returns bigint
language plpgsql security definer set search_path = public as $$
declare
  v_id bigint;
  v_tel text := nullif(regexp_replace(coalesce(p_telephone, ''), '[^0-9+]', '', 'g'), '');
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  if length(trim(coalesce(p_nom, ''))) = 0 then raise exception 'nom_obligatoire'; end if;
  if v_tel !~ '^\+?[0-9]{9,15}$' then raise exception 'telephone_invalide'; end if;
  if p_id is null then
    insert into membres (nom, role, telephone, visible)
      values (trim(p_nom), trim(coalesce(p_role, '')), v_tel, coalesce(p_visible, true)) returning id into v_id;
  else
    update membres set nom = trim(p_nom), role = trim(coalesce(p_role, '')), telephone = v_tel, visible = coalesce(p_visible, true)
      where id = p_id returning id into v_id;
    if v_id is null then raise exception 'membre_inconnu'; end if;
    if v_tel is null then delete from responsables where membre_id = v_id; end if;   -- sans numéro, on ne peut pas être responsable
  end if;
  return v_id;
end $$;

create or replace function public.admin_membre_supprimer(p_id bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  delete from membres where id = p_id;
end $$;

-- 4. Choisir le responsable d'un lieu (p_membre vide = personne)
create or replace function public.admin_responsable(p_lieu text, p_membre bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  if p_membre is null then delete from responsables where lieu = p_lieu; return; end if;
  if not exists (select 1 from membres where id = p_membre and telephone is not null) then raise exception 'numero_manquant'; end if;
  insert into responsables (lieu, membre_id) values (p_lieu, p_membre)
    on conflict (lieu) do update set membre_id = excluded.membre_id;
end $$;

revoke execute on function public.liste_membres() from public, anon;
revoke execute on function public.mes_responsables() from public, anon;
revoke execute on function public.admin_membre_enregistrer(bigint, text, text, text, boolean) from public, anon;
revoke execute on function public.admin_membre_supprimer(bigint) from public, anon;
revoke execute on function public.admin_responsable(text, bigint) from public, anon;
grant execute on function public.liste_membres() to authenticated;
grant execute on function public.mes_responsables() to authenticated;
grant execute on function public.admin_membre_enregistrer(bigint, text, text, text, boolean) to authenticated;
grant execute on function public.admin_membre_supprimer(bigint) to authenticated;
grant execute on function public.admin_responsable(text, bigint) to authenticated;
