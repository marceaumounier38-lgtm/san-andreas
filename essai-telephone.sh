#!/bin/bash
# Montre l'appli de la branche en cours sur un téléphone, sans la mettre en ligne sur GitHub Pages.
# Copie seulement les fichiers de l'appli dans un dossier à part : ni les scripts SQL, ni jeux.sql, ni les clés ne sont exposés.
# Lancer : bash essai-telephone.sh     Arrêter : Ctrl + C
cd "$(dirname "$0")" || exit 1
dossier=$(mktemp -d)
trap 'rm -rf "$dossier"' EXIT
cp index.html ./*.js manifest.json ./*.png ./*.PNG "$dossier"/
cp -r musique "$dossier"/ 2>/dev/null
echo "Onglet PORTS de Codespaces > port 8080 > clic droit > Port Visibility > Public."
echo "Ouvre ensuite cette adresse sur le téléphone :"
echo "https://${CODESPACE_NAME}-8080.${GITHUB_CODESPACES_PORT_FORWARDING_DOMAIN:-app.github.dev}/"
python3 -m http.server 8080 --directory "$dossier"
