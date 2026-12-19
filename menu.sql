-- =====================================================
-- San Andreas : MENU (repas), COMMANDES et articles cachés
-- (SQL Editor > New query > coller > Run). À lancer APRÈS monnaie.sql et equipes.sql.
-- Peut être relancé sans risque.
--
-- Principe :
--  * l'admin crée des articles (nom, prix en points, "visible à partir de X points", stock) ;
--  * le joueur commande ; la commande arrive en direct dans la file de l'admin ;
--  * un article avec score_min > 0 est INVISIBLE tant que le SCORE du joueur n'atteint pas ce seuil
--    (le serveur ne l'envoie même pas : impossible de le voir en trichant) ;
--  * prix = 0 -> gratuit. Prix > 0 -> déduit du solde (100 points = 1 $), le score ne baisse jamais.
--  * une commande annulée rend le stock et l'argent.
-- Les joueurs n'accèdent aux tables QUE par les fonctions ci-dessous (aucune lecture directe).
-- =====================================================

-- ---------- 1. TABLES ----------
create table if not exists public.menu_items (
  id bigint generated always as identity primary key,
  nom text not null check (length(trim(nom)) between 1 and 60),
  description text not null default '' check (length(description) <= 200),
  categorie text not null default 'plat' check (categorie in ('plat','boisson','dessert','autre')),
  prix integer not null default 0 check (prix >= 0),            -- en points ; 0 = gratuit
  score_min integer not null default 0 check (score_min >= 0),  -- 0 = visible par tous
  stock integer check (stock is null or stock >= 0),            -- null = illimité
  actif boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.commandes (
  id bigint generated always as identity primary key,           -- sert de numéro de commande
  user_id uuid not null references public.profiles(id) on delete cascade,
  item_id bigint not null references public.menu_items(id) on delete restrict,
  nom_item text not null,                                       -- copie du nom au moment de la commande
  prix integer not null check (prix >= 0),                      -- copie du prix au moment de la commande
  statut text not null default 'en_attente'
    check (statut in ('en_attente','en_preparation','prete','servie','annulee')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists commandes_statut_idx on public.commandes (statut, id);
create index if not exists commandes_user_idx on public.commandes (user_id, id desc);

-- RLS activée SANS aucune règle et aucun droit : personne ne lit ces tables en direct
alter table public.menu_items enable row level security;
alter table public.commandes enable row level security;
revoke all on public.menu_items from anon, authenticated;
revoke all on public.commandes from anon, authenticated;

-- ---------- 2. SOLDE (score - achats boutique - commandes payantes non annulées) ----------
create or replace function public.solde_interne(p_user uuid) returns integer
language sql stable security definer set search_path = public as $$
  select coalesce((select score from public.profiles where id = p_user), 0)
       - coalesce((select sum(prix_paye) from public.achats where user_id = p_user), 0)
       - coalesce((select sum(prix) from public.commandes where user_id = p_user and statut <> 'annulee'), 0)
$$;
revoke execute on function public.solde_interne(uuid) from public, anon, authenticated;

create or replace function public.mon_solde() returns json
language plpgsql stable security definer set search_path = public as $$
declare v_score integer; v_solde integer;
begin
  if auth.uid() is null then raise exception 'non_connecte'; end if;
  select score into v_score from public.profiles where id = auth.uid();
  v_solde := public.solde_interne(auth.uid());
  return json_build_object('score', coalesce(v_score, 0), 'depense', coalesce(v_score, 0) - v_solde,
                           'solde', v_solde);
end $$;

-- achat boutique : même code qu'avant, mais le solde tient compte des commandes payantes
create or replace function public.acheter_article(p_article_id bigint) returns json
language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := auth.uid();
  v_art public.boutique_articles%rowtype;
  v_score integer; v_solde integer;
begin
  if v_user is null then raise exception 'non_connecte'; end if;
  select score into v_score from public.profiles where id = v_user for update;

  select * into v_art from public.boutique_articles where id = p_article_id and actif;
  if not found then return json_build_object('statut', 'inconnu'); end if;

  if exists (select 1 from public.achats where user_id = v_user and article_id = v_art.id) then
    return json_build_object('statut', 'deja_possede', 'nom', v_art.nom);
  end if;

  v_solde := public.solde_interne(v_user);
  if v_solde < v_art.prix then
    return json_build_object('statut', 'solde_insuffisant', 'nom', v_art.nom,
                             'prix', v_art.prix, 'solde', v_solde);
  end if;

  insert into public.achats (user_id, article_id, prix_paye) values (v_user, v_art.id, v_art.prix);
  return json_build_object('statut', 'achete', 'nom', v_art.nom,
                           'prix', v_art.prix, 'solde', v_solde - v_art.prix);
end $$;

-- ---------- 3. CÔTÉ JOUEUR ----------
-- Le menu visible par CE joueur (les articles cachés dont le seuil n'est pas atteint sont absents)
create or replace function public.menu_liste()
returns table (id bigint, nom text, description text, categorie text, prix integer,
               stock integer, score_min integer)
language plpgsql stable security definer set search_path = public as $$
declare v_score integer; v_admin boolean;
begin
  if auth.uid() is null then raise exception 'non_connecte'; end if;
  v_admin := public.est_admin();
  select p.score into v_score from public.profiles p where p.id = auth.uid();
  return query
    select m.id, m.nom, m.description, m.categorie, m.prix, m.stock, m.score_min
    from public.menu_items m
    where m.actif and (v_admin or m.score_min <= coalesce(v_score, 0))
    order by m.score_min, m.categorie, m.nom;
end $$;

-- Commander. Statuts : ok | inconnu | rupture | solde_insuffisant | trop_de_commandes
create or replace function public.commander(p_item_id bigint) returns json
language plpgsql security definer set search_path = public as $$
declare
  c_max_ouvertes constant integer := 2;     -- commandes en cours en même temps par joueur (à modifier ici)
  v_user uuid := auth.uid();
  v_item public.menu_items%rowtype;
  v_score integer; v_ouvertes integer; v_solde integer; v_id bigint;
begin
  if v_user is null then raise exception 'non_connecte'; end if;

  -- verrou sur le profil : les commandes / achats d'un même joueur passent l'un après l'autre
  select score into v_score from public.profiles where id = v_user for update;
  -- verrou sur l'article : le stock ne peut pas descendre sous 0 même à 100 commandes simultanées
  select * into v_item from public.menu_items where id = p_item_id for update;

  if not found or not v_item.actif
     or (v_item.score_min > coalesce(v_score, 0) and not public.est_admin()) then
    return json_build_object('statut', 'inconnu');
  end if;

  select count(*) into v_ouvertes from public.commandes
    where user_id = v_user and statut in ('en_attente','en_preparation','prete');
  if v_ouvertes >= c_max_ouvertes then
    return json_build_object('statut', 'trop_de_commandes', 'max', c_max_ouvertes);
  end if;

  if v_item.stock is not null and v_item.stock <= 0 then
    return json_build_object('statut', 'rupture', 'nom', v_item.nom);
  end if;

  v_solde := public.solde_interne(v_user);
  if v_solde < v_item.prix then
    return json_build_object('statut', 'solde_insuffisant', 'nom', v_item.nom,
                             'prix', v_item.prix, 'solde', v_solde);
  end if;

  if v_item.stock is not null then
    update public.menu_items set stock = stock - 1 where id = v_item.id;
  end if;
  insert into public.commandes (user_id, item_id, nom_item, prix)
    values (v_user, v_item.id, v_item.nom, v_item.prix) returning id into v_id;

  return json_build_object('statut', 'ok', 'commande_id', v_id, 'nom', v_item.nom,
                           'prix', v_item.prix, 'solde', v_solde - v_item.prix);
end $$;

-- Mes dernières commandes ; "devant" = nombre de commandes encore à préparer avant la mienne
create or replace function public.mes_commandes()
returns table (id bigint, nom_item text, prix integer, statut text, created_at timestamptz, devant integer)
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'non_connecte'; end if;
  return query
    select c.id, c.nom_item, c.prix, c.statut, c.created_at,
           case when c.statut in ('en_attente','en_preparation')
                then (select count(*)::integer from public.commandes x
                      where x.id < c.id and x.statut in ('en_attente','en_preparation'))
                else 0 end
    from public.commandes c
    where c.user_id = auth.uid()
    order by c.id desc
    limit 15;
end $$;

-- Annuler sa commande tant qu'elle n'est pas en préparation. Statuts : annulee | impossible | inconnue
create or replace function public.annuler_commande(p_id bigint) returns json
language plpgsql security definer set search_path = public as $$
declare v_cmd public.commandes%rowtype;
begin
  if auth.uid() is null then raise exception 'non_connecte'; end if;
  select * into v_cmd from public.commandes where id = p_id and user_id = auth.uid() for update;
  if not found then return json_build_object('statut', 'inconnue'); end if;
  if v_cmd.statut <> 'en_attente' then return json_build_object('statut', 'impossible'); end if;

  update public.commandes set statut = 'annulee', updated_at = now() where id = v_cmd.id;
  update public.menu_items set stock = stock + 1 where id = v_cmd.item_id and stock is not null;
  return json_build_object('statut', 'annulee');
end $$;

-- ---------- 4. CÔTÉ ADMIN ----------
-- File d'attente : commandes en cours (les plus anciennes d'abord) + terminées depuis 3 h
create or replace function public.admin_commandes()
returns table (id bigint, pseudo text, nom_item text, prix integer, statut text,
               created_at timestamptz, updated_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  return query
    select c.id, p.pseudo, c.nom_item, c.prix, c.statut, c.created_at, c.updated_at
    from public.commandes c join public.profiles p on p.id = c.user_id
    where c.statut in ('en_attente','en_preparation','prete')
       or c.updated_at > now() - interval '3 hours'
    order by (c.statut in ('servie','annulee')),
             case when c.statut in ('servie','annulee') then null else c.id end,
             c.updated_at desc
    limit 300;
end $$;

-- Changer le statut. Statuts : ok | termine (déjà servie/annulée) | inconnue
create or replace function public.admin_commande_statut(p_id bigint, p_statut text) returns json
language plpgsql security definer set search_path = public as $$
declare v_cmd public.commandes%rowtype;
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  if p_statut not in ('en_preparation','prete','servie','annulee') then
    raise exception 'statut_invalide';
  end if;
  select * into v_cmd from public.commandes where id = p_id for update;
  if not found then return json_build_object('statut', 'inconnue'); end if;
  if v_cmd.statut in ('servie','annulee') then return json_build_object('statut', 'termine'); end if;

  update public.commandes set statut = p_statut, updated_at = now() where id = v_cmd.id;
  if p_statut = 'annulee' then
    update public.menu_items set stock = stock + 1 where id = v_cmd.item_id and stock is not null;
  end if;
  return json_build_object('statut', 'ok');
end $$;

create or replace function public.admin_menu_liste()
returns table (id bigint, nom text, description text, categorie text, prix integer,
               score_min integer, stock integer, actif boolean, commandes bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  return query
    select m.id, m.nom, m.description, m.categorie, m.prix, m.score_min, m.stock, m.actif,
           (select count(*) from public.commandes c where c.item_id = m.id and c.statut <> 'annulee')
    from public.menu_items m
    order by m.actif desc, m.score_min, m.categorie, m.nom;
end $$;

-- Créer (p_id null) ou modifier un article. p_stock null = illimité.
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
              coalesce(p_prix, 0), coalesce(p_score_min, 0), p_stock, coalesce(p_actif, true))
      returning id into v_id;
  else
    update public.menu_items set nom = trim(p_nom), description = coalesce(trim(p_description), ''),
           categorie = p_categorie, prix = coalesce(p_prix, 0), score_min = coalesce(p_score_min, 0),
           stock = p_stock, actif = coalesce(p_actif, true)
    where id = p_id returning id into v_id;
    if v_id is null then raise exception 'article_inconnu'; end if;
  end if;
  return v_id;
end $$;

-- Supprimer : si des commandes existent, l'article est seulement désactivé (l'historique reste)
create or replace function public.admin_menu_supprimer(p_id bigint) returns text
language plpgsql security definer set search_path = public as $$
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  if exists (select 1 from public.commandes where item_id = p_id) then
    update public.menu_items set actif = false where id = p_id;
    return 'desactive';
  end if;
  delete from public.menu_items where id = p_id;
  return 'supprime';
end $$;

-- ---------- 5. DROITS ----------
revoke execute on function public.mon_solde() from public, anon;
revoke execute on function public.acheter_article(bigint) from public, anon;
revoke execute on function public.menu_liste() from public, anon;
revoke execute on function public.commander(bigint) from public, anon;
revoke execute on function public.mes_commandes() from public, anon;
revoke execute on function public.annuler_commande(bigint) from public, anon;
revoke execute on function public.admin_commandes() from public, anon;
revoke execute on function public.admin_commande_statut(bigint, text) from public, anon;
revoke execute on function public.admin_menu_liste() from public, anon;
revoke execute on function public.admin_menu_enregistrer(bigint, text, text, text, integer, integer, integer, boolean) from public, anon;
revoke execute on function public.admin_menu_supprimer(bigint) from public, anon;

grant execute on function public.mon_solde() to authenticated;
grant execute on function public.acheter_article(bigint) to authenticated;
grant execute on function public.menu_liste() to authenticated;
grant execute on function public.commander(bigint) to authenticated;
grant execute on function public.mes_commandes() to authenticated;
grant execute on function public.annuler_commande(bigint) to authenticated;
grant execute on function public.admin_commandes() to authenticated;
grant execute on function public.admin_commande_statut(bigint, text) to authenticated;
grant execute on function public.admin_menu_liste() to authenticated;
grant execute on function public.admin_menu_enregistrer(bigint, text, text, text, integer, integer, integer, boolean) to authenticated;
grant execute on function public.admin_menu_supprimer(bigint) to authenticated;