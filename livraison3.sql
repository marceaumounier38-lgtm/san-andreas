-- =====================================================================
-- livraison3.sql : adresses Exté vérifiées + position GPS pour les livreurs
-- À lancer dans Supabase (SQL Editor) APRÈS livraison2.sql et AVANT de mettre
-- en ligne la nouvelle version de l'appli. Peut être relancé.
-- =====================================================================

begin;

-- 1) Nouvelles colonnes (vides pour les anciennes commandes)
--    lat / lon : remplies seulement si le numéro exact a été trouvé
alter table public.livraisons
  add column if not exists complement text not null default '' check (char_length(complement) <= 100),
  add column if not exists lat double precision,
  add column if not exists lon double precision;

-- 2) Commander en Exté : Alès et les communes qui la touchent, rien d'autre
create or replace function public.commander_exte(
  p_item_id text, p_commune text, p_adresse text, p_complement text,
  p_lat double precision, p_lon double precision)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_rue text := btrim(coalesce(p_adresse, ''));
  v_ville text;
  v_res jsonb;
  v_gps boolean;
begin
  if auth.uid() is null then raise exception 'non_connecte'; end if;
  v_ville := case p_commune          -- code INSEE -> code postal et nom
    when '30007' then '30100 Alès'
    when '30077' then '30480 Cendras'
    when '30243' then '30380 Saint-Christol-lez-Alès'
    when '30259' then '30560 Saint-Hilaire-de-Brethmas'
    when '30270' then '30140 Saint-Jean-du-Pin'
    when '30284' then '30520 Saint-Martin-de-Valgalgues'
    when '30294' then '30340 Saint-Privat-des-Vieux'
  end;
  if v_ville is null then return jsonb_build_object('statut', 'lieu_invalide'); end if;
  if char_length(v_rue) not between 5 and 150 then
    return jsonb_build_object('statut', 'adresse_invalide');
  end if;

  v_res := public.commander_livraison(p_item_id, 'exte', v_rue || ', ' || v_ville);

  if v_res ->> 'statut' = 'ok' then
    -- une position loin d'Alès est ignorée : le GPS utilisera l'adresse écrite
    v_gps := coalesce(p_lat between 44.00 and 44.25 and p_lon between 3.95 and 4.25, false);
    update livraisons set
      complement = left(btrim(coalesce(p_complement, '')), 100),
      lat = case when v_gps then p_lat end,
      lon = case when v_gps then p_lon end
    where commande_id = (v_res ->> 'commande_id')::bigint;
  end if;
  return v_res;
end $$;

revoke execute on function public.commander_exte(text, text, text, text, double precision, double precision) from public, anon;
grant execute on function public.commander_exte(text, text, text, text, double precision, double precision) to authenticated;

-- 3) File d'attente : comme dans livraison2.sql, avec le complément et la position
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
      select c.id, p.pseudo, c.nom_item, c.prix, c.statut, c.created_at, c.updated_at, l.lieu, l.adresse,
             l.complement, l.lat, l.lon
      from commandes c
      join profiles p on p.id = c.user_id
      left join livraisons l on l.commande_id = c.id
      where c.statut in ('en_attente', 'en_preparation', 'prete')
        and (l.lieu = v_lieu or l.commande_id is null)
      order by c.id limit 300) o)
    ||
    -- terminées depuis moins de 3 h : les plus récentes d'abord
    (select coalesce(jsonb_agg(to_jsonb(f) order by f.updated_at desc), '[]'::jsonb) from (
      select c.id, p.pseudo, c.nom_item, c.prix, c.statut, c.created_at, c.updated_at, l.lieu, l.adresse,
             l.complement, l.lat, l.lon
      from commandes c
      join profiles p on p.id = c.user_id
      join livraisons l on l.commande_id = c.id
      where c.statut in ('servie', 'annulee') and l.lieu = v_lieu
        and c.updated_at > now() - interval '3 hours'
      order by c.updated_at desc limit 15) f));
end $$;

revoke execute on function public.admin_file_livraison() from public, anon;
grant execute on function public.admin_file_livraison() to authenticated;

commit;
