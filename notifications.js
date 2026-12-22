// ===== NOTIFICATIONS PUSH (notifications.sql, sw.js et Edge Function « notifier ») =====
// Clé PUBLIQUE d'envoi : elle peut être dans le dépôt. La clé privée est uniquement dans les secrets Supabase.
const PUSH_CLE = "BGT9aYl3_hxdMDyYmpYAEpkQHLfqWEE8fdSiESrP_RnJefzcp7lK4MAZcIYnreZYsq4i2XkDGckvMQp8mBIlAO4";
const PUSH_PAUSE = 15;      // secondes entre deux groupes de 100, pour que tout le monde n'ouvre pas l'appli en même temps

const pushPossible = "serviceWorker" in navigator && "PushManager" in window && "Notification" in window;
const surIphone = /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);
const pushAppliInstallee = navigator.standalone === true || matchMedia("(display-mode: standalone)").matches;
if (pushPossible) {
  navigator.serviceWorker.register("sw.js").catch(e => console.warn("Service worker :", e));
  navigator.serviceWorker.addEventListener("message", e => {
    if (e.data === "annonce") { oublier("infos"); afficherInfosAccueil(); }
    if (e.data === "commande") ouvrirMesCommandes();
  });
}

// Appui sur la notification d'une commande : appli déjà ouverte (ci-dessus) ou fermée (adresse avec ?v=commandes)
async function ouvrirMesCommandes() {
  const { data: { session } } = await db.auth.getSession();
  if (session) { menuOnglet = "mes"; aller("menu"); }
}
if (new URLSearchParams(location.search).get("v") === "commandes") {
  history.replaceState(null, "", location.pathname);
  ouvrirMesCommandes();
}

// format attendu par le navigateur pour la clé
const pushCleOctets = () => Uint8Array.from(atob(PUSH_CLE.replace(/-/g, "+").replace(/_/g, "/")), c => c.charCodeAt(0));

async function pushAbonnement() {
  if (!pushPossible || Notification.permission !== "granted") return null;
  const sw = await navigator.serviceWorker.getRegistration();
  return sw ? sw.pushManager.getSubscription() : null;
}

// Enregistre ce téléphone dans Supabase, et retient pour quel compte
async function pushEnregistrer(abonnement) {
  const { data: { session } } = await db.auth.getSession();
  if (!session) throw new Error("non connecté");
  const { endpoint, keys } = abonnement.toJSON();
  const { error } = await db.rpc("push_abonner", { p_endpoint: endpoint, p_p256dh: keys.p256dh, p_auth: keys.auth });
  if (error) throw error;
  localStorage.setItem("push-compte", pushMarque(session.user.id, endpoint));
}
// Ce qui a été enregistré : quel compte, quel jour, quelle adresse de notification
const pushMarque = (compte, endpoint) => [compte, new Date().toLocaleDateString("sv-SE"), endpoint].join(" ");
const pushSabonner = sw => sw.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: pushCleOctets() });

// À l'ouverture de l'appli : réenregistre ce téléphone une fois par jour, ou si son compte ou son adresse a changé.
// Sans cela, un téléphone effacé de Supabase afficherait « activées » sans plus jamais rien recevoir.
db.auth.onAuthStateChange((_, session) => {
  if (!session) return;
  setTimeout(async () => {
    try {
      let a = await pushAbonnement();
      // abonnement perdu par le téléphone alors que le joueur ne l'a pas désactivé : on le refait
      if (!a && localStorage.getItem("push-compte") && pushPossible && Notification.permission === "granted")
        a = await pushSabonner(await navigator.serviceWorker.ready);
      if (a && localStorage.getItem("push-compte") !== pushMarque(session.user.id, a.endpoint)) await pushEnregistrer(a);
    }
    catch (e) { console.warn("Notifications :", e.message); }
  }, 0);
});

async function afficherNotifications() {
  const actif = !!(await pushAbonnement().catch(() => null));
  const refuse = pushPossible && Notification.permission === "denied";
  $("n-etat").textContent =
    !pushPossible && surIphone && !pushAppliInstallee ? "Sur iPhone, installe d'abord l'appli : dans Safari, bouton Partager, puis « Sur l'écran d'accueil ». Ouvre-la ensuite depuis sa nouvelle icône et reviens ici."
    : !pushPossible ? (surIphone ? "Ton iPhone est trop ancien : il faut iOS 16.4 ou plus récent." : "Ce navigateur ne gère pas les notifications. Essaie avec Chrome.")
    : refuse ? "Tu as refusé les notifications. Pour les recevoir, autorise San Andreas dans les réglages de ton téléphone."
    : actif ? "Les notifications sont activées sur ce téléphone."
    : "Reçois les annonces importantes même quand l'appli est fermée.";
  $("n-activer").classList.toggle("hidden", !pushPossible || refuse || actif);
  $("n-couper").classList.toggle("hidden", !actif);
  $("n-test").classList.toggle("hidden", !actif || !admin);
  $("n-fermer").textContent = pushPossible && !refuse && !actif ? "Plus tard" : "Fermer";
}

// Propose les notifications à la fin de l'inscription, et une seule fois par téléphone après une connexion
// (sur iPhone, l'appli installée est à part de Safari : le joueur s'y reconnecte, c'est là qu'on peut lui demander).
let pushProposee = false;
function pushProposer(inscription) {
  const aInstaller = !pushPossible && surIphone && !pushAppliInstallee;
  const aDemander = pushPossible && Notification.permission === "default";
  if (inscription ? !aInstaller && !aDemander : !aDemander || localStorage.getItem("push-propose")) return;
  localStorage.setItem("push-propose", "1");
  pushProposee = true;
  $("n-erreur").textContent = "";
  $("notifs-modal").classList.remove("hidden");
  afficherNotifications();
}

$("menu-notifs").addEventListener("click", () => {
  $("parametres-modal").classList.add("hidden");
  pushProposee = false;
  $("n-erreur").textContent = "";
  $("notifs-modal").classList.remove("hidden");
  afficherNotifications();
  // ouvrir cet écran vérifie aussi que Supabase connaît bien ce téléphone
  pushAbonnement().then(a => a && pushEnregistrer(a)).catch(e => { $("n-erreur").textContent = "Erreur : " + e.message; });
});
$("n-fermer").addEventListener("click", () => $("notifs-modal").classList.add("hidden"));

// Lance une action en bloquant son bouton, et affiche l'erreur éventuelle
async function pushAction(id, action) {
  $("n-erreur").textContent = "";
  $(id).disabled = true;
  try { await action(); } catch (e) { $("n-erreur").textContent = "Erreur : " + e.message; }
  $(id).disabled = false;
  afficherNotifications();
}

$("n-activer").addEventListener("click", () => pushAction("n-activer", async () => {
  // la demande doit venir en tout premier après l'appui, sinon l'iPhone la refuse
  if (await Notification.requestPermission() !== "granted") return;
  const sw = await navigator.serviceWorker.ready;
  const abonnement = await sw.pushManager.getSubscription()
    || await pushSabonner(sw);
  try { await pushEnregistrer(abonnement); }
  catch (e) { await abonnement.unsubscribe(); throw e; }     // sinon l'écran dirait « activées » à tort
  message("Notifications activées !");
  if (pushProposee) $("notifs-modal").classList.add("hidden");     // fin de l'inscription : on arrive sur l'accueil
}));

$("n-couper").addEventListener("click", () => pushAction("n-couper", async () => {
  const abonnement = await pushAbonnement();
  if (!abonnement) return;
  const { error } = await db.rpc("push_desabonner", { p_endpoint: abonnement.endpoint });
  if (error) throw error;
  await abonnement.unsubscribe();
  localStorage.removeItem("push-compte");
}));

// ----- Envoi (admin) -----
const PUSH_ERREURS = {
  reserve_admin: "réservé aux admins",
  annonce_terminee: "cette annonce n'est plus affichée",
  secrets_manquants: "les clés VAPID_PUBLIC et VAPID_PRIVATE manquent dans Supabase"
};
async function pushAppeler(corps) {
  const { data, error } = await db.functions.invoke("notifier", { body: corps });
  if (!error) return data;
  const r = error.context && error.context.json ? await error.context.json().catch(() => null) : null;
  throw new Error((r && (PUSH_ERREURS[r.erreur] || r.erreur || r.message)) || "la fonction « notifier » ne répond pas");
}

$("n-test").addEventListener("click", () => pushAction("n-test", async () => {
  const r = await pushAppeler({ test: true });
  if (!r.envoyes) throw new Error("aucun envoi réussi (" + r.echecs + " échec, " + r.disparus + " téléphone disparu)");
  message("Test envoyé : regarde tes notifications.");
}));

// Commande prête ou annulée : prévient le joueur. Un échec n'empêche jamais la commande de continuer.
async function pushCommande(commande) {
  try {
    const r = await pushAppeler({ commande_id: commande.id });
    message(r.envoyes ? commande.pseudo + " : notification envoyée." : commande.pseudo + " : pas de notification sur son téléphone.");
  } catch (e) { console.warn("Notification de commande :", e.message); }
}

let pushEnCours = false;
async function pushEnvoyer(annonceId) {
  if (pushEnCours) { message("Un envoi est déjà en cours."); return; }
  pushEnCours = true;
  let envoyes = 0, echecs = 0, raisons = [];
  try {
    for (;;) {
      const r = await pushAppeler({ annonce_id: annonceId });
      envoyes += r.envoyes; echecs += r.echecs; raisons = [...new Set([...raisons, ...(r.raisons || [])])].slice(0, 3);
      if (!r.restants) break;
      $("a-push-etat").textContent = "Envoi en cours : " + envoyes + " envoyées, encore " + r.restants + ". Garde l'appli ouverte.";
      await new Promise(ok => setTimeout(ok, PUSH_PAUSE * 1000));
    }
    $("a-push-etat").textContent = "Notification envoyée à " + envoyes + " téléphone(s)" + (echecs ? ", " + echecs + " échec(s) : " + raisons.join(" ; ") : "") + ".";
  } catch (e) {
    $("a-push-etat").textContent = "Envoi interrompu après " + envoyes + " téléphone(s) : " + e.message + ". Tu peux le reprendre plus bas.";
  }
  pushEnCours = false;
  listerAnnonces();
}

// Si notifications.sql n'est pas lancé dans Supabase, la case reste cachée et les annonces marchent comme avant.
async function pushEtat() {
  const { data, error } = await db.rpc("push_etat");
  $("a-push-ligne").classList.toggle("hidden", !!error);
  if (error) return null;
  $("a-push-nb").textContent = data.abonnes;
  return data;
}
// Bouton sous une annonce : absent si la notification est déjà partie
function pushBouton(etat, annonce) {
  const envoi = etat && etat.envois.find(x => x.annonce_id === annonce.id);
  if (!etat || pushEnCours || (envoi && envoi.termine)) return "";
  return bouton(envoi ? "Reprendre l'envoi" : "Envoyer en notification", "petit", () => {
    if (confirm("Envoyer cette annonce en notification ?")) pushEnvoyer(annonce.id);
  });
}
