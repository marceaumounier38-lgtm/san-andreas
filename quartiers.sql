-- =====================================================================
-- quartiers.sql : guerre des quartiers (un territoire en jeu par jour, entre les 5 équipes)
-- À lancer dans Supabase (SQL Editor) APRÈS jeux.sql, suite.sql et equipes.sql, avant le push de l'appli.
-- Peut être relancé sans risque : dates, réglages et résultats déjà enregistrés sont gardés.
--
-- Règles :
--  * joueur actif = au moins 1 point gagné dans la journée (défis, mosaïques, mini-jeux), heure de Paris ;
--  * l'équipe avec la meilleure moyenne de points par joueur actif prend le territoire du jour ;
--  * il faut au moins 10 joueurs actifs dans l'équipe ce jour-là, sinon elle ne peut pas gagner ;
--  * même moyenne : l'équipe qui a le plus de joueurs actifs passe devant ;
--  * à la fin : le plus de territoires, puis la meilleure moyenne sur toute la semaine.
-- Les admins ne comptent pas.
--
-- POUR CHANGER UNE DATE : Table Editor > guerre_jours > jour.
-- POUR CHANGER LE MINIMUM : Table Editor > guerre_reglages > min_actifs (par exemple 1 pour un test à 25).
-- POUR TOUT REMETTRE À ZÉRO APRÈS UN TEST :
--   delete from guerre_resultats; update guerre_jours set fige = false, equipe_id = null;
-- =====================================================================

create table if not exists public.guerre_reglages (
  id boolean primary key default true check (id),
  min_actifs integer not null default 10 check (min_actifs >= 1)
);
insert into public.guerre_reglages (id) values (true) on conflict (id) do nothing;

create table if not exists public.guerre_jours (
  numero integer primary key,
  territoire text not null unique,           -- mêmes clés que dans quartiers.js
  jour date not null unique,
  fige boolean not null default false,       -- vrai = journée terminée, résultat définitif
  equipe_id integer references public.equipes(id)   -- gagnante (vide = personne)
);
insert into public.guerre_jours (numero, territoire, jour) values
  (1, 'clavieres',        '2027-01-27'),
  (2, 'croupillac',       '2027-01-28'),
  (3, 'basse_meuh_ouest', '2027-01-29'),
  (4, 'basse_meuh_est',   '2027-01-30'),
  (5, 'pinede',           '2027-01-31')
on conflict do nothing;

-- Scores définitifs de chaque équipe pour chaque journée terminée
create table if not exists public.guerre_resultats (
  numero integer not null references public.guerre_jours(numero) on delete cascade,
  equipe_id integer not null references public.equipes(id),
  points integer not null,
  actifs integer not null check (actifs > 0),
  primary key (numero, equipe_id)
);

alter table public.guerre_reglages enable row level security;
alter table public.guerre_jours enable row level security;
alter table public.guerre_resultats enable row level security;
revoke all on public.guerre_reglages, public.guerre_jours, public.guerre_resultats from anon, authenticated;

create index if not exists participations_valide_idx on public.participations (validated_at);
create index if not exists jeux_points_jour_idx on public.jeux_points (jour);

-- 1. Points et joueurs actifs de chaque équipe pour une journée (fonction interne)
create or replace function public.guerre_scores(p_jour date)
returns table (equipe_id integer, points integer, actifs integer)
language sql stable security definer set search_path = public as $$
  select p.equipe_id, sum(g.pts)::integer, count(distinct g.user_id)::integer
  from (
    select pa.user_id, d.points as pts
      from participations pa join defis d on d.id = pa.defi_id
     where pa.validated_at >= (p_jour::timestamp at time zone 'Europe/Paris')
       and pa.validated_at < ((p_jour + 1)::timestamp at time zone 'Europe/Paris')
    union all
    select j.user_id, j.points from jeux_points j where j.jour = p_jour and j.points > 0
  ) g join profiles p on p.id = g.user_id
  where p.equipe_id is not null and not p.is_admin
  group by p.equipe_id
$$;

-- 2. État de la guerre. Le premier joueur qui ouvre la carte après minuit fige la journée terminée :
--    ensuite, supprimer un défi ou changer d'équipe ne modifie plus le résultat.
create or replace function public.guerre_etat() returns json
language plpgsql security definer set search_path = public as $$
declare
  v_jour date := public.jour_paris();
  v_min integer;
  v_t record;
begin
  if auth.uid() is null then raise exception 'non_connecte'; end if;
  select min_actifs into v_min from guerre_reglages;

  -- « for update » : si deux joueurs arrivent en même temps, un seul fige la journée
  for v_t in select numero, jour from guerre_jours where jour < v_jour and not fige order by numero for update loop
    insert into guerre_resultats (numero, equipe_id, points, actifs)
      select v_t.numero, s.equipe_id, s.points, s.actifs from guerre_scores(v_t.jour) s;
    update guerre_jours set fige = true, equipe_id = (
        select r.equipe_id from guerre_resultats r
         where r.numero = v_t.numero and r.actifs >= v_min
         order by r.points::numeric / r.actifs desc, r.actifs desc, r.equipe_id limit 1)
      where numero = v_t.numero;
  end loop;

  return json_build_object(
    'aujourdhui', v_jour,
    'min_actifs', v_min,
    'jours', (select json_agg(json_build_object(
                'numero', g.numero, 'territoire', g.territoire, 'jour', g.jour, 'fige', g.fige, 'equipe_id', g.equipe_id,
                'moyenne', (select round(r.points::numeric / r.actifs, 1) from guerre_resultats r
                             where r.numero = g.numero and r.equipe_id = g.equipe_id)) order by g.jour)
              from guerre_jours g),
    -- classement en direct, seulement si un territoire est en jeu aujourd'hui
    'direct', case when exists (select 1 from guerre_jours where jour = v_jour) then
                (select coalesce(json_agg(json_build_object(
                   'equipe_id', s.equipe_id, 'actifs', s.actifs, 'moyenne', round(s.points::numeric / s.actifs, 1))
                   order by s.actifs >= v_min desc, s.points::numeric / s.actifs desc, s.actifs desc, s.equipe_id), '[]'::json)
                 from guerre_scores(v_jour) s) end,
    'bilan', (select json_agg(json_build_object('equipe_id', b.id, 'territoires', b.nb, 'moyenne', round(b.moyenne, 1))
                order by b.nb desc, b.moyenne desc, b.id)
              from (select e.id,
                      (select count(*) from guerre_jours g where g.equipe_id = e.id) as nb,
                      coalesce((select sum(r.points)::numeric / sum(r.actifs) from guerre_resultats r where r.equipe_id = e.id), 0) as moyenne
                    from equipes e) b));
end $$;

revoke execute on function public.guerre_scores(date) from public, anon, authenticated;
revoke execute on function public.guerre_etat() from public, anon;
grant execute on function public.guerre_etat() to authenticated;
