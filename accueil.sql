-- =====================================================================
-- accueil.sql : tout l'écran d'accueil en UNE requête (au lieu de 7)
-- À lancer dans Supabase (SQL Editor) APRÈS livraison3.sql et AVANT de mettre
-- en ligne la nouvelle version de l'appli. Peut être relancé.
-- Ne modifie aucune donnée : c'est seulement une nouvelle fonction de lecture.
-- =====================================================================

create or replace function public.accueil() returns json
language plpgsql stable security definer set search_path = public as $$
declare v_moi public.profiles%rowtype;
begin
  if auth.uid() is null then raise exception 'non_connecte'; end if;
  select * into v_moi from profiles where id = auth.uid();
  if not found then raise exception 'profil_introuvable'; end if;

  return json_build_object(
    'pseudo', v_moi.pseudo,
    'score', v_moi.score,
    'is_admin', v_moi.is_admin,
    'equipe_id', v_moi.equipe_id,
    'defis', (select count(*) from participations where user_id = v_moi.id and validated_at is not null),
    'solde', solde_interne(v_moi.id),
    -- même rang que la vue « classement » : 1 + le nombre de joueurs devant (les admins n'ont pas de rang)
    'rang', case when v_moi.is_admin then null
                 else 1 + (select count(*) from profiles where not is_admin and score > v_moi.score) end,
    'equipes', (select coalesce(json_agg(json_build_object('id', id, 'nom', nom, 'couleur', couleur) order by id), '[]'::json)
                from equipes));
end $$;

revoke execute on function public.accueil() from public, anon;
grant execute on function public.accueil() to authenticated;
