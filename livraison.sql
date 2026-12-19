-- =====================================================================
-- livraison.sql : lieux de livraison des commandes du menu
-- À lancer dans Supabase (SQL Editor) APRÈS menu.sql.
-- Peut être relancé sans danger (rien n'est effacé).
--
-- Idée : on ne modifie pas les fonctions de menu.sql. On range le lieu et
-- l'adresse dans une table à part, et on « enveloppe » les anciennes
-- fonctions dans de nouvelles qui ajoutent le lieu.
-- =====================================================================

begin;

-- 1) Où livrer chaque commande (1 ligne par commande)
create table if not exists public.livraisons (
  commande_id bigint primary key references public.commandes(id) on delete cascade,
  user_id     uuid not null,
  lieu        text not null check (lieu in ('pinede', 'basse_meuh', 'exte')),
  adresse     text not null check (char_length(adresse) between 1 and 200)
);
create index if not exists livraisons_lieu_idx on public.livraisons (lieu, commande_id);
create index if not exists livraisons_user_idx on public.livraisons (user_id);

-- 2) Dans quel lieu travaille chaque admin (1 ligne par admin)
create table if not exists public.admin_lieux (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  lieu    text not null check (lieu in ('pinede', 'basse_meuh', 'exte'))
);

-- Ces tables contiennent des adresses : personne n'y accède directement,
-- on passe forcément par les fonctions ci-dessous.
alter table public.livraisons  enable row level security;
alter table public.admin_lieux enable row level security;
revoke all on public.livraisons, public.admin_lieux from public, anon, authenticated;

-- 3) Commander en donnant un lieu
create or replace function public.commander_livraison(p_item_id text, p_lieu text, p_adresse text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_adresse text := btrim(coalesce(p_adresse, ''));
  v_res jsonb;
begin
  if auth.uid() is null then raise exception 'Non connecté'; end if;
  if p_item_id is null or p_lieu is null or p_lieu not in ('pinede', 'basse_meuh', 'exte') then
    return jsonb_build_object('statut', 'lieu_invalide');
  end if;
  -- numéro d'appartement : 1 à 20 caractères ; adresse complète : 5 à 200
  if (p_lieu = 'exte' and char_length(v_adresse) not between 5 and 200)
     or (p_lieu <> 'exte' and char_length(v_adresse) not between 1 and 20) then
    return jsonb_build_object('statut', 'adresse_invalide');
  end if;

  -- l'ancienne fonction vérifie toujours le stock, le solde, le score et la limite
  execute 'select to_jsonb(public.commander(p_item_id => ' || quote_literal(p_item_id) || '))' into v_res;

  if v_res ->> 'statut' = 'ok' then
    insert into livraisons (commande_id, user_id, lieu, adresse)
    values ((v_res ->> 'commande_id')::bigint, auth.uid(), p_lieu, v_adresse);
  end if;
  return v_res;
end $$;

-- 4) Mes commandes, avec le lieu. « devant » ne compte que les commandes du même lieu.
create or replace function public.mes_commandes_livraison()
returns jsonb language plpgsql security definer set search_path = public as $$
declare v jsonb;
begin
  if auth.uid() is null then raise exception 'Non connecté'; end if;
  select coalesce(jsonb_agg(to_jsonb(t)), '[]'::jsonb) into v from mes_commandes() t;
  if jsonb_typeof(v -> 0) = 'array' then v := v -> 0; end if;
  if jsonb_typeof(v -> 0) = 'null' then v := '[]'; end if;

  return (
    select coalesce(jsonb_agg(
      case when l.commande_id is null then e.c
      else e.c || jsonb_build_object('lieu', l.lieu, 'adresse', l.adresse)
        || case when e.c ->> 'statut' = 'en_attente' then jsonb_build_object('devant', (
             select count(*) from livraisons l2 join commandes c2 on c2.id = l2.commande_id
             where l2.lieu = l.lieu and l2.commande_id < l.commande_id
               and c2.statut::text in ('en_attente', 'en_preparation')))
           else '{}'::jsonb end
      end order by e.n), '[]'::jsonb)
    from jsonb_array_elements(v) with ordinality as e(c, n)
    left join livraisons l on l.commande_id = (e.c ->> 'id')::bigint and l.user_id = auth.uid()
  );
end $$;

-- 5) Un admin choisit son lieu de travail
create or replace function public.admin_choisir_lieu(p_lieu text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles where id = auth.uid() and is_admin) then
    raise exception 'Réservé aux admins';
  end if;
  insert into admin_lieux (user_id, lieu) values (auth.uid(), p_lieu)
  on conflict (user_id) do update set lieu = excluded.lieu;
end $$;

-- 6) File d'attente d'un admin : seulement les commandes de SON lieu.
--    Les commandes en cours sans lieu (passées avant ce script) sont montrées
--    à tout le monde, pour qu'aucune ne soit oubliée.
create or replace function public.admin_file_livraison()
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v jsonb;
  v_lieu text;
  v_compteurs jsonb;
begin
  if not exists (select 1 from profiles where id = auth.uid() and is_admin) then
    raise exception 'Réservé aux admins';
  end if;
  select lieu into v_lieu from admin_lieux where user_id = auth.uid();

  -- pas encore de lieu : on renvoie juste de quoi choisir
  if v_lieu is null then
    select jsonb_object_agg(x.lieu, jsonb_build_object(
      'commandes', (select count(*) from livraisons l join commandes c on c.id = l.commande_id
                    where l.lieu = x.lieu and c.statut::text in ('en_attente', 'en_preparation', 'prete')),
      'admins', (select count(*) from admin_lieux a join profiles p on p.id = a.user_id
                 where a.lieu = x.lieu and p.is_admin)))
    into v_compteurs
    from unnest(array['pinede', 'basse_meuh', 'exte']) as x(lieu);
    return jsonb_build_object('lieu', null, 'compteurs', v_compteurs, 'commandes', '[]'::jsonb);
  end if;

  select coalesce(jsonb_agg(to_jsonb(t)), '[]'::jsonb) into v from admin_commandes() t;
  if jsonb_typeof(v -> 0) = 'array' then v := v -> 0; end if;
  if jsonb_typeof(v -> 0) = 'null' then v := '[]'; end if;

  return jsonb_build_object('lieu', v_lieu, 'commandes', (
    select coalesce(jsonb_agg(e.c || jsonb_build_object('lieu', l.lieu, 'adresse', l.adresse) order by e.n), '[]'::jsonb)
    from jsonb_array_elements(v) with ordinality as e(c, n)
    left join livraisons l on l.commande_id = (e.c ->> 'id')::bigint
    where l.lieu = v_lieu
       or (l.commande_id is null and e.c ->> 'statut' in ('en_attente', 'en_preparation', 'prete'))
  ));
end $$;

-- 7) L'admin quitte son lieu (pour revenir à l'écran de choix)
create or replace function public.admin_quitter_lieu()
returns void language sql security definer set search_path = public as $$
  delete from admin_lieux where user_id = auth.uid();
$$;

-- 8) Droits : joueurs connectés uniquement
revoke execute on function
  public.commander_livraison(text, text, text), public.mes_commandes_livraison(),
  public.admin_choisir_lieu(text), public.admin_file_livraison(), public.admin_quitter_lieu()
from public, anon;
grant execute on function
  public.commander_livraison(text, text, text), public.mes_commandes_livraison(),
  public.admin_choisir_lieu(text), public.admin_file_livraison(), public.admin_quitter_lieu()
to authenticated;

-- L'ancienne commande sans lieu n'est plus appelable directement depuis l'appli
revoke execute on function public.commander from public, anon, authenticated;

commit;
