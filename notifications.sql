-- =====================================================================
-- notifications.sql : notifications push des annonces
-- À lancer dans Supabase (SQL Editor) APRÈS infos.sql. Relançable sans perte.
-- N'ajoute que deux tables et des fonctions : l'appli déjà en ligne ne change pas.
-- L'envoi est fait par l'Edge Function « notifier » (supabase/functions/notifier/index.ts).
-- =====================================================================

-- Un téléphone abonné = une ligne. « endpoint » est son adresse chez Apple, Google, Mozilla ou Microsoft.
create table if not exists public.push_abonnements (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,   -- compte supprimé = abonnement supprimé
  endpoint text not null unique,
  p256dh text not null,
  auth text not null,
  cree_le timestamptz not null default now()
);
create index if not exists push_abonnements_user on public.push_abonnements (user_id);

-- Où en est l'envoi de chaque annonce : permet de reprendre après une coupure sans rien envoyer en double
create table if not exists public.push_envois (
  annonce_id bigint primary key references public.annonces(id) on delete cascade,
  dernier_id bigint not null default 0,        -- dernier téléphone traité
  envoyes integer not null default 0,
  termine boolean not null default false
);

-- Aucun accès direct aux tables : tout passe par les fonctions ci-dessous
alter table public.push_abonnements enable row level security;
alter table public.push_envois enable row level security;
revoke all on public.push_abonnements, public.push_envois from anon, authenticated;

-- 1. Joueur : enregistrer ou retirer son téléphone
create or replace function public.push_abonner(p_endpoint text, p_p256dh text, p_auth text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'non_connecte'; end if;
  -- seuls les vrais services de notification sont acceptés : on n'enverra jamais rien à une autre adresse
  if length(p_endpoint) > 1000 or p_endpoint !~
     '^https://(fcm\.googleapis\.com|([a-z0-9-]+\.)*push\.apple\.com|updates\.push\.services\.mozilla\.com|([a-z0-9-]+\.)+notify\.windows\.com)/'
     or p_p256dh !~ '^[A-Za-z0-9_-]{87}=?$' or p_auth !~ '^[A-Za-z0-9_-]{22}(==)?$'
     or p_endpoint is null or p_p256dh is null or p_auth is null then
    raise exception 'abonnement_invalide';
  end if;
  insert into push_abonnements (user_id, endpoint, p256dh, auth)
    values (auth.uid(), p_endpoint, p_p256dh, p_auth)
    on conflict (endpoint) do update set user_id = excluded.user_id, p256dh = excluded.p256dh, auth = excluded.auth;
  -- 5 téléphones maximum par joueur : on garde les plus récents
  delete from push_abonnements where user_id = auth.uid() and id not in
    (select id from push_abonnements where user_id = auth.uid() order by id desc limit 5);
end $$;

create or replace function public.push_desabonner(p_endpoint text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'non_connecte'; end if;
  delete from push_abonnements where endpoint = p_endpoint and user_id = auth.uid();
end $$;

-- 2. Admin : nombre de téléphones abonnés et avancement des envois
create or replace function public.push_etat() returns json
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  return json_build_object(
    'abonnes', (select count(*) from push_abonnements),
    'envois', (select coalesce(json_agg(json_build_object(
                 'annonce_id', annonce_id, 'envoyes', envoyes, 'termine', termine)), '[]'::json) from push_envois));
end $$;

-- 3. Appelées par l'Edge Function avec le compte de l'admin connecté
-- Donne le prochain groupe de téléphones et avance aussitôt : personne ne reçoit deux fois la même annonce.
create or replace function public.push_lot(p_annonce bigint, p_taille integer) returns json
language plpgsql security definer set search_path = public as $$
declare
  v_annonce annonces;
  v_dernier bigint;
  v_nouveau bigint;
  v_lot json;
  v_restants bigint;
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  if p_taille is null or p_taille not between 1 and 100 then raise exception 'taille_invalide'; end if;
  select * into v_annonce from annonces where id = p_annonce and (fin is null or fin > now());
  if not found then raise exception 'annonce_terminee'; end if;

  insert into push_envois (annonce_id) values (p_annonce) on conflict do nothing;
  select dernier_id into v_dernier from push_envois where annonce_id = p_annonce for update;

  select coalesce(json_agg(json_build_object('id', a.id, 'endpoint', a.endpoint, 'p256dh', a.p256dh, 'auth', a.auth)), '[]'::json),
         coalesce(max(a.id), v_dernier)
    into v_lot, v_nouveau
    from (select * from push_abonnements where id > v_dernier order by id limit p_taille) a;
  select count(*) into v_restants from push_abonnements where id > v_nouveau;
  update push_envois set dernier_id = v_nouveau, termine = (v_restants = 0) where annonce_id = p_annonce;

  return json_build_object('texte', v_annonce.texte, 'telephones', v_lot, 'restants', v_restants,
    -- durée pendant laquelle un téléphone éteint peut encore recevoir l'annonce (24 h maximum)
    'duree', least(86400, greatest(60, coalesce(extract(epoch from v_annonce.fin - now())::integer, 86400))));
end $$;

-- Les téléphones de l'admin connecté seulement, pour le bouton de test
create or replace function public.push_test() returns json
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  return json_build_object('texte', 'Test réussi : les notifications fonctionnent !', 'restants', 0, 'duree', 300,
    'telephones', (select coalesce(json_agg(json_build_object('id', id, 'endpoint', endpoint, 'p256dh', p256dh, 'auth', auth)), '[]'::json)
                   from push_abonnements where user_id = auth.uid()));
end $$;

-- Après un groupe : compte les envois et oublie les téléphones qui ont désinstallé l'appli ou refusé les notifications
create or replace function public.push_bilan(p_annonce bigint, p_envoyes integer, p_disparus bigint[]) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  update push_envois set envoyes = envoyes + greatest(0, coalesce(p_envoyes, 0)) where annonce_id = p_annonce;
  delete from push_abonnements where id = any(p_disparus);
end $$;

revoke execute on function public.push_abonner(text, text, text) from public, anon;
revoke execute on function public.push_desabonner(text) from public, anon;
revoke execute on function public.push_etat() from public, anon;
revoke execute on function public.push_lot(bigint, integer) from public, anon;
revoke execute on function public.push_test() from public, anon;
revoke execute on function public.push_bilan(bigint, integer, bigint[]) from public, anon;
grant execute on function public.push_abonner(text, text, text) to authenticated;
grant execute on function public.push_desabonner(text) to authenticated;
grant execute on function public.push_etat() to authenticated;
grant execute on function public.push_lot(bigint, integer) to authenticated;
grant execute on function public.push_test() to authenticated;
grant execute on function public.push_bilan(bigint, integer, bigint[]) to authenticated;
