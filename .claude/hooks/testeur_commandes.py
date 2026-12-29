"""Garde-fou du subagent testeur-ecrans : il peut lancer l'outil d'essai, chercher un texte et lire git.

Claude Code lance ce script avant chaque Bash, Read ou Grep du testeur.
Code de sortie 0 = autorisé, 2 = bloqué (le message est montré à Claude).
"""
import json
import shlex
import subprocess
import sys

SECRETS = ("cles-push", "jeux.sql", "essai-mosaiques")
ESSAI = ["node", "tests-ecrans/essai.js"]
GIT_LECTURE = {"status", "diff", "log", "show"}


def bloquer(raison):
    print("Bloqué : " + raison, file=sys.stderr)
    sys.exit(2)


def verifier_grep(commande, mots):
    """« grep -n "texte" index.html » : des fichiers nommés un par un, jamais tout un dossier."""
    if any(mot.startswith("-") and mot not in {"-n", "-i", "-E", "-F", "-c"} for mot in mots[1:]):
        bloquer("options de grep permises : -n, -i, -E, -F, -c.")
    # Sans guillemets, « * » serait remplacé par tous les noms de fichiers, même privés
    if any(c in mot for mot in shlex.split(commande, posix=False) if mot[0] not in "\"'" for c in "*?[{~"):
        bloquer("mets le texte cherché entre guillemets et nomme chaque fichier.")
    if any(secret in commande.lower() for secret in SECRETS):
        bloquer("ce fichier est privé, le testeur n'en a pas besoin.")


def verifier_bash(commande):
    # Ces caractères permettent d'enchaîner des commandes ou d'écrire dans un fichier
    if any(c in commande for c in ";|&<>`$\n\r\\"):
        bloquer("une seule commande simple par appel, sans enchaînement ni redirection.")
    try:
        mots = shlex.split(commande)
    except ValueError:
        bloquer("commande illisible.")
    if mots[:2] == ESSAI or commande.strip() == "ls tests-ecrans/captures":
        return
    if mots and mots[0] == "grep":
        verifier_grep(commande, mots)
        return
    if len(mots) < 2 or mots[0] != "git" or mots[1] not in GIT_LECTURE:
        bloquer("seulement « node tests-ecrans/essai.js … », grep, « ls tests-ecrans/captures » ou git " + ", ".join(sorted(GIT_LECTURE)) + ".")
    # --output écrit un fichier, --ext-diff lance un programme, --no-index lit hors du dépôt
    if any(mot.startswith(("--ou", "--ext", "--no-i")) for mot in mots[2:]):
        bloquer("option git interdite.")
    # Fichiers privés ajoutés à git par erreur : « git diff » afficherait leur contenu
    prives = [":/cles-push.txt", ":/jeux.sql", ":/essai-mosaiques"]
    suivis = subprocess.run(["git", "ls-files", *prives], capture_output=True, text=True, check=True).stdout.strip()
    if suivis and mots[1] != "status":
        bloquer("un fichier privé est ajouté à git (" + suivis.replace("\n", ", ") + "). Préviens tout de suite : il ne doit pas être publié.")


def main():
    appel = json.load(sys.stdin)
    outil, entree = appel["tool_name"], appel["tool_input"]
    if outil == "Bash":
        verifier_bash(entree["command"])
    else:
        cibles = [entree.get(cle) or "" for cle in ("file_path", "path", "glob")]
        if any(secret in cible.lower() for cible in cibles for secret in SECRETS):
            bloquer("ce fichier est privé, le testeur n'en a pas besoin.")


try:
    main()
except Exception as erreur:  # en cas de doute, on bloque
    bloquer("vérification impossible (" + type(erreur).__name__ + ").")
