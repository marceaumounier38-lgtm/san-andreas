# CLAUDE.md — Appli « San Andreas » (nom de code NASDAS)

## Contexte
- Groupe de 25 élèves de l'École des Mines d'Alès (vrai nom : **San Andreas**, thème West Coast américain, couleurs coucher de soleil) candidat au futur bureau des élèves.
- L'appli sert pendant la **semaine de campagne, qui commence le 27 janvier 2027**, et doit tenir **~1000 utilisateurs** (toute l'école).
- Une étape obligatoire de la campagne est une **distribution gratuite de repas** : les utilisateurs gagnent des points avec des défis et des mini-jeux, et commandent des produits du menu.
- Nom affiché de l'appli : **San Andreas** (le titre est une image PNG, pas du texte).

## Façon de travailler avec moi
- Je suis élève ingénieur généraliste. J'ai des bases en Java et je suis plus à l'aise en Python. Le JavaScript et le SQL doivent m'être expliqués simplement.
- **Reste toujours objectif sur la faisabilité** : si une idée est trop compliquée ou risquée pour la date limite, dis-le clairement.
- **N'hésite pas à proposer des idées** pour rendre l'appli plus agréable.
- Réponds en français.
- Avant un `git push`, résume ce qui a changé. Si une étape demande une action dans Supabase (script SQL à lancer), dis-le explicitement et donne l'ordre.

## Stack technique
- **PWA en JavaScript** (site installable sur l'écran d'accueil), principalement dans `index.html`.
- **Supabase** pour la base de données et la logique : https://jtwucynbqumcsaqhmgnu.supabase.co (clé publishable dans `index.html`, à ne jamais remplacer par la clé secrète).
- **Hébergement sur GitHub Pages**. Je travaille dans **GitHub Codespaces** et je déploie avec `git add` / `commit` / `push`.
- Je teste sur **iPhone** (Safari / web app installée) et **Android** ; je dois avoir une expérience aussi identique que possible sur les deux.
- Fichiers d'installation PWA (manifest, icônes) déjà en place.
- Outil interne : `générateur-qr.html` pour générer les QR codes.

## Scripts SQL (déjà lancés dans Supabase, dans cet ordre)
1. `supabase_schema.sql` (comptes, défis, scores)
2. `correctifs_droits.sql` (droits de lecture)
3. `admin.sql` (espace admin ; toujours avant `suite.sql`, qui remplace `admin_stats`)
4. `defis.sql` (défis de TEST, à supprimer avant la campagne)
5. `jeux.sql` (mini-jeux) : **ne pas mettre dans le dépôt, il est public** (mots et formule du Wordle ; ignoré par `.gitignore`)
6. `suite.sql` (mosaïques cachées, admins hors classement)
7. `monnaie.sql` (dollars)
8. `equipes.sql` (équipes)
9. `menu.sql` (menu et commandes ; si relancé, relancer ensuite `livraison.sql`, `livraison2.sql` puis `livraison3.sql`)
10. `seuil_invaders.sql` (seuils de San Invaders ; toujours après `suite.sql`)
11. `livraison.sql` (lieu de livraison des commandes, lieu de travail des admins)
12. `livraison2.sql` (correction de la file d'attente par lieu)
13. `livraison3.sql` (adresses Exté, complément et position GPS)
14. `accueil.sql` (écran d'accueil en une seule requête) : **à lancer avant le push de l'appli**
15. `boutique.sql` (articles, avatar, avatar dans le classement et l'accueil) : **juste après `accueil.sql`, avant le push** ; si `accueil.sql` est relancé, relancer `boutique.sql` ensuite
16. `boutique2.sql` (avatar masculin ou féminin) : après `boutique.sql`, avant le push ; à relancer si `boutique.sql` est relancé
17. `repas_gratuits.sql` (prix des repas bloqué à 0) : après `menu.sql`, à relancer si `menu.sql` est relancé
18. `vss.sql` (contacts VSS) : après `admin.sql` ; relançable sans perdre les contacts
19. `code_oublie.sql` (un admin donne un nouveau code) : après `admin.sql` et `equipes.sql`, avant le push ; relançable. Lancé sur la vraie base le 22 décembre 2026, pas dans le projet test
20. `infos.sql` (annonces et programme) : après `admin.sql`, avant le push ; relançable sans perte. Lancé sur la vraie base le 22 décembre 2026, pas dans le projet test
21. `pause_commandes.sql` (ouvrir ou fermer les commandes) : après `menu.sql` et `admin.sql`, avant le push ; relançable. Lancé sur la vraie base le 22 décembre 2026, pas dans le projet test
22. `quartiers.sql` (guerre des quartiers) : après `jeux.sql`, `suite.sql` et `equipes.sql`, avant le push ; relançable sans perte. Lancé sur la vraie base le 22 décembre 2026, pas dans le projet test
23. `notifications.sql` (notifications push des annonces) : après `infos.sql` ; relançable sans perte. Lancé sur la vraie base le 22 décembre 2026 (Edge Function `notifier` déployée aussi), pas dans le projet test ; appli en ligne sur `main` depuis le 22 décembre 2026. À lancer avant les scripts de remise à zéro, qui lisent ses tables
24. `notifications_commandes.sql` (commande prête ou annulée) : après `notifications.sql` et `menu.sql` ; relançable sans perte. Recoller ensuite `supabase/functions/notifier/index.ts` dans Supabase. Lancé sur la vraie base le 22 décembre 2026 (`notifier` à jour aussi), pas dans le projet test
25. `liste.sql` (membres de la liste, responsables des livraisons) : après `admin.sql` et `livraison.sql`, avant le push ; relançable sans perte. Lancé sur la vraie base le 22 décembre 2026, pas dans le projet test
26. `points_mosaiques.sql` (points réglables pour chaque mosaïque) : après `admin.sql` et `suite.sql`, avant le push de l'appli ; relançable sans perte, à relancer si `admin.sql` ou `suite.sql` est relancé. Lancé sur la vraie base le 26 décembre 2026, pas dans le projet test

Ne jamais relancer `monnaie.sql` seul : il remettrait l'ancien calcul du solde (relancer alors `menu.sql` et la suite).

**Remise à zéro avant l'ouverture** (ne font pas partie de la liste ci-dessus) : `remise_a_zero_apercu.sql` (ne modifie rien), puis `remise_a_zero.sql` (**efface définitivement** les comptes joueurs et toutes les données de test ; garde les admins, vrais défis, menu, boutique, programme, contacts VSS, membres de la liste et responsables). Le second refuse de se lancer sans remplacer `NON` par `EFFACER`, sans compte admin, ou après le 27 janvier 2027 à 8 h. Ne jamais les lancer à ma place ni enregistrer `EFFACER` dans le dépôt. Si une nouvelle table contient des données de joueurs, l'ajouter à ces deux scripts.

Tout nouveau changement de base passe par un nouveau script SQL séparé, sans modifier les anciens.

## Fonctionnalités en place
- **Comptes** : pseudo unique + code à 4 chiffres. Inscription, connexion et déconnexion fonctionnent.
- **Code oublié** : lien sur l'écran de connexion ; un admin cherche le pseudo (onglet Admin), vérifie l'identité, puis Supabase tire un nouveau code au hasard, affiché une seule fois. Impossible sur un compte admin. Journal dans la table `codes_changes`. Le suffixe du mot de passe est écrit dans `index.html` et `code_oublie.sql` : ils doivent rester identiques.
- **Accueil** : derniers défis, score du joueur et solde en dollars.
- **Annonces** : bandeau jaune en haut de l'accueil, publié depuis l'onglet Admin, avec une durée. Lues à l'ouverture et au retour dans l'appli (gardées 1 minute). Notification push en option.
- **Notifications push** (en ligne depuis le 22 décembre 2026 ; reçues appli fermée sur un vrai téléphone) : proposées à la fin de l'inscription (après l'avatar) et une fois par téléphone après une connexion, ou menu à 3 tirets > Paramètres > Notifications ; case « Envoyer aussi en notification » dans l'écran Annonces. Fichiers : `notifications.js`, `sw.js` (ne garde aucun fichier en cache, exprès), Edge Function `supabase/functions/notifier/index.ts` (« Verify JWT » désactivé : la base vérifie que l'appelant est admin). Envoi par groupes de 100 toutes les 15 s, l'admin garde l'appli ouverte. iPhone : iOS 16.4 minimum et appli installée. Clé privée dans les secrets Supabase et `cles-push.txt` (ignoré par git) : **ne jamais la publier**. Changer les clés oblige tout le monde à se réabonner. Essai sur téléphone : `bash essai-telephone.sh`.
- **Notifications de commande** (en ligne et testées à deux le 22 décembre 2026) : le joueur est prévenu quand un admin touche « Prête » ou « Annuler » (seulement ces deux cas, décidé le 22 décembre 2026), une seule fois par statut. L'appui ouvre « Mes commandes ». Un échec ne bloque jamais la commande. Consigne au groupe : « Prête » = on part livrer.
- **Programme de la semaine** (menu à 3 tirets) : événements par jour, « En ce moment » ou « À suivre » sur l'accueil. Un événement est **masqué par défaut** : cocher « Visible par les joueurs » pour le publier. Heures toujours en heure de Paris. **Ne pas écrire les vrais événements dans le dépôt, il est public.**
- **Barre du bas fixe** : Défis, Accueil, Jeux, Musique (+ Admin pour les admins). Elle doit rester fixe sur iPhone (bug déjà corrigé quand elle sautait à chaque changement d'onglet, puis quand un espace apparaissait en dessous : à surveiller).
- **Défis** : créés par un admin. Un scan de QR code permet soit de **commencer** un défi, soit de le **valider** (ce qui donne les points).
  - Barème : facile = 10, moyen = 25, difficile = 50, très difficile = 100 points.
  - Anti-fraude : certains QR codes ne sont montrés que par un membre du groupe.
- **« Mission accomplie »** : écran de fête quand un défi ou une mosaïque est validé (titre gothique, points qui défilent, confettis, vibration sur Android). L'air est original et joué en code : ne pas utiliser les sons de GTA (droits d'auteur). Pas de son si le QR code est ouvert avec l'appareil photo du téléphone.
- **Mosaïques cachées (« Invaders cachés »)** : QR codes cachés sur le campus, absents de l'onglet Défis, **50 points pour une petite, 15 pour une grande** (décidé le 26 décembre 2026, 675 points au total ; réglable mosaïque par mosaïque dans l'espace admin, calculé par Supabase), scannables une seule fois par personne. Ce sont des bonus, peu nombreux par rapport aux défis.
- **Classement** : les **admins n'apparaissent pas**.
- **Espace admin** : créer, modifier et désactiver les défis, voir les QR codes, statistiques.
- **Mini-jeux** (moins de points que les défis, scores arrondis, **5 points maximum**) :
  - **Wordle** sur le vocabulaire West Coast (mots anglais).
  - **San Invaders** : un vrai jeu de tir type Space Invaders en pixel art rétro. Seuils : 350 = 1 pt, 600 = 2, 1000 = 3, 1500 = 4, 2000 = 5.
- **Monnaie « dollars »** : séparée du classement, **100 points = 1 dollar**.
- **Menu à 3 tirets** (en haut) : Menu, Programme, Boutique, Équipes, Quartiers, Classement, Aide VSS, La liste, Paramètres (Notifications et Se déconnecter).
- **Boutique + avatar** : personnage en pixel art en pied, dessiné en code dans `avatar.js` (aucune image). 6 articles : lunettes 0,10 $, bandana 0,20 $, casquette 0,30 $, baskets 0,50 $, maillot de basket à la couleur de l'équipe 0,80 $, jean 1,20 $ (prix provisoires). Peau, coiffure et tenue de départ gratuites. À l'inscription, le joueur choisit son équipe puis son avatar (masculin ou féminin, 4 teintes de peau, coiffure). On essaie avant d'acheter. La tête de l'avatar est dans le classement et dans le rond en haut à droite, qui ouvre la boutique.
- **Repas** : toujours gratuits (plus de champ prix dans l'espace admin), les dollars ne servent qu'à la boutique.
- **Équipes** (5) : Las Villas (rose), Las Pinedas (rouge), Las Sdbas (vert), Las Clavieras (bleu), Las Extéas (violet). Popup pour en rejoindre une après l'inscription, ou via le menu.
- **Guerre des quartiers** (menu à 3 tirets > Quartiers) : carte dessinée en code dans `quartiers.js`, un territoire en jeu par jour : Clavières, Croupillac, Basse Meuh Ouest, Basse Meuh Est, Pinède (du 27 au 31 janvier 2027). La meilleure moyenne de points par joueur actif gagne, avec 10 joueurs actifs minimum. La journée est figée à la première ouverture de la carte après minuit. À la fin : le plus de territoires, puis la meilleure moyenne de la semaine. Dates, minimum et remise à zéro : voir le début de `quartiers.sql`. La récompense sera donnée hors de l'appli.
- **Menu (repas)** : l'admin ajoute les articles, les utilisateurs commandent et Supabase suit les commandes en direct. Certains **articles sont cachés** et ne deviennent visibles qu'à partir d'un certain nombre de points (seuil à définir).
- **Pause des commandes** : bouton admin dans l'écran Menu (« Mettre les commandes en pause », avec un message). Vaut pour tous les lieux et tout le monde, admins compris ; bloqué côté Supabase par un déclencheur sur `commandes`. Les commandes déjà passées continuent.
- **Livraison des commandes** : le joueur choisit Pinède ou Basse Meuh (+ numéro d'appartement) ou Exté (+ adresse complète). Chaque admin choisit son lieu de travail dans « File d'attente » et ne voit que les commandes de ce lieu (plus celles en cours sans lieu).
- **Adresses Exté** : Alès et les 6 communes qui la touchent. Suggestions de la Base Adresse Nationale (data.geopf.fr, gratuit, sans clé), jamais obligatoires. L'admin a des liens Google Maps, Plans et Waze.
- **Aide VSS** (menu à 3 tirets) : contacts des responsables de la soirée (appel ou SMS en un appui) et numéros nationaux (17, 114, 15, 3919). Les admins gèrent la liste sur cet écran. Copie gardée sur le téléphone en cas de coupure réseau. **Ne jamais écrire les vrais noms ou numéros dans le dépôt, il est public.**
- **La liste** (menu à 3 tirets ; en ligne et testée à deux le 22 décembre 2026) : prénoms ou surnoms et rôles des membres, gérés par les admins sur cet écran. Les numéros n'y sont montrés qu'aux admins. Un admin choisit le **responsable de chaque lieu** : son numéro (SMS, appel) apparaît dans « Mes commandes », seulement pour un joueur qui a une commande en cours dans ce lieu (tri fait par Supabase). **Ne jamais écrire les vrais noms ou numéros dans le dépôt, il est public.**
- **Musique** (barre du bas) : lecteur dans `musique.js`, avec un mini-lecteur au-dessus de la barre du bas. L'onglet reste caché tant que la liste `MORCEAUX` est vide. **Le dépôt est public : n'ajouter les MP3 que le jour de leur sortie.**
- L'écran de connexion contient une ligne qui recommande d'utiliser l'appli en web app (ajoutée à l'écran d'accueil).

## Reste à faire
**Décidé le 22 décembre 2026 : pause sur les nouveautés.** Priorités : vrais défis et QR codes, offre Supabase payante et test à 1000 (vers le 5 janvier), essai à 25 (vers le 15 janvier).
- [x] (Accepté le 22 décembre 2026) GitHub Student Developer Pack : en principe 90 h de Codespace par mois au lieu de 60 sur ma machine à 2 cœurs.
- [ ] **Adresse du site, à décider avec le groupe début janvier 2027** : l'adresse actuelle (`….github.io/san-andreas/`) affiche mon nom. **À régler avant d'imprimer les QR codes** (ils contiennent l'adresse) et avant l'essai à 25.
  - Choix : nom de domaine (environ 5 à 10 € par an, conseil de Claude, ex. `san-andreas-ales.fr`, qui semblait libre le 22 décembre 2026) ou organisation GitHub gratuite (`san-andreas-ales.github.io`).
  - Ensuite : DNS et GitHub Pages, attendre le HTTPS, puis tester installation, QR code et notification sur iPhone et Android, et le Wi-Fi de l'école (un domaine neuf peut être bloqué).
  - Sur les téléphones déjà équipés : réinstaller l'appli depuis la nouvelle adresse, se reconnecter et réactiver les notifications.
- [ ] **RAPPEL : tester le scan des mosaïques sur papier** (reporté le 24 décembre 2026 : plus d'encre dans mon imprimante). À faire dès que possible, au plus tard début janvier 2027 ; me le rappeler tant que ce n'est pas fait.
  - **Choix du 26 décembre 2026 : on part sur la reconnaissance du dessin**, QR code en plan B jusqu'au résultat. Essai sur écran déjà fait, très bon résultat (dit par moi, chiffres non notés) : il ne reste que le papier, puis les vrais carreaux.
  - Si c'est validé : dessins dans une table Supabase illisible par les joueurs, comparaison faite par Supabase et non par le téléphone, script SQL des dessins ignoré par git comme `jeux.sql`.
  - Imprimer les pages 3, 6 et 17 de `essai-mosaiques/selection-a-imprimer.pdf`, en couleur, puis lancer `bash essai-mosaiques/lancer.sh` (port 8090 en Public, à remettre en Private après).
  - Environ 20 scans par dessin, sur iPhone **et** Android, puis coller les résultats à Claude.
  - Ensuite : une mosaïque en vrais carreaux début janvier, et décision vers le 10 janvier : au moins 95 % de réussite et aucune confusion, sinon QR code.
  - `essai-mosaiques/` est ignoré par git, exprès : **ne jamais publier les dessins ni les lieux dans le dépôt, il est public.**
- [ ] Saisir les 25 membres et les responsables de chaque lieu dans l'appli (☰ > La liste), avec l'accord de ceux qui donnent leur numéro.
- [ ] Prévenir le groupe : activer les notifications (☰ > Paramètres), et « Prête » = on part livrer.
- [x] (Fait le 22 décembre 2026) Tester une commande avec livraison sur le vrai Supabase (compte joueur, puis compte admin).
- [ ] Supprimer les sons de test : `musique/test1.mp3`, `musique/test2.mp3` et leurs deux lignes dans `musique.js`.
- [ ] **Remplacer le script de remise à zéro enregistré dans Supabase** par la version du 22 décembre 2026 avec les notifications.
- [ ] Test à 1000 joueurs : ajouter le pic d'ouverture de l'appli après une notification (groupes de 100 toutes les 15 s).
- [ ] **Remise à zéro** (scripts écrits le 22 décembre 2026, testés sur une base jetable seulement ; aperçu vérifié sur la vraie base, remise à zéro enregistrée dans Supabase mais pas lancée) : répéter dans le projet test, vérifier que tout le groupe est admin, puis lancer sur la vraie base juste avant l'ouverture. Supprime aussi les défis de test (`defis.sql`). Vérifier ensuite le stock du menu.
- [ ] **Aide VSS** (en ligne depuis le 21 décembre 2026) : avant chaque soirée, n'afficher que les responsables joignables ; supprimer les numéros après la campagne (données personnelles).
- [ ] Supprimer les numéros des membres (`membres`) après la campagne (données personnelles ; la remise à zéro les garde).
- [ ] Supprimer les adresses de livraison après la campagne (données personnelles).
- [ ] Vérifier que la carte « Invaders cachés » s'affiche bien (elle ne s'affichait pas chez moi).
- [ ] Définir le seuil de points des articles cachés du menu.
- [ ] **Test de charge** : paliers 50 et 200 réussis, **paliers 600 et 1000 échoués** : mémoire insuffisante sur l'offre gratuite, à refaire sur une machine payante (voir la section « Test de charge »).
- [ ] Monter les limites d'inscription sur la **vraie base** avant le 27 janvier (Authentication > Rate Limits : inscriptions 1000, jetons 2000), puis les baisser après le lancement.
- [ ] **Prix de la boutique** : à fixer avec les collègues (Table Editor > `boutique_articles` > `prix`, en points). Tester ensuite sur iPhone et Android.
- [ ] **Guerre des quartiers** : pour l'essai à 25, baisser `min_actifs`, puis tout remettre à zéro (commandes au début de `quartiers.sql`).
- [ ] Jeu type **pastèque** (« QS watermelon »), à faire en dernier.
- [ ] Écrire les **vrais défis** et **imprimer les QR codes**. Je les saisirai directement dans l'appli avec mes collègues ; le délai me paraît large (décidé le 22 décembre 2026).
  - À décider avec eux : idées et lieux, nombre de défis (conseil de Claude : 20 à 30, plus les 17 mosaïques cachées), nombre de membres disponibles chaque jour pour montrer les QR codes de validation.
  - **Ne jamais écrire les vrais défis dans le dépôt, il est public** : les créer directement dans l'espace admin.
- [ ] **Offre Supabase Pro, vers le 5 janvier 2027** (25 $ par mois, dont 10 $ de crédit machine) : choisir **Small (2 Go)** à part pour chaque projet, soit environ 30 $ le mois pour la vraie base seule, hors taxes. Le « Spend Cap » ne couvre pas les machines : supprimer `san-andreas-test` dès le palier 1000 réussi. Repasser en gratuit après la campagne, avant le renouvellement (vers le 5 février).
- [ ] (Idée à étudier) Capacitor pour transformer la web app en vraie application.

## Test de charge (état au 21 décembre 2026)
- Fichiers et commandes : dossier `tests-charge/` (voir son `README.md`). Uniquement sur le projet Supabase `san-andreas-test`, jamais sur la vraie base.
- Offre Supabase gratuite (0,5 Go de mémoire). Critères : 95 % des réponses en moins de 1 s, moins de 1 % d'erreurs, exactement 50 commandes au scénario `stock`.

| 95 % des réponses en moins de | 50 joueurs | 200 joueurs |
|---|---|---|
| Inscriptions | 0,14 s | 0,13 s |
| Ouverture de l'appli | 0,08 s | 0,07 s |
| Rush repas | 0,08 s | 0,16 s (pire réponse : 4,1 s, sur « Mes commandes ») |
| Usage mélangé | 0,08 s | 0,07 s |
| Stock limité (200 clics en même temps) | non testé | **1,35 s : critère non tenu**, mais 50 commandes exactement |
| Erreurs | 0 | 0 |
| `verification.sql` | tout OK | tout OK |
| Processeur maximum | 21,44 % | 34,12 % |
| Swap maximum | 355 Mo (350 avant le test) | 431,52 Mo (315 après le test) |

- **Palier 1000 (avant allègement)** : inscriptions (95 % en moins de 0,16 s) et rush repas (0,06 s, 300 commandes) sans erreur. **Usage mélangé échoué** : après une dizaine de minutes, la base a cessé de répondre environ 8 minutes (8,7 % d'erreurs), puis est revenue seule. Données intactes (`verification.sql` tout OK). Maximums : processeur 88,64 %, swap 629 Mo, Disk IO 0,9 %. Cause probable : machine gratuite trop petite.
- **Allègement** : accueil en 1 requête au lieu de 7 (`accueil.sql`), défis, classement et équipes gardés quelques secondes à quelques minutes dans l'appli (fonction `garder`), suivi des commandes toutes les 15 s au lieu de 8.
- **Palier 1000 refait avec l'appli allégée (19 décembre, 15 h 20)** : encore échoué. Blocage à 15 h 31, 20 % de requêtes sans réponse, arrêt automatique ; la base revient seule 2 minutes après. `verification.sql` tout OK. `ouverture` (complet) et `stock` restent à faire à 1000.
- **Cause très probable : manque de mémoire vive.** La machine gratuite n'a qu'environ 410 Mo, déjà dépassés au repos (plus de 500 Mo de swap). Pendant le blocage, le processeur passe jusqu'à 80 % de son temps à attendre le disque (IOwait). Logs Postgres : ni redémarrage, ni « out of memory », ni « too many connections » (8 à 15 connexions). Les erreurs `participations_pkey` viennent des doubles scans volontaires du test.
- **Palier 600 (21 décembre, offre gratuite, base identique à la vraie)** : échoué, 2 scénarios réussis sur 5. `verification.sql` tout OK.

  | Scénario | 95 % des réponses en moins de | Erreurs | Résultat |
  |---|---|---|---|
  | `lancement` | 4,81 s (pire : 26,6 s) | 0 | échoué (trop lent) |
  | `ouverture` | 0,09 s | 0 | réussi |
  | `rush` | 0,09 s | 0 (180 commandes) | réussi |
  | `melange` (15 min) | 30 s (délai maximum) | 6,82 % | **échoué** |
  | `stock` | 2,66 s | 0 (50 commandes exactement) | stock exact, critère de temps non tenu |

  Maximums : processeur 99 %, IOwait 88 %, swap 549 Mo (519 avant le test). Seulement 15 requêtes par seconde en moyenne pendant `melange` : la machine est très probablement en cause, pas l'appli. La limite de l'offre gratuite est entre 200 et 600 joueurs actifs en même temps : ne pas y faire la campagne, ni y refaire de tests.
- **Avant le palier 1000** : lancer dans le projet test, dans cet ordre, `code_oublie.sql`, `infos.sql`, `pause_commandes.sql`, `quartiers.sql`, `notifications.sql`, `notifications_commandes.sql`, `liste.sql` et `points_mosaiques.sql`. Ajouter dans `charge.js` les requêtes `infos` (ouverture de l'accueil), `guerre_etat` (carte des quartiers), `push_abonner` (une fois par jour et par téléphone abonné) et `mes_responsables` (« Mes commandes », au plus une fois par minute).
- Sous 1000 joueurs, `melange` ne dure que 5 minutes par défaut : ajouter `-e DUREE_MIN=15`, car le blocage arrive après une dizaine de minutes.
- **Pour reprendre** : refaire `melange`, `ouverture` et `stock` à 1000 joueurs sur une machine payante (d'abord Small, 2 Go) avant de s'y fier pour la campagne. `accueil.sql`, `boutique.sql` et `boutique2.sql` sont lancés sur la vraie base (21 décembre) ; ces trois scripts, `repas_gratuits.sql` et `vss.sql` sont aussi lancés dans le projet test (21 décembre). L'appli allégée est en ligne sur `main` depuis le 21 décembre 2026, avant le palier 1000.
- Le Codespace plafonne à environ 1000 connexions ouvertes : au-delà de 500 joueurs, `charge.js` fait jouer 2 joueurs par connexion.
- Non couverts par ce test : le Wi-Fi de l'école, les téléphones et la recherche d'adresse de l'IGN. Prévoir un essai réel à 25 vers le 15 janvier.

## Points d'attention
- En cas d'erreur `git push` « non-fast-forward » : faire d'abord `git pull --rebase`, puis recommencer le push.
- La logique sensible (attribution des points, scans uniques, statut admin) doit être protégée côté Supabase (règles RLS / fonctions), pas seulement dans le JavaScript.
- Après une modification de `index.html`, d'un fichier `.js` de l'appli ou d'une fonction SQL qu'elle appelle, lance le subagent `testeur-ecrans` et montre-moi son verdict avant la mise en ligne. S'il est 🔴, ne pousse pas sans mon accord. Il utilise une fausse base (`tests-ecrans/`), jamais la vraie. Nouvel écran ou nouvelle fonction Supabase : ajoute son essai dans `tests-ecrans/essai.js` et sa réponse dans `tests-ecrans/fausse-base.js`, sans vrai nom, numéro ni défi.
