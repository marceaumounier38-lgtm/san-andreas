# Test de charge

**Uniquement sur le projet Supabase `san-andreas-test`.** Le script refuse toute autre adresse.

Avant le premier test, dans le projet test : désactiver « Confirm email » et monter Authentication > Rate Limits
(inscriptions 1000, connexions 2000).

Pour chaque palier (50, puis 200, puis 1000 joueurs) :

1. Lancer `preparation.sql` dans le SQL Editor du projet test.
2. Lancer les scénarios un par un, dans l'ordre `lancement`, `ouverture`, `rush`, `melange`, `stock` (à partir de 200) :

   ```bash
   docker run --rm -v "$PWD/tests-charge:/t:ro" -e SCENARIO=lancement -e JOUEURS=50 grafana/k6 run /t/charge.js
   ```

3. Lancer `verification.sql` : toutes les lignes doivent afficher « OK ».

Réussi si p(95) < 1 s, moins de 1 % d'erreurs et exactement 50 commandes au scénario `stock`.
`Ctrl+C` arrête le test. Il s'arrête aussi tout seul au-delà de 20 % d'erreurs.
