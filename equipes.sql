-- =====================================================
-- San Andreas : les 5 équipes
-- (SQL Editor > New query > coller > Run). À lancer APRÈS monnaie.sql.
-- Peut être relancé sans risque.
-- =====================================================

-- ---------- 1. LES ÉQUIPES ----------
create table if not exists public.equipes (
  id integer primary key,
  nom text not null unique,
  couleur text not null check (couleur ~ '^#[0-9A-Fa-f]{6}$')
);
alter table public.equipes enable row level security;
drop policy if exists "equipes lisibles" on public.equipes;
create policy "equipes lisibles" on public.equipes
  for select to authenticated using (true);
grant select on public.equipes to authenticated;

insert into public.equipes (id, nom, couleur) values
  (1, 'Las Villas',    '#FF6FB5'),   -- rose
  (2, 'Las Pinedas',   '#E02B3E'),   -- rouge
  (3, 'Las Sdbas',     '#2FBF71'),   -- vert
  (4, 'Las Clavieras', '#2F7DE1'),   -- bleu
  (5, 'Las Extéas',    '#9B5DE5')    -- violet
on conflict (id) do nothing;

-- ---------- 2. L'ÉQUIPE D'UN JOUEUR ----------
alter table public.profiles
  add column if not exists equipe_id integer references public.equipes(id);

-- Un joueur rejoint une équipe UNE SEULE FOIS (le choix est définitif).
-- Pour changer quelqu'un d'équipe : Table Editor > profiles > colonne equipe_id.
create or replace function public.rejoindre_equipe(p_equipe_id integer) returns json
language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := auth.uid();
  v_actuelle integer;
begin
  if v_user is null then raise exception 'non_connecte'; end if;

  select equipe_id into v_actuelle from public.profiles where id = v_user for update;
  if not exists (select 1 from public.equipes where id = p_equipe_id) then
    return json_build_object('statut', 'inconnue');
  end if;
  if v_actuelle is not null then
    return json_build_object('statut', 'deja_equipe', 'equipe_id', v_actuelle);
  end if;

  update public.profiles set equipe_id = p_equipe_id where id = v_user;
  return json_build_object('statut', 'rejoint', 'equipe_id', p_equipe_id);
end $$;

-- ---------- 3. CLASSEMENT DES ÉQUIPES ----------
-- Nombre de membres et total des points. Les admins ne comptent pas.
create or replace function public.equipes_stats()
returns table (id integer, nom text, couleur text, membres bigint, points bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'non_connecte'; end if;
  return query
    select e.id, e.nom, e.couleur,
           count(p.id) as membres,
           coalesce(sum(p.score), 0)::bigint as points
    from public.equipes e
    left join public.profiles p on p.equipe_id = e.id and not p.is_admin
    group by e.id, e.nom, e.couleur
    order by coalesce(sum(p.score), 0) desc, e.id;
end $$;

revoke execute on function public.rejoindre_equipe(integer) from public, anon;
revoke execute on function public.equipes_stats() from public, anon;
grant execute on function public.rejoindre_equipe(integer) to authenticated;
grant execute on function public.equipes_stats() to authenticated;