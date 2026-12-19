-- =====================================================
-- San Andreas : monnaie de la boutique (100 points = 1 dollar)
-- (SQL Editor > New query > coller > Run). À lancer APRÈS suite.sql.
--
-- Principe : le SCORE ne baisse jamais (c'est lui qui fait le classement).
--   solde dépensable = score - total des achats
-- Tous les montants sont stockés en points (= centimes de dollar) : 100 = 1,00 $.
-- =====================================================

-- ---------- 1. ARTICLES DE LA BOUTIQUE ----------
create table if not exists public.boutique_articles (
  id bigint generated always as identity primary key,
  nom text not null,
  categorie text not null default 'accessoire'
    check (categorie in ('habit','accessoire','icone','fond')),
  prix integer not null check (prix > 0),   -- en points (150 = 1,50 $)
  visuel text,                              -- nom du fichier image (à remplir quand les dessins arriveront)
  actif boolean not null default true,
  created_at timestamptz not null default now()
);
alter table public.boutique_articles enable row level security;
create policy "articles actifs lisibles" on public.boutique_articles
  for select to authenticated using (actif);
grant select on public.boutique_articles to authenticated;

-- ---------- 2. ACHATS ----------
create table if not exists public.achats (
  user_id uuid not null references public.profiles(id) on delete cascade,
  article_id bigint not null references public.boutique_articles(id) on delete restrict,
  prix_paye integer not null check (prix_paye > 0),
  achete_le timestamptz not null default now(),
  primary key (user_id, article_id)
);
alter table public.achats enable row level security;
create policy "mes achats" on public.achats
  for select to authenticated using (user_id = auth.uid());
grant select on public.achats to authenticated;

-- ---------- 3. SOLDE ----------
create or replace function public.mon_solde() returns json
language plpgsql stable security definer set search_path = public as $$
declare v_score integer; v_depense integer;
begin
  if auth.uid() is null then raise exception 'non_connecte'; end if;
  select score into v_score from public.profiles where id = auth.uid();
  select coalesce(sum(prix_paye), 0) into v_depense from public.achats where user_id = auth.uid();
  return json_build_object('score', coalesce(v_score, 0), 'depense', v_depense,
                           'solde', coalesce(v_score, 0) - v_depense);
end $$;

-- ---------- 4. ACHAT D'UN ARTICLE ----------
-- Le prix est lu dans la base : le joueur ne peut ni le choisir ni acheter deux fois.
create or replace function public.acheter_article(p_article_id bigint) returns json
language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := auth.uid();
  v_art public.boutique_articles%rowtype;
  v_score integer; v_depense integer; v_solde integer;
begin
  if v_user is null then raise exception 'non_connecte'; end if;

  -- verrou sur le profil : deux achats simultanés ne peuvent pas dépasser le solde
  select score into v_score from public.profiles where id = v_user for update;

  select * into v_art from public.boutique_articles where id = p_article_id and actif;
  if not found then return json_build_object('statut', 'inconnu'); end if;

  if exists (select 1 from public.achats where user_id = v_user and article_id = v_art.id) then
    return json_build_object('statut', 'deja_possede', 'nom', v_art.nom);
  end if;

  select coalesce(sum(prix_paye), 0) into v_depense from public.achats where user_id = v_user;
  v_solde := v_score - v_depense;
  if v_solde < v_art.prix then
    return json_build_object('statut', 'solde_insuffisant', 'nom', v_art.nom,
                             'prix', v_art.prix, 'solde', v_solde);
  end if;

  insert into public.achats (user_id, article_id, prix_paye) values (v_user, v_art.id, v_art.prix);
  return json_build_object('statut', 'achete', 'nom', v_art.nom,
                           'prix', v_art.prix, 'solde', v_solde - v_art.prix);
end $$;

revoke execute on function public.mon_solde() from public, anon;
revoke execute on function public.acheter_article(bigint) from public, anon;
grant execute on function public.mon_solde() to authenticated;
grant execute on function public.acheter_article(bigint) to authenticated;