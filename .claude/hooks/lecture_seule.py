"""Garde-fou du subagent relecteur-securite : bloque tout ce qui n'est pas de la lecture.

Claude Code lance ce script avant chaque Bash, Read ou Grep du relecteur.
Code de sortie 0 = autorisé, 2 = bloqué (le message est montré à Claude).
"""
import json
import shlex
import subprocess
import sys

SECRET = "cles-push"
GIT_LECTURE = {"status", "diff", "log", "show", "ls-files", "check-ignore", "rev-parse"}


def bloquer(raison):
    print("Bloqué : " + raison, file=sys.stderr)
    sys.exit(2)


def cle_dans_git():
    """Vrai si cles-push.txt est ajouté à git, ou présent dans un commit pas encore envoyé."""
    for commande in (["git", "ls-files", ":/cles-push.txt"],
                     ["git", "log", "--format=%h", "origin/main..HEAD", "--", ":/cles-push.txt"]):
        if subprocess.run(commande, capture_output=True, text=True).stdout.strip():
            return True
    return False


def verifier_bash(commande):
    # Ces caractères permettent d'enchaîner des commandes ou d'écrire dans un fichier
    if any(c in commande for c in ";|&<>`$\n\r\\"):
        bloquer("une seule commande git simple par appel, sans enchaînement ni redirection.")
    try:
        mots = shlex.split(commande)
    except ValueError:
        bloquer("commande illisible.")
    if mots[:2] == ["git", "--no-pager"]:
        del mots[1]
    if len(mots) < 2 or mots[0] != "git" or mots[1] not in GIT_LECTURE:
        bloquer("seules ces commandes git sont permises : " + ", ".join(sorted(GIT_LECTURE)) + ".")
    for mot in mots[2:]:
        # --output écrit un fichier, --ext-diff lance un programme, --no-index lit hors du dépôt
        if mot.startswith(("--ou", "--ext", "--no-i")):
            bloquer("option interdite : " + mot)
    # Demander si le fichier est suivi par git est permis, afficher son contenu ne l'est pas
    if SECRET in commande.lower() and mots[1] not in {"ls-files", "check-ignore", "status"}:
        bloquer("le contenu de cles-push.txt ne doit jamais être affiché.")
    # Un simple « git diff » afficherait aussi la clé si elle a été ajoutée par erreur
    if mots[1] in {"diff", "show"} or (mots[1] == "log" and "--name-status" not in mots):
        if cle_dans_git():
            bloquer("cles-push.txt est ajouté à git. Arrête la relecture : verdict rouge.")


def main():
    appel = json.load(sys.stdin)
    outil, entree = appel["tool_name"], appel["tool_input"]
    if outil == "Bash":
        verifier_bash(entree["command"])
    else:
        cibles = [entree.get(cle) or "" for cle in ("file_path", "path", "glob")]
        if any(SECRET in cible.lower() for cible in cibles):
            bloquer("cles-push.txt ne doit jamais être ouvert.")


try:
    main()
except Exception as erreur:  # en cas de doute, on bloque
    bloquer("vérification impossible (" + type(erreur).__name__ + ").")
