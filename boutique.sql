-- =====================================================================
-- boutique.sql : les articles de la boutique et l'avatar des joueurs
-- À lancer dans Supabase (SQL Editor) APRÈS accueil.sql et AVANT de mettre
-- en ligne la nouvelle version de l'appli. Peut être relancé sans risque :
-- les prix déjà modifiés à la main sont conservés.
--
-- Principe :
--  * l'achat passe toujours par acheter_article (menu.sql) : le prix et le solde sont vérifiés ici ;
--  * la tenue portée est rangée dans profiles.avatar, et le serveur refuse un article non acheté.
-- Pour changer un prix : Table Editor > boutique_articles > colonne prix (en points : 30 = 0,30 $).
-- =====================================================================

-- ---------- 1. ARTICLES ----------
-- une catégorie = un emplacement sur l'avatar (les 4 dernières sont les anciennes, gardées par sécurité)
alter table public.boutique_articles drop constraint if exists boutique_articles_categorie_check;
alter table public.boutique_articles add constraint boutique_articles_categorie_check
  check (categorie in ('lunettes','chapeau','haut','pantalon','chaussures',
                       'habit','accessoire','icone','fond'));

-- "visuel" = nom du dessin dans avatar.js ; un seul article par dessin
create unique index if not exists boutique_articles_visuel_unique on public.boutique_articles (visuel);

insert into public.boutique_articles (nom, categorie, prix, visuel) values
  ('Lunettes noires',   'lunettes',    10, 'lunettes'),
  ('Bandana',           'chapeau',     20, 'bandana'),
  ('Casquette SA',      'chapeau',     30, 'casquette'),
  ('Baskets blanches',  'chaussures',  50, 'baskets'),
  ('Maillot de basket', 'haut',        80, 'maillot'),
  ('Jean',              'pantalon',   120, 'jean')
on conflict (visuel) do nothing;

-- ---------- 2. AVATAR DU JOUEUR ----------
alter table public.profiles add column if not exists avatar jsonb not null default '{}'::jsonb;

-- Enregistrer sa tenue. Statuts : ok | non_possede
-- Seules les valeurs connues sont gardées : un joueur ne peut rien écrire d'autre dans son profil.
create or replace function public.definir_avatar(p_avatar jsonb) returns json
language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := auth.uid();
  v_propre jsonb := '{}'::jsonb;
  v_cle text; v_val text;
begin
  if v_user is null then raise exception 'non_connecte'; end if;

  -- choix gratuits
  if p_avatar->>'teint' in ('0','1','2','3') then
    v_propre := v_propre || jsonb_build_object('teint', p_avatar->>'teint');
  end if;
  if p_avatar->>'coiffure' in ('courte','longue','afro','rasee') then
    v_propre := v_propre || jsonb_build_object('coiffure', p_avatar->>'coiffure');
  end if;
  if p_avatar->>'cheveux' in ('0','1','2','3') then
    v_propre := v_propre || jsonb_build_object('cheveux', p_avatar->>'cheveux');
  end if;

  -- articles : il faut les avoir achetés, et les porter au bon endroit
  foreach v_cle in array array['lunettes','chapeau','haut','pantalon','chaussures'] loop
    v_val := p_avatar->>v_cle;
    if v_val is not null then
      if not exists (select 1 from achats a join boutique_articles b on b.id = a.article_id
                     where a.user_id = v_user and b.visuel = v_val and b.categorie = v_cle) then
        return json_build_object('statut', 'non_possede', 'article', v_val);
      end if;
      v_propre := v_propre || jsonb_build_object(v_cle, v_val);
    end if;
  end loop;

  update profiles set avatar = v_propre where id = v_user;
  return json_build_object('statut', 'ok', 'avatar', v_propre);
end $$;

-- ---------- 3. ÉCRAN BOUTIQUE EN UNE SEULE REQUÊTE ----------
-- Un article désactivé disparaît de la boutique, sauf pour ceux qui l'ont déjà acheté.
create or replace function public.boutique() returns json
language plpgsql stable security definer set search_path = public as $$
declare v_user uuid := auth.uid();
begin
  if v_user is null then raise exception 'non_connecte'; end if;
  return json_build_object(
    'solde', solde_interne(v_user),
    'avatar', (select avatar from profiles where id = v_user),
    'articles', (select coalesce(json_agg(json_build_object(
                   'id', b.id, 'nom', b.nom, 'categorie', b.categorie, 'prix', b.prix,
                   'visuel', b.visuel, 'possede', a.user_id is not null) order by b.prix, b.id), '[]'::json)
                 from boutique_articles b
                 left join achats a on a.article_id = b.id and a.user_id = v_user
                 where b.visuel is not null and (b.actif or a.user_id is not null)));
end $$;

-- ---------- 4. L'AVATAR DANS LE CLASSEMENT ET L'ACCUEIL ----------
-- mêmes lignes qu'avant (admins exclus), avec deux colonnes en plus à la fin
create or replace view public.classement as
  select id, pseudo, score, rank() over (order by score desc) as rang, avatar, equipe_id
  from public.profiles
  where not is_admin;

-- même fonction que dans accueil.sql, avec l'avatar en plus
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
    'avatar', v_moi.avatar,
    'defis', (select count(*) from participations where user_id = v_moi.id and validated_at is not null),
    'solde', solde_interne(v_moi.id),
    'rang', case when v_moi.is_admin then null
                 else 1 + (select count(*) from profiles where not is_admin and score > v_moi.score) end,
    'equipes', (select coalesce(json_agg(json_build_object('id', id, 'nom', nom, 'couleur', couleur) order by id), '[]'::json)
                from equipes));
end $$;

-- ---------- 5. DROITS ----------
revoke execute on function public.definir_avatar(jsonb) from public, anon;
revoke execute on function public.boutique() from public, anon;
revoke execute on function public.accueil() from public, anon;
grant execute on function public.definir_avatar(jsonb) to authenticated;
grant execute on function public.boutique() to authenticated;
grant execute on function public.accueil() to authenticated;
