-- Défis de TEST (un par difficulté). À supprimer avant la campagne :
-- delete from public.defis;
insert into public.defis (titre, description, difficulte, duree_min_secondes) values
  ('Selfie avec le taureau', 'Prends un selfie avec un membre de San Andreas.', 'facile', 0),
  ('Le tour du campus', 'Fais le tour du bâtiment principal puis scanne le QR code à l''arrivée.', 'moyen', 60),
  ('Quiz de la côte', 'Réponds juste à 5 questions sur la Californie.', 'difficile', 0),
  ('Le défi ultime', 'Réunis 3 amis et relève le défi final.', 'tres_difficile', 120);