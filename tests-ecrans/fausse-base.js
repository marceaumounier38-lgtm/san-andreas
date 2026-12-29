// Fausse base : répond à l'appli à la place de Supabase, avec des données inventées.
// Rien n'est envoyé sur Internet. Le dépôt est public : ne mets ici ni vrai nom, ni vrai numéro, ni vrai défi.
//
// Nouvelle fonction dans Supabase ? Ajoute une ligne dans FONCTIONS : nom, puis ce que renvoie la vraie fonction
// (mêmes noms de champs que dans son script SQL). « b » est la fausse base, « p » les paramètres envoyés par l'appli.
const fs = require("fs");
const path = require("path");

const MOI = "00000000-0000-4000-8000-000000000001";
const AUTRE = "00000000-0000-4000-8000-000000000002";
const JETON_DEFI = "a".repeat(32), JETON_MOSAIQUE = "b".repeat(32);
const dansHeures = h => new Date(Date.now() + h * 3600e3).toISOString();
const jourParis = n => new Date(Date.now() + n * 86400e3).toLocaleDateString("sv-SE", { timeZone: "Europe/Paris" });
const ok = { statut: "ok" };

class FausseBase {
  constructor(role) {
    this.role = role;              // "joueur", "admin" ou "nouveau" (vient de s'inscrire)
    this.appels = [];              // tout ce que l'appli a demandé : [{ nom, p }]
    this.pannes = new Set();       // fonctions qui doivent répondre une erreur
    const nouveau = role === "nouveau";
    this.admin = role === "admin";
    this.pseudo = this.admin ? "AdminTest" : nouveau ? "NouveauTest" : "JoueurTest";
    this.equipe = nouveau ? null : 4;
    this.avatar = nouveau ? {} : { teint: "1", genre: "m", coiffure: "courte" };
    this.score = nouveau ? 0 : 235;
    this.solde = this.score;
    this.possede = new Set();
    this.cuisine = { ouvertes: true, message: "" };
    this.lieuAdmin = null;
    this.essaisWordle = [];
    this.annonces = [{ id: 1, texte: "Annonce de test", fin: dansHeures(2) }];
    this.programme = [
      { id: 1, titre: "Événement en cours", lieu: "Lieu de test", description: "Détails de test", debut: dansHeures(-1), fin: dansHeures(1), visible: true },
      { id: 2, titre: "Événement suivant", lieu: "", description: "", debut: dansHeures(26), fin: null, visible: true }
    ];
    if (this.admin) this.programme.push({ id: 3, titre: "Événement masqué", lieu: "", description: "", debut: dansHeures(50), fin: null, visible: false });
    this.commandes = nouveau ? [] : [
      { id: 41, pseudo: "JoueurA", nom_item: "Burger de test", prix: 0, statut: "en_attente", created_at: dansHeures(-0.2), updated_at: dansHeures(-0.2), lieu: "pinede", adresse: "12", complement: null, lat: null, lon: null, devant: 2 },
      { id: 40, pseudo: "JoueurB", nom_item: "Soda de test", prix: 0, statut: "servie", created_at: dansHeures(-1), updated_at: dansHeures(-0.9), lieu: "pinede", adresse: "12", complement: null, lat: null, lon: null }
    ];
  }

  // Ce que l'appli reçoit quand elle appelle une fonction : { code, corps }
  fonction(nom, p) {
    this.appels.push({ nom, p });
    if (this.pannes.has(nom)) return { code: 500, corps: { code: "XX000", message: "panne simulée" } };
    if (!Object.hasOwn(FONCTIONS, nom)) return null;
    if (nom.startsWith("admin_") && !this.admin) return { code: 400, corps: { code: "P0001", message: "reserve_admin" } };
    return { code: 200, corps: FONCTIONS[nom](this, p) ?? null };
  }

  table(nom, recherche) {
    if (!Object.hasOwn(TABLES, nom)) return null;
    return { code: 200, corps: TABLES[nom](this, recherche) };
  }

  session(pseudo) {
    const b64 = o => Buffer.from(JSON.stringify(o)).toString("base64url");
    const fin = Math.floor(Date.now() / 1000) + 86400;
    const user = { id: MOI, aud: "authenticated", role: "authenticated", email: pseudo.toLowerCase() + "@sanandreas.app",
      app_metadata: {}, user_metadata: { pseudo }, identities: [], created_at: dansHeures(-48) };
    return { access_token: [b64({ alg: "HS256", typ: "JWT" }), b64({ sub: MOI, exp: fin, role: "authenticated" }), "faux"].join("."),
      token_type: "bearer", expires_in: 86400, expires_at: fin, refresh_token: "faux", user };
  }
}

const EQUIPES = [
  { id: 1, nom: "Las Villas", couleur: "#FF5CA8" }, { id: 2, nom: "Las Pinedas", couleur: "#E02B3E" },
  { id: 3, nom: "Las Sdbas", couleur: "#35B56A" }, { id: 4, nom: "Las Clavieras", couleur: "#3C7BE0" },
  { id: 5, nom: "Las Extéas", couleur: "#8E55D9" }
];
const DEFIS = [
  { id: 1, titre: "Défi facile de test", description: "Description de test", difficulte: "facile", points: 10, duree_min_secondes: 0, qr_token: JETON_DEFI, actif: true, commences: 4, valides: 3 },
  { id: 2, titre: "Défi moyen de test", description: "", difficulte: "moyen", points: 25, duree_min_secondes: 60, qr_token: "c".repeat(32), actif: true, commences: 2, valides: 0 },
  { id: 3, titre: "Défi très difficile de test", description: "", difficulte: "tres_difficile", points: 100, duree_min_secondes: 0, qr_token: "d".repeat(32), actif: true, commences: 0, valides: 0 }
];
const MOSAIQUE = { id: 9, titre: "Mosaïque de test", description: "", difficulte: "mosaique", points: 50, duree_min_secondes: 0, qr_token: JETON_MOSAIQUE, actif: true, commences: 0, valides: 0 };
const MENU = [
  { id: 1, nom: "Burger de test", description: "Description de test", categorie: "plat", prix: 0, stock: 3, score_min: 0, actif: true, commandes: 7 },
  { id: 2, nom: "Soda de test", description: "", categorie: "boisson", prix: 0, stock: null, score_min: 0, actif: true, commandes: 2 },
  { id: 3, nom: "Dessert épuisé", description: "", categorie: "dessert", prix: 0, stock: 0, score_min: 0, actif: true, commandes: 9 },
  { id: 4, nom: "Plat secret", description: "", categorie: "plat", prix: 0, stock: 10, score_min: 200, actif: true, commandes: 0 }
];
const BOUTIQUE = [["Lunettes noires", "lunettes", 10, "lunettes"], ["Bandana", "chapeau", 20, "bandana"], ["Casquette SA", "chapeau", 30, "casquette"],
  ["Baskets blanches", "chaussures", 50, "baskets"], ["Maillot de basket", "haut", 80, "maillot"], ["Jean", "pantalon", 1200, "jean"]]
  .map(([nom, categorie, prix, visuel], i) => ({ id: i + 1, nom, categorie, prix, visuel }));
// Numéros en 06 39 98 : réservés aux œuvres de fiction, ils n'appartiennent à personne
const MEMBRES = [
  { id: 1, nom: "Membre A", role: "Rôle de test", telephone: "0639980001", visible: true },
  { id: 2, nom: "Membre B", role: "", telephone: null, visible: true },
  { id: 3, nom: "Membre masqué", role: "", telephone: null, visible: false }
];
const CONTACTS = [
  { id: 1, nom: "Contact A", role: "Rôle de test", telephone: "0639980002", actif: true },
  { id: 2, nom: "Contact masqué", role: "", telephone: "0639980003", actif: false }
];

const commander = (b, p, lieu, adresse) => {
  if (!b.cuisine.ouvertes) return { statut: "inconnu" };
  const article = MENU.find(m => String(m.id) === p.p_item_id);
  if (!article) return { statut: "inconnu" };
  b.commandes.unshift({ id: 42, pseudo: b.pseudo, nom_item: article.nom, prix: 0, statut: "en_attente", created_at: dansHeures(0),
    updated_at: dansHeures(0), lieu, adresse, complement: null, lat: null, lon: null, devant: 0 });
  return { statut: "ok", commande_id: 42, nom: article.nom };
};

const FONCTIONS = {
  // Accueil, jeux et classement
  accueil: b => ({ pseudo: b.pseudo, score: b.score, is_admin: b.admin, equipe_id: b.equipe, avatar: b.avatar,
    defis: b.role === "nouveau" ? 0 : 1, solde: b.solde, rang: b.admin ? null : b.role === "nouveau" ? 60 : 2, equipes: EQUIPES }),
  infos: b => ({ annonces: b.annonces, programme: b.programme }),
  mosaiques_stats: () => ({ trouvees: 2, total: 17, points_min: 15, points_max: 50 }),
  guerre_etat: () => ({ aujourdhui: jourParis(0), min_actifs: 10,
    jours: ["clavieres", "croupillac", "basse_meuh_ouest", "basse_meuh_est", "pinede"].map((territoire, i) =>
      ({ numero: i + 1, territoire, jour: jourParis(i - 2), fige: i < 2, equipe_id: i < 2 ? i + 1 : null, moyenne: i < 2 ? 21.4 : null })),
    direct: [{ equipe_id: 4, actifs: 12, moyenne: 18.5 }, { equipe_id: 1, actifs: 3, moyenne: 30 }],
    bilan: EQUIPES.map((e, i) => ({ equipe_id: e.id, territoires: i < 2 ? 1 : 0, moyenne: 10 - i })) }),
  scanner_defi: (b, p) => p.p_token === JETON_MOSAIQUE ? { statut: "valide", titre: MOSAIQUE.titre, points: 50, mosaique: true }
    : p.p_token === JETON_DEFI ? { statut: "commence", titre: DEFIS[0].titre, points: 10 } : { statut: "inconnu" },
  wordle_etat: b => ({ statut: "en_cours", essais: b.essaisWordle }),
  // Faux mot du jour, exprès sans rapport avec le vrai jeu (dépôt public)
  wordle_essai: (b, p) => {
    const mot = "ABCDE", resultat = [...p.p_mot].map((l, i) => mot[i] === l ? "2" : mot.includes(l) ? "1" : "0").join("");
    return p.p_mot === mot ? { statut: "gagne", resultat, points: 5 } : { statut: "en_cours", resultat };
  },
  jeu_score: () => ({ points_partie: 1, points_jour: 1 }),
  // Équipes et boutique
  equipes_stats: () => EQUIPES.map((e, i) => ({ ...e, membres: 40 - i, points: 1500 - 100 * i })),
  rejoindre_equipe: (b, p) => { b.equipe = p.p_equipe_id; return { statut: "rejoint", equipe_id: p.p_equipe_id }; },
  boutique: b => ({ solde: b.solde, avatar: b.avatar, articles: BOUTIQUE.map(a => ({ ...a, possede: b.possede.has(a.id) })) }),
  definir_avatar: (b, p) => { b.avatar = p.p_avatar; return { statut: "ok", avatar: b.avatar }; },
  acheter_article: (b, p) => {
    const a = BOUTIQUE.find(x => x.id === p.p_article_id);
    if (a.prix > b.solde) return { statut: "solde_insuffisant", nom: a.nom, prix: a.prix, solde: b.solde };
    b.possede.add(a.id); b.solde -= a.prix;
    return { statut: "achete", nom: a.nom, solde: b.solde };
  },
  // Repas
  menu_liste: b => MENU.filter(m => m.score_min <= b.score).map(({ actif, commandes, ...m }) => m),
  etat_commandes: b => b.cuisine,
  commander_livraison: (b, p) => commander(b, p, p.p_lieu, p.p_adresse),
  commander_exte: (b, p) => commander(b, p, "exte", p.p_adresse + ", 30100 Alès"),
  mes_commandes_livraison: b => b.commandes,
  mes_responsables: () => ({ pinede: { nom: "Membre A", telephone: "0639980001" } }),
  annuler_commande: (b, p) => { b.commandes.find(c => c.id === p.p_id).statut = "annulee"; return { statut: "annulee" }; },
  admin_etat_commandes: (b, p) => { b.cuisine = { ouvertes: p.p_ouvertes, message: p.p_message }; },
  admin_file_livraison: b => b.lieuAdmin ? { lieu: b.lieuAdmin, commandes: b.commandes }
    : { lieu: null, commandes: [], compteurs: { pinede: { commandes: 1, admins: 2 }, basse_meuh: { commandes: 0, admins: 0 }, exte: { commandes: 3, admins: 1 } } },
  admin_choisir_lieu: (b, p) => { b.lieuAdmin = p.p_lieu; },
  admin_quitter_lieu: b => { b.lieuAdmin = null; },
  admin_commande_statut: (b, p) => { b.commandes.find(c => c.id === p.p_id).statut = p.p_statut; return ok; },
  admin_menu_liste: () => MENU,
  admin_menu_enregistrer: () => 5,
  admin_menu_supprimer: () => "supprime",
  // La liste et l'aide VSS
  liste_membres: b => b.admin ? { membres: MEMBRES, responsables: { pinede: 1 } }
    : { membres: MEMBRES.filter(m => m.visible).map(({ id, nom, role }) => ({ id, nom, role })) },
  admin_responsable: () => null,
  admin_membre_enregistrer: () => 4,
  admin_membre_supprimer: () => null,
  vss_liste: b => CONTACTS.filter(c => c.actif || b.admin),
  admin_vss_enregistrer: () => 3,
  admin_vss_supprimer: () => null,
  // Espace admin
  admin_stats: () => ({ joueurs: 120, defis_actifs: 3, commences: 6, valides: 3 }),
  admin_liste_defis: () => [...DEFIS, MOSAIQUE],
  admin_enregistrer_defi: () => 10,
  admin_supprimer_defi: () => null,
  admin_annonce_publier: (b, p) => { b.annonces.unshift({ id: 2, texte: p.p_texte, fin: dansHeures(p.p_heures || 1) }); return 2; },
  admin_annonce_supprimer: (b, p) => { b.annonces = b.annonces.filter(a => a.id !== p.p_id); },
  admin_programme_enregistrer: () => 4,
  admin_programme_supprimer: () => null,
  admin_chercher_joueur: () => [
    { id: AUTRE, pseudo: "JoueurA", is_admin: false, equipe: "Las Villas", inscrit_le: dansHeures(-30), dernier_defi: null },
    { id: MOI, pseudo: "AdminTest", is_admin: true, equipe: null, inscrit_le: dansHeures(-90), dernier_defi: null }],
  admin_nouveau_code: () => "0000",
  // Notifications
  push_etat: () => ({ abonnes: 12, envois: [] }),
  push_abonner: () => null,
  push_desabonner: () => null
};

const TABLES = {
  defis: () => DEFIS.map(({ id, titre, description, difficulte, points }) => ({ id, titre, description, difficulte, points })),
  participations: () => [{ defi_id: 1, validated_at: dansHeures(-5) }, { defi_id: 2, validated_at: null }],
  jeux_points: () => [{ jeu: "invaders", points: 2 }],
  classement: b => [["JoueurA", 410, 1, AUTRE], ...(b.role === "joueur" ? [["JoueurTest", 235, 2, MOI]] : []), ["JoueurB", 90, 3, "00000000-0000-4000-8000-000000000003"]]
    .map(([pseudo, score, rang, id]) => ({ id, pseudo, score, rang, avatar: { teint: String(rang), haut: "maillot" }, equipe_id: rang }))
};

// Paramètres de chaque fonction, lus dans les scripts SQL du dépôt : { nom: [[paramètres], ...] }
function signatures(racine) {
  const trouvees = {};
  for (const fichier of fs.readdirSync(racine).filter(f => f.endsWith(".sql"))) {
    const sql = fs.readFileSync(path.join(racine, fichier), "utf8").replace(/--.*$/gm, "");
    for (const [, nom, args] of sql.matchAll(/create\s+(?:or\s+replace\s+)?function\s+(?:public\.)?(\w+)\s*\(([^)]*)\)/gi))
      (trouvees[nom] = trouvees[nom] || []).push(args.split(",").map(a => a.trim()).filter(Boolean)
        .map(a => ({ nom: a.split(/\s+/)[0], facultatif: /\bdefault\b|=/i.test(a) })));
  }
  return trouvees;
}
// Supabase refuse un appel dont les noms de paramètres ne sont pas exactement ceux du script SQL
function accepte(versions, p) {
  const envoyes = Object.keys(p);
  return versions.some(args => envoyes.every(n => args.some(a => a.nom === n)) && args.every(a => a.facultatif || envoyes.includes(a.nom)));
}

module.exports = { FausseBase, signatures, accepte, JETON_DEFI, JETON_MOSAIQUE };
