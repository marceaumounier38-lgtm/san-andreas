-- =====================================================================
-- tests-charge/preparation.sql
-- UNIQUEMENT dans le projet san-andreas-test. À relancer avant chaque palier
-- (50, 200, 1000 joueurs) : il remet les scores et les commandes à zéro.
-- Il refuse de tourner s'il trouve un vrai joueur dans la base.
-- =====================================================================
begin;

do $$ begin
  if exists (select 1 from public.profiles where pseudo !~ '^test_[0-9]{4}$') then
    raise exception 'STOP : cette base contient de vrais joueurs. Ce script est réservé au projet de test.';
  end if;
end $$;

-- test_0001 à test_0025 deviennent admins dès leur inscription
create or replace function public.test_charge_admin() returns trigger language plpgsql as $$
begin
  if new.pseudo between 'test_0001' and 'test_0025' then new.is_admin := true; end if;
  return new;
end $$;
drop trigger if exists test_charge_admin on public.profiles;
create trigger test_charge_admin before insert on public.profiles
  for each row execute function public.test_charge_admin();

-- remise à zéro (les comptes sont gardés)
delete from public.commandes where true;
delete from public.admin_lieux where true;
delete from public.participations where true;
delete from public.jeux_points where true;
delete from public.wordle_essais where true;
delete from public.menu_items where nom like 'Test %';
delete from public.defis where qr_token like 'test-charge-%';
update public.profiles set score = 0, is_admin = (pseudo between 'test_0001' and 'test_0025') where true;

-- faux articles, dont un en stock limité à 50
insert into public.menu_items (nom, categorie) values
  ('Test burger', 'plat'), ('Test tacos', 'plat'), ('Test soda', 'boisson'), ('Test cookie', 'dessert');
insert into public.menu_items (nom, categorie, stock) values ('Test stock limité', 'autre', 50);

-- faux défis avec des QR codes connus du script
insert into public.defis (titre, difficulte, qr_token)
  select 'Test défi ' || n, 'facile', 'test-charge-defi-' || n from generate_series(1, 10) n;
insert into public.defis (titre, difficulte, qr_token)
  select 'Test mosaïque ' || n, 'mosaique', 'test-charge-mosaique-' || n from generate_series(1, 3) n;

commit;
