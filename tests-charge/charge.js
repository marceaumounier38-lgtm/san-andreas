// Test de charge San Andreas (outil : k6). Voir README.md.
// Chaque « VU » (utilisateur virtuel) de k6 joue le rôle d'un téléphone.
import http from "k6/http";
import exec from "k6/execution";
import { sleep } from "k6";
import { Counter } from "k6/metrics";

// ===== CIBLE : uniquement le projet de test =====
const URL_TEST = "https://igqexigpbontkmcayxgp.supabase.co";
const CLE_TEST = "sb_publishable_LDj0Y6c9Ek6GwgiPkytyyg_Q9VVW-Rn";
const BASE = __ENV.BASE || URL_TEST;
const LOCAL = /^http:\/\/127\.0\.0\.1:\d+$/.test(BASE);
if (BASE !== URL_TEST && !LOCAL) throw new Error("REFUSÉ : ce script ne vise que le projet san-andreas-test.");

// ===== RÉGLAGES =====
const SCENARIO = __ENV.SCENARIO || "";
const JOUEURS = parseInt(__ENV.JOUEURS || "50", 10);
const DUREE_MIN = parseFloat(__ENV.DUREE_MIN || (JOUEURS >= 1000 ? "15" : "5"));   // scénario « melange »
const VITESSE = LOCAL ? parseFloat(__ENV.VITESSE || "1") : 1;    // accélère les pauses, en local seulement
const NB_COMPTES_ADMIN = 25;      // test_0001 à test_0025 ; les joueurs commencent à test_0026
const CONNEXIONS_PAR_S = 4;       // préparation en douceur, sous les limites de Supabase
const PLANS = {
  lancement: { joueurs: JOUEURS, admins: NB_COMPTES_ADMIN },
  ouverture: { joueurs: JOUEURS, admins: 0 },
  rush:      { joueurs: Math.ceil(JOUEURS * 0.3), admins: Math.min(25, Math.max(3, Math.ceil(JOUEURS / 40))) },
  melange:   { joueurs: JOUEURS, admins: 0 },
  stock:     { joueurs: Math.min(JOUEURS, 200), admins: 0 }
};
const PLAN = PLANS[SCENARIO];
if (!PLAN) throw new Error("SCENARIO doit valoir : " + Object.keys(PLANS).join(", "));
if (!(JOUEURS >= 1 && JOUEURS <= 1000)) throw new Error("JOUEURS doit être entre 1 et 1000.");
if (SCENARIO === "stock" && JOUEURS < 100) throw new Error("Le scénario stock demande au moins 100 joueurs (stock = 50).");
// Le Codespace plafonne à environ 1000 connexions ouvertes : au-delà de 500 joueurs, chaque VU en joue
// plusieurs (mêmes requêtes au total pour Supabase, mais moins de connexions).
const PARTAGE = SCENARIO === "ouverture" || SCENARIO === "melange";
const PAR_VU = !PARTAGE ? 1 : (LOCAL && __ENV.PAR_VU) ? parseInt(__ENV.PAR_VU, 10) : Math.ceil(PLAN.joueurs / 500);
const TOTAL = Math.ceil(PLAN.joueurs / PAR_VU) + PLAN.admins;

const commandesOk = new Counter("commandes_ok");
const refus = new Counter("refus_inattendus");
const connexionsRatees = new Counter("connexions_ratees");

const seuils = {
  "http_req_duration{phase:mesure}": ["p(95)<1000"],
  // moins de 1 % d'erreurs ; arrêt automatique au-delà de 20 %
  "http_req_failed{phase:mesure}": ["rate<0.01", { threshold: "rate<0.20", abortOnFail: true, delayAbortEval: "30s" }],
  refus_inattendus: ["count==0"]
};
// détail par action dans le résumé (p(95)<60000 = toujours vrai, sert à l'affichage)
({ lancement: ["inscription", "accueil"], ouverture: ["accueil", "defis", "classement"],
   rush: ["commander", "mes_commandes", "admin_file", "admin_statut"],
   melange: ["accueil", "defis", "classement", "scan", "jeu", "wordle", "equipes", "boutique"], stock: ["commander"] })[SCENARIO]
  .forEach(a => { seuils["http_req_duration{action:" + a + "}"] = ["p(95)<60000"]; });
if (SCENARIO === "stock") seuils.commandes_ok = ["count==50"];

export const options = {
  scenarios: { [SCENARIO]: { executor: "per-vu-iterations", vus: TOTAL, iterations: 1, maxDuration: "45m", gracefulStop: "10s" } },
  thresholds: seuils,
  summaryTrendStats: ["med", "p(95)", "p(99)", "max"]
};

export function setup() { return { debut: Date.now() }; }

// ===== OUTILS =====
const pause = s => sleep(s / VITESSE);
const hasard = (a, b) => a + Math.random() * (b - a);
const choix = t => t[Math.floor(Math.random() * t.length)];
const pseudo = n => "test_" + String(n).padStart(4, "0");
const jusqua = (debut, s) => { const r = debut + s * 1000 / VITESSE - Date.now(); if (r > 0) sleep(r / 1000); };
let jeton = null, monId = null, memoire = {};
const sessions = [];                                // les joueurs de ce VU (un seul, sauf PAR_VU > 1)
const incarner = i => { [jeton, monId, memoire] = sessions[i % sessions.length]; };

function params(action, phase, statuts, plus) {
  return {
    headers: Object.assign({ apikey: CLE_TEST, Authorization: "Bearer " + (jeton || CLE_TEST),
      "Content-Type": "application/json", "Accept-Encoding": "gzip" }, plus || {}),
    tags: { action, phase, name: action }, timeout: "30s",
    responseCallback: http.expectedStatuses(...(statuts || [200]))
  };
}
const lire = r => { try { return r.json(); } catch (e) { return null; } };
const reqRpc = (nom, corps, action, statuts) =>
  ["POST", BASE + "/rest/v1/rpc/" + nom, JSON.stringify(corps || {}), params(action, "mesure", statuts)];
const reqTable = (chemin, action, plus) => ["GET", BASE + "/rest/v1/" + chemin, null, params(action, "mesure", null, plus)];
const envoyer = q => http.request(q[0], q[1], q[2], q[3]);

function garderSession(r) {
  const d = lire(r);
  if (!d || !d.access_token) return false;
  jeton = d.access_token; monId = d.user.id; return true;
}
function corpsCompte(n, inscription) {
  const c = { email: pseudo(n) + "@sanandreas.app", password: "1234-SanAndreas27" };
  if (inscription) c.data = { pseudo: pseudo(n) };
  return JSON.stringify(c);
}
function verifierLimite(r) {
  if (r.status === 429) exec.test.abort("Limite Supabase atteinte (429) : monte Authentication > Rate Limits dans le projet test.");
}
function seConnecter(n, phase) {
  let r;
  for (let essai = 1; essai <= 3; essai++) {         // un vrai joueur réessaierait aussi ; chaque raté est compté
    r = http.post(BASE + "/auth/v1/token?grant_type=password", corpsCompte(n, false), params("connexion", phase));
    verifierLimite(r);
    if (garderSession(r)) return;
    connexionsRatees.add(1);
    pause(2);
  }
  exec.test.abort("Connexion impossible pour " + pseudo(n) + " (HTTP " + r.status + ") : lance d'abord le scénario lancement avec autant de joueurs.");
}

// ===== ACTIONS : mêmes requêtes que index.html =====
// comme garder() dans index.html : pas de nouvelle requête tant que la réponse est récente
function garder(cle, secondes, requete) {
  if (Date.now() < (memoire[cle] || 0)) return [];
  memoire[cle] = Date.now() + secondes * 1000 / VITESSE;
  return [requete];
}
const oublierScores = () => ["classement", "ma-place", "mosaiques", "equipes"].forEach(c => { delete memoire[c]; });
const envoyerTout = q => { if (q.length) http.batch(q); };

function accueil() { envoyer(reqRpc("accueil", {}, "accueil")); }
function defis() {
  envoyerTout([
    ...garder("defis", 300, reqTable("defis?select=id,titre,description,difficulte,points", "defis")),
    reqTable("participations?select=defi_id,validated_at&user_id=eq." + monId, "defis"),
    ...garder("mosaiques", 60, reqRpc("mosaiques_stats", {}, "defis"))
  ]);
}
function classement() {
  envoyerTout(garder("classement", 30, reqTable("classement?select=id,pseudo,score,rang,avatar,equipe_id&order=rang.asc,pseudo.asc&limit=50", "classement")));
  envoyerTout(garder("ma-place", 30, reqTable("classement?select=id,pseudo,score,rang,avatar,equipe_id&id=eq." + monId, "classement")));
}
function scanner() {
  // même scan envoyé deux fois en même temps : un 409 sur le doublon est normal, pas des points en double
  const jetonQr = Math.random() < 0.8 ? "test-charge-defi-" + Math.ceil(Math.random() * 10) : "test-charge-mosaique-" + Math.ceil(Math.random() * 3);
  const q = () => reqRpc("scanner_defi", { p_token: jetonQr }, "scan", [200, 409]);
  const reponses = http.batch([q(), q()]);
  oublierScores();
  reponses.forEach(r => { const d = lire(r); if (r.status === 200 && d && d.statut === "inconnu") refus.add(1); });
}
function commander(nomArticle, attendus) {
  const menu = lire(envoyer(reqRpc("menu_liste", {}, "menu"))) || [];
  const article = nomArticle ? menu.find(a => a.nom === nomArticle)
    : choix(menu.filter(a => a.nom.startsWith("Test ") && a.stock === null));
  if (!article) exec.test.abort("Articles de test introuvables : lance preparation.sql dans le projet test.");
  return function () {
    const lieu = choix(["pinede", "basse_meuh", "exte"]), p_item_id = String(article.id);
    const r = envoyer(lieu === "exte"
      ? reqRpc("commander_exte", { p_item_id, p_commune: "30007", p_adresse: "3 Avenue de Clavières", p_complement: "Test", p_lat: 44.132623, p_lon: 4.087959 }, "commander")
      : reqRpc("commander_livraison", { p_item_id, p_lieu: lieu, p_adresse: "12B" }, "commander"));
    const d = lire(r);
    if (r.status !== 200 || !d) return;              // déjà compté comme erreur HTTP
    if (d.statut === "ok") commandesOk.add(1);
    else if (!attendus.includes(d.statut)) refus.add(1, { statut: d.statut });
  };
}

// ===== SCÉNARIOS =====
function lancement(n, debut) {
  jusqua(debut, n * 0.6);                            // 1000 inscriptions en 10 minutes
  const r = http.post(BASE + "/auth/v1/signup", corpsCompte(n, true), params("inscription", "mesure", [200, 422]));
  verifierLimite(r);
  if (r.status === 422) seConnecter(n, "mesure");    // compte déjà créé par un palier précédent
  else if (r.status === 200 && !garderSession(r)) exec.test.abort("Compte créé sans session : désactive « Confirm email » dans le projet test.");
  if (!jeton) return;
  accueil();
  envoyer(reqRpc("equipes_stats", {}, "equipes"));
  pause(hasard(3, 10));
  envoyer(reqRpc("rejoindre_equipe", { p_equipe_id: 1 + n % 5 }, "equipes"));
}
function ouverture(depart) {
  const part = 60 / PAR_VU;                          // les ouvertures restent réparties sur 1 minute
  sessions.forEach((_, i) => {
    incarner(i); jusqua(depart, hasard(i * part, (i + 1) * part));
    accueil(); pause(hasard(3, 8)); defis(); pause(hasard(3, 8)); classement();
  });
}
function rushJoueur(depart) {
  const go = commander(null, []);
  jusqua(depart, hasard(0, 60)); go();
  while (Date.now() < depart + 300000 / VITESSE) { envoyer(reqRpc("mes_commandes_livraison", {}, "mes_commandes")); pause(15); }
}
function rushAdmin(n, depart) {
  envoyer(reqRpc("admin_choisir_lieu", { p_lieu: ["pinede", "basse_meuh", "exte"][n % 3] }, "admin_lieu", [200, 204]));
  jusqua(depart, hasard(0, 5));
  while (Date.now() < depart + 300000 / VITESSE) {
    const d = lire(envoyer(reqRpc("admin_file_livraison", {}, "admin_file")));
    const c = d && choix((d.commandes || []).filter(x => ["en_attente", "en_preparation", "prete"].includes(x.statut)));
    if (c) envoyer(reqRpc("admin_commande_statut", { p_id: c.id,
      p_statut: { en_attente: "en_preparation", en_preparation: "prete", prete: "servie" }[c.statut] }, "admin_statut"));
    pause(5);
  }
}
function melange(depart) {
  const actions = [accueil, accueil, defis, classement, scanner, scanner,
    () => envoyer(reqRpc("menu_liste", {}, "menu")),
    () => { envoyer(reqRpc("boutique", {}, "boutique")); envoyer(reqRpc("definir_avatar", { p_avatar: { teint: "2", coiffure: "afro" } }, "boutique")); },
    () => envoyerTout(garder("equipes", 60, reqRpc("equipes_stats", {}, "equipes"))),
    () => { envoyer(reqRpc("jeu_score", { p_jeu: "invaders", p_score: Math.floor(Math.random() * 2500) }, "jeu")); oublierScores(); },
    () => { envoyer(reqRpc("wordle_etat", {}, "wordle")); envoyer(reqRpc("wordle_essai", { p_mot: choix(["BEACH", "OCEAN", "TACOS", "WAVES"]) }, "wordle")); }];
  const fin = depart + DUREE_MIN * 60000 / VITESSE;
  jusqua(depart, hasard(0, DUREE_MIN * 20));          // arrivée progressive sur le premier tiers
  let tour = 0;
  while (Date.now() < fin) { incarner(tour++); choix(actions)(); pause(hasard(20, 40) / sessions.length); }
}
function stock(depart) {
  const go = commander("Test stock limité", ["rupture"]);
  jusqua(depart, 0); go();                           // tous en même temps
}

export default function (data) {
  const vu = exec.vu.idInTest;
  if (SCENARIO === "lancement") { lancement(vu, data.debut); return; }
  const estAdmin = vu <= PLAN.admins, rang = vu - PLAN.admins, vusJoueurs = TOTAL - PLAN.admins;
  for (let i = 0; i < PAR_VU; i++) {
    if (!estAdmin && rang + i * vusJoueurs > PLAN.joueurs) break;
    jusqua(data.debut, (vu + i * vusJoueurs) / CONNEXIONS_PAR_S);
    seConnecter(estAdmin ? vu : NB_COMPTES_ADMIN + rang + i * vusJoueurs, "preparation");
    sessions.push([jeton, monId, {}]);
  }
  const depart = data.debut + ((PLAN.joueurs + PLAN.admins) / CONNEXIONS_PAR_S + 15) * 1000 / VITESSE;     // tout le monde part ensemble
  if (SCENARIO === "ouverture") ouverture(depart);
  if (SCENARIO === "rush") { if (estAdmin) rushAdmin(vu, depart); else rushJoueur(depart); }
  if (SCENARIO === "melange") melange(depart);
  if (SCENARIO === "stock") stock(depart);
}
