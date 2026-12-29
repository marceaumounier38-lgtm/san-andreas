// Essaie les écrans de l'appli comme un joueur puis comme un admin, sur un faux iPhone et un faux Android.
// La vraie base n'est jamais contactée : toutes les requêtes de la page passent par « repondre » ci-dessous.
//
//   node tests-ecrans/essai.js                      tout essayer
//   node tests-ecrans/essai.js --seulement menu     seulement les essais dont le nom contient « menu »
//   node tests-ecrans/essai.js --role admin --tel iphone
//   node tests-ecrans/essai.js --liste              affiche le nom des essais
//   node tests-ecrans/essai.js --role joueur --faire "clic #menu-btn" "clic #menu-vss" "photo vss"
//       essai libre : clic, saisir, choisir, attendre, texte, adresse, photo (voir ACTIONS plus bas)
const fs = require("fs");
const path = require("path");
const { FausseBase, signatures, accepte, JETON_DEFI, JETON_MOSAIQUE } = require("./fausse-base.js");
let playwright;
try { playwright = require("playwright"); }
catch { console.error("Outil d'essai pas installé. Lance une fois : bash tests-ecrans/installer.sh"); process.exit(3); }

const RACINE = path.join(__dirname, "..");
const CAPTURES = path.join(__dirname, "captures");
const CACHE = path.join(__dirname, ".cache");
const SITE = "https://essai.invalid/";               // adresse qui n'existe pas : la page est lue sur le disque
const TYPES = { ".html": "text/html; charset=utf-8", ".js": "text/javascript; charset=utf-8", ".json": "application/json",
  ".png": "image/png", ".jpg": "image/jpeg", ".svg": "image/svg+xml", ".mp3": "audio/mpeg", ".css": "text/css" };
const SQL = signatures(RACINE);
const ATTENTE = 8000;          // les essais tournent en même temps : on laisse de la marge aux petites machines

// ===== RÉPONSES AUX REQUÊTES DE LA PAGE =====
const PUBLICS = ["cdn.jsdelivr.net", "fonts.googleapis.com", "fonts.gstatic.com"];   // bibliothèques et polices, sans donnée de joueur
const CORS = { "access-control-allow-origin": "*", "access-control-allow-headers": "*", "access-control-allow-methods": "*" };

// Télécharge une bibliothèque ou une police une seule fois, puis la garde dans .cache
async function public_(url, agent) {
  const base = path.join(CACHE, url.replace(/[^\w.-]+/g, "_").slice(-150));
  if (!fs.existsSync(base)) {
    const r = await fetch(url, { headers: { "user-agent": agent }, signal: AbortSignal.timeout(20000) });
    if (!r.ok) throw new Error("réponse " + r.status);
    const corps = Buffer.from(await r.arrayBuffer());
    fs.mkdirSync(CACHE, { recursive: true });
    fs.writeFileSync(base + ".type", r.headers.get("content-type") || "");
    fs.writeFileSync(base + "." + process.pid, corps);
    fs.renameSync(base + "." + process.pid, base);          // jamais de fichier à moitié écrit, même si deux essais le demandent
  }
  return { contentType: fs.readFileSync(base + ".type", "utf8"), body: fs.readFileSync(base) };
}

async function repondre(route, t) {
  const req = route.request(), url = new URL(req.url());
  const json = (code, corps) => route.fulfill({ status: code, headers: CORS, contentType: "application/json", body: corps === undefined ? "" : JSON.stringify(corps) });

  if (url.href.startsWith(SITE)) {
    const fichier = path.join(RACINE, decodeURIComponent(url.pathname) === "/" ? "index.html" : decodeURIComponent(url.pathname));
    const type = TYPES[path.extname(fichier).toLowerCase()];
    if (type && fichier.startsWith(RACINE + path.sep) && fs.existsSync(fichier)) return route.fulfill({ contentType: type, body: fs.readFileSync(fichier) });
    t.probleme("Fichier introuvable : " + url.pathname);
    return route.fulfill({ status: 404, body: "" });
  }
  if (PUBLICS.includes(url.hostname) && req.method() === "GET") {
    try { return await route.fulfill({ headers: CORS, ...await public_(url.href, req.headers()["user-agent"]) }); }
    catch (e) {
      if (url.hostname === "cdn.jsdelivr.net") t.probleme("Bibliothèque impossible à charger : " + url.href + " (" + e.message + ")");
      else t.manque("police non chargée, les captures utilisent une autre police");
      return route.fulfill({ headers: CORS, contentType: "text/css", body: "" });
    }
  }
  if (url.hostname === "data.geopf.fr") {      // fausse réponse de la Base Adresse Nationale
    return json(200, { features: [{ properties: { type: "housenumber", name: "1 Rue de Test", citycode: url.searchParams.get("citycode") }, geometry: { coordinates: [4.08, 44.12] } }] });
  }
  if (url.hostname.endsWith(".supabase.co")) {
    if (req.method() === "OPTIONS") return json(200, {});
    const corps = (() => { try { return req.postDataJSON() || {}; } catch { return {}; } })();
    const chemin = url.pathname;
    if (chemin.startsWith("/auth/v1/")) {
      if (chemin.endsWith("/logout")) return json(204);
      if (chemin.endsWith("/user")) return json(200, t.base.session(t.base.pseudo).user);
      if (chemin.endsWith("/token") && corps.password && !corps.password.startsWith("1234-")) return json(400, { code: "invalid_credentials", error_code: "invalid_credentials", msg: "Invalid login credentials" });
      const pseudo = corps.data && corps.data.pseudo || t.base.pseudo;
      return json(200, t.base.session(pseudo));
    }
    if (chemin === "/functions/v1/notifier") {
      t.base.appels.push({ nom: "notifier", p: corps });
      return json(200, { envoyes: 1, echecs: 0, disparus: 0, restants: 0, raisons: [] });
    }
    const [, genre, nom] = chemin.match(/^\/rest\/v1\/(rpc\/)?(\w+)$/) || [];
    if (genre) {
      if (SQL[nom] && !accepte(SQL[nom], corps))
        t.probleme("L'appli appelle « " + nom + " » avec " + (Object.keys(corps).join(", ") || "aucun paramètre") + ", mais aucun script SQL du dépôt ne la crée avec ces paramètres : Supabase refuserait l'appel");
      if (!SQL[nom]) t.manque("« " + nom + " » n'est créée par aucun script SQL présent ici (normal pour jeux.sql, qui n'est pas dans le dépôt)");
    }
    const r = nom && (genre ? t.base.fonction(nom, corps) : t.base.table(nom, url.searchParams));
    if (r) {
      const seul = (req.headers().accept || "").includes("vnd.pgrst.object");
      return json(r.code, seul && Array.isArray(r.corps) ? r.corps[0] ?? null : r.corps);
    }
    t.probleme("La fausse base ne connaît pas « " + (nom || chemin) + " »" + (genre && !SQL[nom] ? ", et aucun script SQL ne la crée : nom mal écrit, ou script oublié ?" : " : ajoute-la dans tests-ecrans/fausse-base.js"));
    return json(404, { code: "PGRST202", message: "fonction absente de la fausse base" });
  }
  t.probleme("Requête bloquée vers un site inattendu : " + url.origin);
  return route.abort();
}

// ===== OUTILS DES ESSAIS =====
class Essai {
  constructor(page, role) { this.page = page; this.role = role; this.remise(role); }
  remise(role) { this.base = new FausseBase(role); this.problemes = []; this.manques = new Set(); this.photos = 0; this.dialogues = []; this.erreurVoulue = false; }
  probleme(texte) { if (!this.problemes.includes(texte)) this.problemes.push(texte); }
  manque(texte) { this.manques.add(texte); }
  async ouvrir(suite = "") {
    await this.page.goto(SITE + suite);
    await this.page.waitForFunction(() => !document.getElementById("auth").classList.contains("hidden") || document.getElementById("niveau").textContent, null, { timeout: ATTENTE });
  }
  async ouvrirConnecte() {
    await this.ouvrir();
    await this.saisir("#pseudo", this.base.pseudo); await this.saisir("#code", "1234"); await this.clic("#valider");
    await this.voir("#accueil"); await this.texte("#niveau", /./);
    await this.page.evaluate(() => document.getElementById("n-fermer").click());     // proposition des notifications
  }
  clic(sel) { return this.page.locator(sel).first().click({ timeout: ATTENTE }); }
  bouton(texte, dans = "body") { return this.page.locator(dans).getByRole("button", { name: texte }).first().click({ timeout: ATTENTE }); }
  saisir(sel, valeur) { return this.page.fill(sel, valeur, { timeout: ATTENTE }); }
  choisir(sel, valeur) { return this.page.selectOption(sel, valeur, { timeout: ATTENTE }); }
  voir(sel) { return this.page.locator(sel).first().waitFor({ state: "visible", timeout: ATTENTE }); }
  cache(sel) { return this.page.locator(sel).first().waitFor({ state: "hidden", timeout: ATTENTE }); }
  // Attend qu'une zone contienne un texte
  async texte(sel, attendu) {
    const zone = this.page.locator(sel).filter({ hasText: attendu, visible: true }).first();
    try { await zone.waitFor({ timeout: ATTENTE }); }
    catch {
      const lu = await this.page.locator(sel).first().innerText({ timeout: 500 }).catch(() => "rien");
      throw new Error("« " + attendu + " » attendu dans " + sel + ", trouvé : « " + lu.replace(/\s+/g, " ").slice(0, 150) + " »");
    }
  }
  async menu(id) { await this.clic("#menu-btn"); await this.clic("#" + id); }
  async onglet(vue) { await this.clic('.bas button[data-vue="' + vue + '"]'); await this.voir("#vue-" + vue); }
  // Vérifie que l'appli a bien demandé quelque chose à la base, avec ces valeurs
  async demande(nom, valeurs = {}) {
    const fin = Date.now() + ATTENTE;
    const bon = a => a.nom === nom && Object.entries(valeurs).every(([k, v]) => a.p[k] === v);
    while (!this.base.appels.some(bon)) {
      if (Date.now() > fin) {
        const vus = this.base.appels.filter(a => a.nom === nom).map(a => JSON.stringify(a.p));
        throw new Error("L'appli devait appeler « " + nom + " » avec " + JSON.stringify(valeurs) + ", reçu : " + (vus.join(" puis ") || "aucun appel"));
      }
      await this.page.waitForTimeout(50);
    }
  }
  async photo(nom) {
    const fichier = path.join(CAPTURES, [this.tel, this.role, nom || this.nom + (this.photos++ ? "-" + this.photos : "")].join("-").replace(/[^\p{L}\d]+/gu, "-") + ".png");
    await this.page.screenshot({ path: fichier });
  }
  // Contrôles faits à la fin de chaque essai, quel que soit l'écran
  async controler() {
    const vus = await this.page.evaluate(() => {
      const r = [], visible = e => e.checkVisibility({ visibilityProperty: true });
      const texte = document.body.innerText;
      const louche = texte.match(/.{0,40}(undefined|\[object |\bNaN\b|\bnull\b|Invalid Date).{0,20}/);
      if (louche) r.push("Texte anormal à l'écran : « " + louche[0].trim() + " »");
      const erreur = texte.match(/.{0,20}(Erreur :|[Ii]ndisponible|impossible :).{0,80}/);
      if (erreur) r.push({ erreur: "Message d'erreur à l'écran : « " + erreur[0].trim() + " »" });
      const large = Math.max(document.documentElement.scrollWidth - innerWidth, document.getElementById("contenu").scrollWidth - document.getElementById("contenu").clientWidth);
      if (large > 1) r.push("L'écran déborde en largeur de " + large + " pixels");
      const nav = document.querySelector("nav.bas");
      if (nav && visible(nav)) {
        const b = nav.getBoundingClientRect();
        if (Math.abs(b.bottom - innerHeight) > 1) r.push("La barre du bas n'est pas collée en bas (écart de " + Math.round(innerHeight - b.bottom) + " pixels)");
      }
      document.querySelectorAll("img").forEach(i => { if (visible(i) && i.complete && !i.naturalWidth) r.push("Image cassée : " + (i.getAttribute("src") || "sans adresse").slice(0, 60)); });
      return r;
    });
    vus.forEach(v => { if (typeof v === "string") this.probleme(v); else if (!this.erreurVoulue) this.probleme(v.erreur); });
  }
}

// ===== LES ESSAIS =====
// Chaque essai repart d'une appli rouverte et d'une fausse base neuve : une panne n'en cache pas une autre.
const J = ["joueur"], A = ["admin"], TOUS = ["joueur", "admin"];
const ESSAIS = [
  // ----- Compte (avant connexion) -----
  { nom: "connexion refusée", roles: ["visiteur"], async faire(t) {
    await t.voir("#auth");
    await t.clic("#code-oublie"); await t.voir("#oubli-aide");
    await t.clic("#valider"); await t.texte("#erreur", "3 à 16 caractères");
    await t.saisir("#pseudo", "JoueurTest"); await t.saisir("#code", "9999"); await t.clic("#valider");
    await t.texte("#erreur", "Pseudo ou code incorrect");
  } },
  { nom: "inscription", roles: ["visiteur"], base: "nouveau", async faire(t) {
    await t.clic("#tab-inscription");
    await t.saisir("#pseudo", "NouveauTest"); await t.saisir("#code", "1234"); await t.clic("#valider");
    await t.texte("#eq-titre", "Choisis ton équipe"); await t.photo("inscription équipe");
    await t.bouton("Las Pinedas", "#eq-liste"); await t.clic("#eq-rejoindre");
    await t.demande("rejoindre_equipe", { p_equipe_id: 2 });
    await t.texte("#bq-solde", "Crée ton avatar");
    await t.bouton("Féminin", "#bq-choix"); await t.photo("inscription avatar"); await t.clic("#bq-action");
    await t.demande("definir_avatar"); await t.cache("#boutique");
    if (await t.page.locator("#notifs-modal").isVisible()) { await t.photo("inscription notifications"); await t.clic("#n-fermer"); }
    await t.texte("#niveau", "Touriste");
  } },

  // ----- Écrans communs -----
  { nom: "accueil", roles: J, async faire(t) {
    await t.texte("#points", "235"); await t.texte("#rang", "2e"); await t.texte("#solde", "2,35 $");
    await t.texte("#annonces", "Annonce de test"); await t.texte("#prochain", "En ce moment : Événement en cours");
    await t.cache("#nav-admin");
    await t.clic("#prochain"); await t.voir("#vue-programme");
  } },
  { nom: "accueil", roles: A, async faire(t) { await t.voir("#nav-admin"); await t.texte("#points", "235"); await t.texte("#rang", "-"); } },
  { nom: "défis", roles: J, async faire(t) {
    await t.onglet("defis");
    await t.texte("#liste-defis .carte", "2 / 17 trouvés"); await t.texte("#liste-defis .carte.fait", "Réussi");
    await t.texte("#liste-defis .carte", "En cours"); await t.texte("#liste-defis .carte", "100 pts");
  } },
  { nom: "scan d'une mosaïque", roles: J, async faire(t) {
    await t.ouvrir("?d=" + JETON_MOSAIQUE);
    await t.voir("#res-mission"); await t.texte("#res-titre", "Invader trouvé"); await t.texte("#res-points", "+50");
    await t.photo(); await t.clic("#res-ok"); await t.voir("#vue-accueil"); await t.cache("#scanner");
  } },
  { nom: "scan d'un défi", roles: J, async faire(t) {
    await t.ouvrir("?d=" + JETON_DEFI);
    await t.texte("#res-texte", "Défi commencé"); await t.photo(); await t.clic("#res-ok"); await t.cache("#scanner");
  } },
  { nom: "caméra du scanner", roles: J, async faire(t) {
    await t.clic("#scan"); await t.voir("#scanner"); await t.page.waitForTimeout(500);
    await t.clic("#scan-fermer"); await t.cache("#scanner");
  } },
  { nom: "classement", roles: TOUS, async faire(t) {
    await t.menu("menu-classement"); await t.texte("#liste-classement", "JoueurA");
    if (t.role === "joueur") await t.texte("#liste-classement .moi", "JoueurTest");
  } },
  { nom: "wordle", roles: J, async faire(t) {
    await t.onglet("jeux"); await t.bouton("Jouer", "#liste-jeux .carte:has-text('Wordle')");
    await t.texte("#w-msg", "Tape un mot");
    for (const l of "AXCYZ") await t.clic('#w-clavier [data-k="' + l + '"]');
    await t.clic('#w-clavier [data-k="ENTRER"]'); await t.texte("#w-msg", "Essai 1 sur 6"); await t.photo();
    for (const l of "ABCDE") await t.clic('#w-clavier [data-k="' + l + '"]');
    await t.clic('#w-clavier [data-k="ENTRER"]'); await t.texte("#w-msg", "Bravo ! +5 pts");
    await t.clic("#w-fermer"); await t.cache("#wordle");
  } },
  { nom: "san invaders", roles: J, async faire(t) {
    await t.onglet("jeux"); await t.bouton("Jouer", "#liste-jeux .carte:has-text('San Invaders')");
    await t.voir("#si-canvas");
    const dessin = () => t.page.locator("#si-canvas").evaluate(c => c.toDataURL());
    const avant = await dessin(); await t.page.waitForTimeout(1500);
    if (await dessin() === avant) throw new Error("Le jeu ne bouge pas");
    await t.photo(); await t.clic("#si-fermer"); await t.cache("#invaders");
  } },
  { nom: "musique", roles: J, async faire(t) {
    // L'onglet reste caché, exprès, tant qu'il n'y a aucun morceau
    if (!await t.page.locator("#nav-musique").isVisible()) return t.manque("onglet Musique caché : aucun morceau dans musique.js");
    await t.onglet("musique"); await t.bouton("Écouter", "#liste-musique"); await t.voir("#mini-lecteur");
    await t.photo(); await t.clic("#ml-fermer"); await t.cache("#mini-lecteur");
  } },
  { nom: "programme", roles: J, async faire(t) { await t.menu("menu-programme"); await t.texte("#liste-programme .direct", "Événement en cours"); } },
  { nom: "boutique", roles: J, async faire(t) {
    await t.clic("#initiale"); await t.texte("#bq-solde", "2,35 $");
    await t.bouton("Lunettes noires", "#bq-choix"); await t.texte("#bq-action", "Acheter Lunettes noires"); await t.photo();
    await t.clic("#bq-action"); await t.texte("#bq-action", "Confirmer l'achat"); await t.clic("#bq-action");
    await t.demande("acheter_article", { p_article_id: 1 }); await t.texte("#bq-solde", "2,25 $"); await t.texte("#bq-action", "Tenue enregistrée");
    await t.bouton("Pantalon", "#bq-onglets"); await t.bouton("Jean", "#bq-choix"); await t.texte("#bq-action", "il te manque");
    await t.clic("#bq-fermer"); await t.cache("#boutique");
  } },
  { nom: "équipes", roles: J, async faire(t) { await t.menu("menu-equipes"); await t.texte("#eq-texte", "Las Clavieras"); await t.texte("#eq-liste .mienne", "Las Clavieras"); } },
  { nom: "quartiers", roles: J, async faire(t) {
    await t.menu("menu-quartiers"); await t.voir("#q-carte svg"); await t.texte("#q-infos", "En jeu aujourd'hui : Basse Meuh Ouest");
    await t.photo(); await t.clic("#q-zoom"); await t.texte("#q-zoom", "Réduire");
  } },
  { nom: "aide VSS", roles: J, async faire(t) {
    await t.menu("menu-vss"); await t.texte("#vss-contacts", "Contact A"); await t.texte("#vss-urgences", "3919");
    if (await t.page.locator("#vss-contacts a.appel").first().getAttribute("href") !== "tel:0639980002") throw new Error("Le bouton Appeler n'a pas le bon numéro");
    if (await t.page.getByText("Contact masqué").count()) throw new Error("Un joueur voit un contact masqué");
  } },
  { nom: "aide VSS sans réseau", roles: J, async faire(t) {
    t.erreurVoulue = true;
    await t.page.evaluate(() => localStorage.clear()); await t.ouvrirConnecte();        // téléphone sans copie des contacts
    t.base.pannes.add("vss_liste");
    await t.menu("menu-vss"); await t.texte("#vss-contacts", "Liste indisponible"); await t.texte("#vss-urgences", "3919");
    t.base.pannes.clear(); await t.onglet("accueil"); await t.menu("menu-vss"); await t.texte("#vss-contacts", "Contact A");
    t.base.pannes.add("vss_liste"); await t.onglet("accueil"); await t.menu("menu-vss");
    await t.texte("#vss-contacts", "dernière liste connue"); await t.texte("#vss-contacts", "Contact A");
  } },
  { nom: "la liste", roles: J, async faire(t) {
    await t.menu("menu-liste-membres"); await t.texte("#liste-membres", "Membre A");
    if (await t.page.locator("#liste-membres button, #liste-membres select").count()) throw new Error("Un joueur voit les réglages des admins");
  } },
  { nom: "paramètres et déconnexion", roles: TOUS, dernier: true, async faire(t) {
    await t.menu("menu-parametres"); await t.texte("#pm-compte", "Connecté : " + t.base.pseudo); await t.photo();
    await t.clic("#menu-notifs"); await t.voir("#notifs-modal"); await t.clic("#n-fermer");
    await t.menu("menu-parametres"); await t.clic("#menu-quitter"); await t.voir("#auth"); await t.cache("#accueil");
  } },

  // ----- Repas, côté joueur -----
  { nom: "menu commander", roles: J, async faire(t) {
    await t.menu("menu-resto"); await t.texte("#menu-corps", "Plus que 3"); await t.texte("#menu-corps", "Secret débloqué");
    await t.photo();
    if (await t.page.locator(".carte:has-text('Dessert épuisé') button").isEnabled()) throw new Error("Un article épuisé peut être commandé");
    await t.bouton("Commander", ".carte:has-text('Burger de test')");
    await t.clic("#l-ok"); await t.texte("#l-erreur", "Choisis un lieu");
    await t.bouton("Pinède", "#l-lieux"); await t.saisir("#l-adresse", "12"); await t.photo(); await t.clic("#l-ok");
    await t.demande("commander_livraison", { p_item_id: "1", p_lieu: "pinede", p_adresse: "12" });
    await t.texte("#menu-corps", "N° 42 · Burger de test");
  } },
  { nom: "menu commander en Exté", roles: J, async faire(t) {
    await t.menu("menu-resto"); await t.bouton("Commander", ".carte:has-text('Burger de test')");
    await t.bouton("Exté", "#l-lieux"); await t.saisir("#l-adresse", "1 rue de te");
    await t.bouton("1 Rue de Test", "#l-suggestions"); await t.texte("#l-info", "Adresse trouvée"); await t.photo(); await t.clic("#l-ok");
    await t.demande("commander_exte", { p_commune: "30007", p_adresse: "1 Rue de Test", p_lat: 44.12, p_lon: 4.08 });
    await t.texte("#menu-corps", "N° 42");
  } },
  { nom: "menu mes commandes", roles: J, async faire(t) {
    await t.ouvrir("?v=commandes");                    // comme après un appui sur la notification
    await t.texte("#menu-corps", "2 commandes passent avant toi"); await t.texte("#menu-corps", "Membre A"); await t.photo();
    await t.bouton("Annuler", "#menu-corps"); await t.demande("annuler_commande", { p_id: 41 }); await t.texte("#menu-corps", "Annulée");
  } },
  { nom: "menu en pause", roles: J, async faire(t) {
    t.base.cuisine = { ouvertes: false, message: "Pause de test" };
    await t.menu("menu-resto"); await t.texte("#etat-commandes", "Pause de test"); await t.texte("#menu-corps", "En pause");
    if (await t.page.locator("#menu-corps button:enabled").count()) throw new Error("On peut encore commander pendant la pause");
  } },
  { nom: "menu en panne", roles: J, async faire(t) {
    t.erreurVoulue = true; t.base.pannes.add("menu_liste");
    await t.menu("menu-resto"); await t.texte("#menu-corps", "Erreur : panne simulée"); await t.onglet("accueil"); await t.texte("#points", "235");
  } },

  // ----- Espace admin -----
  { nom: "admin défis", roles: A, async faire(t) {
    await t.onglet("admin"); await t.texte("#stats-admin", "120"); await t.photo();
    await t.bouton("QR code", "#liste-admin"); await t.voir("#qr-svg svg"); await t.photo(); await t.clic("#qr-fermer");
    await t.bouton("Modifier", "#liste-admin");
    if (await t.page.inputValue("#f-titre") !== "Défi facile de test") throw new Error("Le formulaire n'est pas rempli avec le défi");
    await t.clic("#f-annuler");
    await t.clic("#nouveau-defi"); await t.clic("#f-ok"); await t.texte("#f-erreur", "titre est obligatoire");
    await t.saisir("#f-titre", "Nouveau test"); await t.choisir("#f-diff", "mosaique"); await t.cache("#f-champ-duree");
    await t.saisir("#f-points", "15"); await t.photo(); await t.clic("#f-ok");
    await t.demande("admin_enregistrer_defi", { p_id: null, p_titre: "Nouveau test", p_difficulte: "mosaique", p_points: 15 }); await t.cache("#form-modal");
  } },
  { nom: "admin annonces", roles: A, async faire(t) {
    await t.onglet("admin"); await t.clic("#ouvrir-annonces"); await t.texte("#a-push-ligne", "12 téléphones");
    await t.saisir("#a-texte", "Deuxième annonce"); await t.clic("#a-push"); await t.photo(); await t.clic("#a-ok");
    await t.demande("admin_annonce_publier", { p_texte: "Deuxième annonce", p_heures: 3 }); await t.demande("notifier", { annonce_id: 2 });
    await t.texte("#a-push-etat", "Notification envoyée à 1"); await t.texte("#a-liste", "Deuxième annonce");
    await t.bouton("Supprimer", "#a-liste"); await t.demande("admin_annonce_supprimer", { p_id: 2 });
  } },
  { nom: "admin programme", roles: A, async faire(t) {
    await t.onglet("admin"); await t.clic("#ouvrir-programme"); await t.texte("#liste-programme", "Événement masqué (masqué)"); await t.photo();
    await t.bouton("Nouvel événement", "#liste-programme");
    await t.saisir("#p-titre", "Nouveau test"); await t.saisir("#p-debut", "2027-01-28T18:00"); await t.saisir("#p-fin", "2027-01-28T17:00");
    await t.clic("#p-ok"); await t.texte("#p-erreur", "fin doit être après"); await t.saisir("#p-fin", "2027-01-28T19:00"); await t.photo(); await t.clic("#p-ok");
    await t.demande("admin_programme_enregistrer", { p_titre: "Nouveau test", p_debut: "2027-01-28T18:00", p_visible: false }); await t.cache("#programme-modal");
  } },
  { nom: "admin code oublié", roles: A, async faire(t) {
    await t.onglet("admin"); await t.clic("#ouvrir-oubli"); await t.saisir("#o-pseudo", "jou"); await t.clic("#o-chercher");
    await t.texte("#o-liste", "Compte admin : code non modifiable"); await t.photo();
    await t.bouton("Donner un nouveau code", "#o-liste"); await t.texte("#nouveau-code", "0000"); await t.clic("#o-fermer"); await t.cache("#oubli-modal");
  } },
  { nom: "admin file d'attente", roles: A, async faire(t) {
    await t.menu("menu-resto"); await t.bouton("File d'attente", "#menu-onglets"); await t.texte("#menu-corps", "Dans quel lieu"); await t.photo();
    await t.bouton("Pinède", "#menu-corps"); await t.demande("admin_choisir_lieu", { p_lieu: "pinede" });
    await t.texte("#menu-corps", "Ton lieu : Pinède"); await t.photo();
    await t.bouton("Préparer", "#menu-corps .carte"); await t.texte("#menu-corps .st", "En préparation");
    await t.bouton("Prête", "#menu-corps .carte"); await t.demande("admin_commande_statut", { p_id: 41, p_statut: "prete" }); await t.demande("notifier", { commande_id: 41 });
    await t.bouton("Livrée", "#menu-corps .carte"); await t.texte("#menu-corps", "Aucune commande en cours");
  } },
  { nom: "admin pause des commandes", roles: A, async faire(t) {
    await t.menu("menu-resto"); await t.bouton("Mettre les commandes en pause", "#etat-commandes"); await t.saisir("#pa-message", "Pause de test"); await t.photo(); await t.clic("#pa-ok");
    await t.demande("admin_etat_commandes", { p_ouvertes: false, p_message: "Pause de test" }); await t.texte("#etat-commandes", "Pause de test");
    await t.bouton("Rouvrir les commandes", "#etat-commandes"); await t.demande("admin_etat_commandes", { p_ouvertes: true });
  } },
  { nom: "admin gérer le menu", roles: A, async faire(t) {
    await t.menu("menu-resto"); await t.bouton("Gérer le menu", "#menu-onglets"); await t.texte("#menu-corps", "Caché sous 200 pts"); await t.photo();
    await t.bouton("Nouvel article", "#menu-corps"); await t.saisir("#m-nom", "Nouveau test"); await t.saisir("#m-stock", "20"); await t.photo(); await t.clic("#m-ok");
    await t.demande("admin_menu_enregistrer", { p_id: null, p_nom: "Nouveau test", p_stock: 20, p_prix: 0 }); await t.cache("#article-modal");
  } },
  { nom: "admin la liste", roles: A, async faire(t) {
    await t.menu("menu-liste-membres"); await t.texte("#liste-membres", "Membre masqué (masqué)"); await t.photo();
    await t.choisir("#resp-exte", "1"); await t.demande("admin_responsable", { p_lieu: "exte", p_membre: 1 });
    await t.bouton("Nouveau membre", "#liste-membres"); await t.saisir("#mb-nom", "Membre C"); await t.saisir("#mb-tel", "12"); await t.clic("#mb-ok");
    await t.texte("#mb-erreur", "Numéro invalide"); await t.saisir("#mb-tel", "06 39 98 00 09"); await t.photo(); await t.clic("#mb-ok");
    await t.demande("admin_membre_enregistrer", { p_nom: "Membre C", p_telephone: "0639980009" }); await t.cache("#membre-modal");
  } },
  { nom: "admin aide VSS", roles: A, async faire(t) {
    await t.menu("menu-vss"); await t.texte("#vss-contacts", "Contact masqué (masqué)"); await t.photo();
    await t.bouton("Modifier", "#vss-contacts"); await t.photo(); await t.clic("#v-ok"); await t.demande("admin_vss_enregistrer", { p_id: 1, p_telephone: "0639980002" }); await t.cache("#vss-modal");
  } }
];

// ===== ESSAI LIBRE =====
const ACTIONS = {
  clic: (t, a) => t.clic(a),                                                   // clic #menu-btn
  saisir: (t, a) => { const [, s, v] = a.match(/^(\S+)\s?(.*)$/); return t.saisir(s, v); },     // saisir #pseudo Bob
  choisir: (t, a) => { const [, s, v] = a.match(/^(\S+)\s?(.*)$/); return t.choisir(s, v); },   // choisir #f-diff moyen
  attendre: (t, a) => /^\d+$/.test(a) ? t.page.waitForTimeout(Math.min(+a, 20000)) : t.voir(a),   // attendre 500, ou attendre #menu-corps
  texte: async (t, a) => t.dire("\n[" + a + "]\n" + await t.page.locator(a).first().innerText({ timeout: ATTENTE })),
  adresse: (t, a) => t.ouvrir(a),                                              // adresse ?v=commandes
  photo: (t, a) => t.photo(a)
};

// ===== LANCEMENT =====
function lireOptions(args) {
  const o = { roles: ["visiteur", ...TOUS], tels: ["iphone", "android"], seulement: "", faire: null, liste: false };
  const refuser = m => { console.error(m); process.exit(3); };
  while (args.length) {
    const a = args.shift();
    if (a === "--liste") o.liste = true;
    else if (a === "--faire") { o.faire = args.splice(0); if (!o.faire.length) refuser("--faire attend au moins une action"); }
    else if (a === "--seulement") o.seulement = (args.shift() || "").toLowerCase();
    else if (a === "--role") { o.roles = [args.shift()]; if (!["visiteur", ...TOUS].includes(o.roles[0])) refuser("Rôle : visiteur, joueur ou admin"); }
    else if (a === "--tel") { o.tels = [args.shift()]; if (!["iphone", "android"].includes(o.tels[0])) refuser("Téléphone : iphone ou android"); }
    else refuser("Option inconnue : " + a);
  }
  return o;
}

async function ouvrirNavigateur(tel, avis) {
  // Deuxième protection : ce relais n'existe pas, donc une requête oubliée ne peut pas sortir sur Internet
  const options = { proxy: { server: "http://127.0.0.1:9" } };
  if (tel === "iphone") {
    try { return { nav: await playwright.webkit.launch(options), appareil: playwright.devices["iPhone 13"] }; }
    catch { avis.add("Le moteur de Safari n'est pas installé : l'iPhone est imité avec Chromium, à la bonne taille mais sans ses bugs propres. Pour l'avoir : bash tests-ecrans/installer.sh"); }
  }
  const nav = await playwright.chromium.launch({ ...options, args: ["--use-fake-device-for-media-stream", "--use-fake-ui-for-media-stream"] });
  return { nav, appareil: playwright.devices[tel === "iphone" ? "iPhone 13" : "Pixel 7"] };
}

async function nouvellePage(nav, appareil, tel, role) {
  const { defaultBrowserType, ...reglages } = appareil;
  const contexte = await nav.newContext({ ...reglages, locale: "fr-FR", timezoneId: "Europe/Paris", serviceWorkers: "block" });
  const page = await contexte.newPage();
  page.setDefaultTimeout(ATTENTE);
  const t = new Essai(page, role);
  t.tel = tel;
  await contexte.route("**/*", route => repondre(route, t).catch(e => { if (!page.isClosed()) t.probleme("Outil d'essai : " + e.message); }));
  await contexte.routeWebSocket("**/*", ws => { t.probleme("Connexion en direct bloquée : " + new URL(ws.url()).host); ws.close(); });
  page.on("pageerror", e => t.probleme("Erreur JavaScript : " + e.message + (String(e.stack).match(/essai\.invalid\/([\w.-]*:\d+)/) ? " (" + (RegExp.$1.startsWith(":") ? "index.html" : "") + RegExp.$1 + ")" : "")));
  page.on("dialog", d => { t.dialogues.push(d.message()); d.accept(); });
  return { contexte, t };
}

// Message court et lisible : dit quel élément manque, au lieu du long message de Playwright
function resume(e) {
  const m = String(e.message || e), cible = m.match(/waiting for (.+)/);
  if (/Timeout \d+ms exceeded/.test(m)) return cible ? "Introuvable, caché ou impossible à toucher : " + cible[1].replace(/\.first\(\)/g, "").trim() : "Délai dépassé";
  return m.split("\n")[0].replace(/^(locator|page)\.\w+: /, "");
}

async function main() {
  const o = lireOptions(process.argv.slice(2));
  if (o.liste) return ESSAIS.forEach(e => console.log(e.nom + " (" + e.roles.join(", ") + ")"));
  fs.rmSync(CAPTURES, { recursive: true, force: true });
  fs.mkdirSync(CAPTURES, { recursive: true });
  const avis = new Set(), echecs = [];
  let reussis = 0;

  // Les téléphones et les rôles sont essayés en même temps ; chaque groupe affiche ses résultats quand il a fini
  await Promise.all(o.tels.map(async tel => {
    const { nav, appareil } = await ouvrirNavigateur(tel, avis);
    await Promise.all(o.roles.map(async role => {
      const lignes = [], dire = l => lignes.push(l);
      const liste = o.faire ? [{ nom: "essai libre", async faire(t) {
        for (const ligne of o.faire) {
          const [, verbe, reste] = ligne.match(/^(\S+)\s*(.*)$/) || [];
          if (!Object.hasOwn(ACTIONS, verbe || "")) throw new Error("Action inconnue : " + ligne);
          try { await ACTIONS[verbe](t, reste); } catch (e) { throw new Error("« " + ligne + " » : " + resume(e)); }
        }
      } }] : ESSAIS.filter(e => e.roles.includes(role) && e.nom.toLowerCase().includes(o.seulement)).sort((a, b) => !!a.dernier - !!b.dernier);
      if (!liste.length) return;
      const { contexte, t } = await nouvellePage(nav, appareil, tel, role);
      t.dire = dire;
      const noter = (nom, problemes) => { echecs.push({ ou: tel + ", " + role + ", " + nom, problemes }); dire("  ÉCHEC  " + nom); problemes.forEach(p => dire("         - " + p)); };
      dire("\n" + tel + ", " + role);

      if (role !== "visiteur") {
        t.nom = "connexion";
        try { await t.ouvrirConnecte(); }
        catch (e) {
          await t.photo().catch(() => {});
          noter("connexion", [resume(e), ...t.problemes, "Les " + liste.length + " essais suivants n'ont pas pu être faits"]);
          console.log(lignes.join("\n")); await contexte.close(); return;
        }
        if (t.problemes.length) noter("connexion", t.problemes);
      }
      for (const e of liste) {
        t.remise(e.base || role); t.nom = e.nom;
        try {
          if (role === "visiteur") { await contexte.clearCookies(); await t.page.goto(SITE + "manifest.json"); await t.page.evaluate(() => { localStorage.clear(); sessionStorage.clear(); }); }
          await t.ouvrir();
          await e.faire(t);
          await t.page.waitForTimeout(200);
        } catch (err) { t.problemes.unshift(resume(err)); }
        await t.controler().catch(err => t.probleme("Contrôle impossible : " + resume(err)));
        await t.photo().catch(() => {});
        t.manques.forEach(m => avis.add(m));
        if (t.problemes.length) noter(e.nom, t.problemes);
        else { reussis++; dire("  ok     " + e.nom); }
      }
      console.log(lignes.join("\n"));
      await contexte.close();
    }));
    await nav.close();
  }));
  if (!reussis && !echecs.length) { console.error("Aucun essai ne correspond. Noms possibles : node tests-ecrans/essai.js --liste"); process.exit(3); }
  if (avis.size) { console.log("\nÀ savoir :"); avis.forEach(a => console.log("  - " + a)); }
  console.log("\n" + reussis + " essais réussis, " + echecs.length + " en échec. Captures : tests-ecrans/captures/");
  process.exitCode = echecs.length ? 1 : 0;
}
main().catch(e => { console.error("L'outil d'essai s'est arrêté : " + e.message); process.exit(3); });
