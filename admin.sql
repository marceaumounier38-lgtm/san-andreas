-- =====================================================
-- San Andreas : fonctions réservées à l'admin
-- (SQL Editor > New query > coller > Run)
-- Chaque fonction vérifie côté serveur que l'appelant est admin.
-- =====================================================

create or replace function public.est_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select is_admin from public.profiles where id = auth.uid()), false)
$$;

-- liste complète des défis (jetons QR compris) + statistiques par défi
create or replace function public.admin_liste_defis()
returns table (id bigint, titre text, description text, difficulte text, points integer,
               duree_min_secondes integer, qr_token text, actif boolean,
               commences bigint, valides bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  return query
    select d.id, d.titre, d.description, d.difficulte, d.points, d.duree_min_secondes,
           d.qr_token, d.actif,
           (select count(*) from public.participations p where p.defi_id = d.id),
           (select count(*) from public.participations p where p.defi_id = d.id and p.validated_at is not null)
    from public.defis d
    order by d.points, d.titre;
end $$;

-- créer (p_id = null) ou modifier un défi
create or replace function public.admin_enregistrer_defi(
  p_id bigint, p_titre text, p_description text, p_difficulte text, p_duree integer, p_actif boolean)
returns bigint
language plpgsql security definer set search_path = public as $$
declare v_id bigint;
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  if p_id is null then
    insert into public.defis (titre, description, difficulte, duree_min_secondes, actif)
    values (p_titre, nullif(p_description, ''), p_difficulte,
            greatest(coalesce(p_duree, 0), 0), coalesce(p_actif, true))
    returning public.defis.id into v_id;
  else
    update public.defis
       set titre = p_titre, description = nullif(p_description, ''), difficulte = p_difficulte,
           duree_min_secondes = greatest(coalesce(p_duree, 0), 0), actif = coalesce(p_actif, true)
     where public.defis.id = p_id
    returning public.defis.id into v_id;
  end if;
  return v_id;
end $$;

-- supprimer un défi (les points déjà gagnés restent acquis)
create or replace function public.admin_supprimer_defi(p_id bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  delete from public.defis where id = p_id;
end $$;

-- chiffres clés
create or replace function public.admin_stats() returns json
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  return json_build_object(
    'joueurs',      (select count(*) from public.profiles),
    'defis_actifs', (select count(*) from public.defis where actif),
    'commences',    (select count(*) from public.participations),
    'valides',      (select count(*) from public.participations where validated_at is not null));
end $$;

-- droits : réservés aux joueurs connectés (et la fonction vérifie ensuite qu'ils sont admin)
revoke execute on function public.est_admin() from public, anon;
revoke execute on function public.admin_liste_defis() from public, anon;
revoke execute on function public.admin_enregistrer_defi(bigint, text, text, text, integer, boolean) from public, anon;
revoke execute on function public.admin_supprimer_defi(bigint) from public, anon;
revoke execute on function public.admin_stats() from public, anon;
grant execute on function public.est_admin() to authenticated;
grant execute on function public.admin_liste_defis() to authenticated;
grant execute on function public.admin_enregistrer_defi(bigint, text, text, text, integer, boolean) to authenticated;
grant execute on function public.admin_supprimer_defi(bigint) to authenticated;
grant execute on function public.admin_stats() to authenticated;