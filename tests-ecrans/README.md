# Essai des écrans

Ouvre l'appli dans un faux iPhone et un faux Android, touche les boutons comme un joueur puis comme un admin, et vérifie que tout répond. Supabase est remplacé par une **fausse base** (`fausse-base.js`) : la vraie n'est jamais contactée.

1. Une seule fois par Codespace : `bash tests-ecrans/installer.sh`
2. Dans Claude Code : `@agent-testeur-ecrans vérifie mes derniers changements`

Sans Claude : `node tests-ecrans/essai.js` (tout), `--seulement menu` (une partie), `--liste` (noms des essais). Les captures sont dans `tests-ecrans/captures/`, ignoré par git.

**Ce que l'essai ne voit pas** : les scripts SQL (droits, calcul des points), l'installation sur l'écran d'accueil, les notifications reçues, la lecture d'un QR code par la vraie caméra, la lenteur du réseau. Un essai sur un vrai téléphone reste nécessaire.

Le dépôt est public : pas de vrai nom, numéro, défi ou mot du Wordle dans ces fichiers.
