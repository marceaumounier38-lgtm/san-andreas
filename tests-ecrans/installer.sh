#!/bin/bash
# À lancer une fois par Codespace : bash tests-ecrans/installer.sh
# Installe les deux navigateurs d'essai : Chromium (comme Android) et WebKit (le moteur de Safari, comme l'iPhone).
set -e
cd "$(dirname "$0")"
npm install --no-package-lock --no-fund --no-audit
npx playwright install --with-deps chromium webkit
echo "C'est prêt. Essai complet : node tests-ecrans/essai.js"
