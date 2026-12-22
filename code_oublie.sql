-- =====================================================================
-- code_oublie.sql : un admin donne un nouveau code à un joueur qui a oublié le sien
-- À lancer dans Supabase (SQL Editor) APRÈS admin.sql et equipes.sql, avant le push de l'appli.
-- Peut être relancé sans risque.
--
-- L'ancien code est chiffré : personne ne peut le relire, on ne peut que le remplacer.
-- Le nouveau code est tiré au hasard ici, affiché une seule fois, jamais enregistré en clair.
-- =====================================================================

-- Journal : quel admin a changé le code de quel joueur, et quand (sans le code)
create table if not exists public.codes_changes (
  id bigint generated always as identity primary key,
  joueur_id uuid not null references public.profiles(id) on delete cascade,
  admin_id uuid references public.profiles(id) on delete set null,
  fait_le timestamptz not null default now()
);
-- Aucun accès depuis l'appli : à consulter dans Table Editor
alter table public.codes_changes enable row level security;
revoke all on public.codes_changes from anon, authenticated;

-- 1. Chercher un joueur par un morceau de pseudo (10 résultats maximum).
--    L'inscription et le dernier défi servent à vérifier que c'est bien la bonne personne.
create or replace function public.admin_chercher_joueur(p_recherche text) returns json
language plpgsql stable security definer set search_path = public as $$
declare v_texte text := lower(trim(coalesce(p_recherche, '')));
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  if length(v_texte) < 2 then raise exception 'recherche_trop_courte'; end if;
  return (
    select coalesce(json_agg(json_build_object(
             'id', j.id, 'pseudo', j.pseudo, 'is_admin', j.is_admin, 'equipe', j.equipe,
             'inscrit_le', j.created_at, 'dernier_defi', j.dernier_defi)
             order by j.exact desc, lower(j.pseudo)), '[]'::json)
    from (
      select p.id, p.pseudo, p.is_admin, p.created_at, e.nom as equipe,
             lower(p.pseudo) = v_texte as exact,
             (select d.titre from participations pa join defis d on d.id = pa.defi_id
               where pa.user_id = p.id and pa.validated_at is not null
               order by pa.validated_at desc limit 1) as dernier_defi
      from profiles p left join equipes e on e.id = p.equipe_id
      where position(v_texte in lower(p.pseudo)) > 0
      order by lower(p.pseudo) = v_texte desc, lower(p.pseudo)
      limit 10
    ) j);
end $$;

-- 2. Remplacer le code. Refusé pour un compte admin : sinon un admin pourrait prendre le compte d'un autre.
--    Admin qui a oublié son code : Table Editor > profiles > décocher is_admin, changer son code
--    dans l'appli avec un autre compte admin, puis recocher is_admin.
create or replace function public.admin_nouveau_code(p_joueur uuid) returns text
language plpgsql security definer set search_path = public as $$
declare
  v_admin boolean;
  v_code text;
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  select is_admin into v_admin from profiles where id = p_joueur for update;
  if not found then raise exception 'joueur_inconnu'; end if;
  if v_admin then raise exception 'compte_admin'; end if;

  -- 4 chiffres au hasard, de 0000 à 9999
  v_code := lpad((('x' || encode(extensions.gen_random_bytes(4), 'hex'))::bit(32)::bigint % 10000)::text, 4, '0');

  -- '-SanAndreas27' = la constante SUFFIXE de index.html : les deux doivent rester identiques
  update auth.users
     set encrypted_password = extensions.crypt(v_code || '-SanAndreas27', extensions.gen_salt('bf', 10)),
         updated_at = now()
   where id = p_joueur;
  if not found then raise exception 'joueur_inconnu'; end if;

  -- Déconnecte les téléphones encore connectés à ce compte (effectif en 1 h maximum)
  delete from auth.sessions where user_id = p_joueur;

  insert into codes_changes (joueur_id, admin_id) values (p_joueur, auth.uid());
  return v_code;
end $$;

revoke execute on function public.admin_chercher_joueur(text) from public, anon;
revoke execute on function public.admin_nouveau_code(uuid) from public, anon;
grant execute on function public.admin_chercher_joueur(text) to authenticated;
grant execute on function public.admin_nouveau_code(uuid) to authenticated;
