-- Correctif : donne explicitement le droit de LECTURE aux joueurs connectés.
-- (Les règles de sécurité RLS limitent déjà ce que chacun voit : chaque joueur
--  ne lit que SES participations.)
grant select on public.participations to authenticated;
grant select on public.profiles to authenticated;