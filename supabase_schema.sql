-- =====================================================
-- San Andreas : base de données (à coller dans Supabase > SQL Editor > Run)
-- =====================================================

-- ---------- 1. JOUEURS ----------
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  pseudo text not null check (pseudo ~ '^[A-Za-z0-9_]{3,16}$'),
  score integer not null default 0,
  is_admin boolean not null default false,
  created_at timestamptz not null default now()
);
-- un pseudo = unique, sans tenir compte des majuscules (Marceau = marceau)
create unique index profiles_pseudo_unique on public.profiles (lower(pseudo));

-- à l'inscription, on crée automatiquement le profil à partir du pseudo
create function public.nouveau_profil() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, pseudo)
  values (new.id, new.raw_user_meta_data->>'pseudo');
  return new;
end $$;

create trigger apres_inscription
  after insert on auth.users
  for each row execute function public.nouveau_profil();

-- ---------- 2. DÉFIS ----------
create table public.defis (
  id bigint generated always as identity primary key,
  titre text not null,
  description text,
  difficulte text not null
    check (difficulte in ('facile','moyen','difficile','tres_difficile')),
  points integer generated always as (
    case difficulte
      when 'facile' then 10
      when 'moyen' then 25
      when 'difficile' then 50
      else 100
    end) stored,
  duree_min_secondes integer not null default 0,  -- délai minimum entre les 2 scans
  qr_token text not null unique default replace(gen_random_uuid()::text, '-', ''),
  actif boolean not null default true,
  created_at timestamptz not null default now()
);

-- ---------- 3. PARTICIPATIONS (qui a commencé / validé quoi) ----------
create table public.participations (
  user_id uuid not null references public.profiles(id) on delete cascade,
  defi_id bigint not null references public.defis(id) on delete cascade,
  started_at timestamptz not null default now(),
  validated_at timestamptz,
  primary key (user_id, defi_id)
);

-- ---------- 4. SÉCURITÉ ----------
alter table public.profiles enable row level security;
alter table public.defis enable row level security;
alter table public.participations enable row level security;

-- tout joueur connecté peut lire les profils (pseudo, score) ; personne ne peut les modifier à la main
create policy "profils lisibles" on public.profiles
  for select to authenticated using (true);

-- les défis actifs sont lisibles, SAUF la colonne qr_token (secrète)
create policy "defis actifs lisibles" on public.defis
  for select to authenticated using (actif);
revoke all on public.defis from anon, authenticated;
grant select (id, titre, description, difficulte, points, duree_min_secondes, actif, created_at)
  on public.defis to authenticated;

-- chaque joueur ne voit que ses propres participations
create policy "mes participations" on public.participations
  for select to authenticated using (user_id = auth.uid());

-- ---------- 5. SCAN D'UN QR CODE ----------
-- 1er scan = commence le défi, 2e scan (après le délai minimum) = valide et donne les points.
-- Les points sont calculés ICI, côté serveur : le joueur ne peut pas se les donner lui-même.
create function public.scanner_defi(p_token text) returns json
language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := auth.uid();
  v_defi public.defis%rowtype;
  v_part public.participations%rowtype;
  v_restant integer;
begin
  if v_user is null then
    raise exception 'non_connecte';
  end if;

  select * into v_defi from public.defis where qr_token = p_token and actif;
  if not found then
    return json_build_object('statut', 'inconnu');
  end if;

  select * into v_part from public.participations
    where user_id = v_user and defi_id = v_defi.id
    for update;

  if not found then
    insert into public.participations (user_id, defi_id) values (v_user, v_defi.id);
    return json_build_object('statut', 'commence', 'titre', v_defi.titre, 'points', v_defi.points);
  end if;

  if v_part.validated_at is not null then
    return json_build_object('statut', 'deja_valide', 'titre', v_defi.titre);
  end if;

  v_restant := v_defi.duree_min_secondes - extract(epoch from (now() - v_part.started_at))::int;
  if v_restant > 0 then
    return json_build_object('statut', 'trop_tot', 'titre', v_defi.titre, 'secondes_restantes', v_restant);
  end if;

  update public.participations set validated_at = now()
    where user_id = v_user and defi_id = v_defi.id;
  update public.profiles set score = score + v_defi.points where id = v_user;

  return json_build_object('statut', 'valide', 'titre', v_defi.titre, 'points', v_defi.points);
end $$;

revoke execute on function public.scanner_defi(text) from public, anon;
grant execute on function public.scanner_defi(text) to authenticated;

-- ---------- 6. CLASSEMENT ----------
create view public.classement as
  select id, pseudo, score, rank() over (order by score desc) as rang
  from public.profiles;

revoke all on public.classement from anon;
grant select on public.classement to authenticated;

-- ---------- 7. TOI = ADMIN (à lancer APRÈS t'être inscrit dans l'appli) ----------
-- update public.profiles set is_admin = true where lower(pseudo) = lower('TON_PSEUDO');