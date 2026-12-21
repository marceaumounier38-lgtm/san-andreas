// ===== MUSIQUE =====
// Chargé après le script principal de index.html : utilise $, el, aller, message, VUES et db.
//
// POUR AJOUTER UN MORCEAU : mets le MP3 et la pochette (image carrée) dans le dossier « musique »,
// puis ajoute une ligne ici. Noms de fichiers sans espace ni accent, majuscules identiques.
// Tant que la liste est vide, « Musique » n'apparaît pas dans le menu.
// Le dépôt est public : n'envoie un morceau (git push) que le jour où il peut être écouté par tous.
const MORCEAUX = [
  { titre: "Son de test 1", artiste: "San Andreas", fichier: "musique/test1.mp3", pochette: "icon-512.png" },   // TEST : à supprimer
  { titre: "Son de test 2", artiste: "San Andreas", fichier: "musique/test2.mp3", pochette: "icon-512.png" },   // TEST : à supprimer
  // { titre: "Titre 1", artiste: "San Andreas", fichier: "musique/morceau1.mp3", pochette: "musique/pochette1.jpg" },
  // { titre: "Titre 2", artiste: "San Andreas", fichier: "musique/morceau2.mp3", pochette: "musique/pochette2.jpg" },
];

(() => {
  const ICONE_LECTURE = '<svg width="22" height="22" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M8 5v14l11-7z"/></svg>';
  const ICONE_PAUSE = '<svg width="22" height="22" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M6 5h4v14H6zM14 5h4v14h-4z"/></svg>';

  // Un seul lecteur pour toute l'appli : la musique continue quand on change d'écran.
  const audio = new Audio();
  audio.preload = "none";      // rien n'est téléchargé avant le premier appui
  let actuel = -1;             // numéro du morceau choisi (-1 = aucun)
  let glisse = false;          // vrai pendant que le doigt déplace la barre
  let cartes = [];

  const temps = s => isFinite(s) ? Math.floor(s / 60) + ":" + String(Math.floor(s % 60)).padStart(2, "0") : "-:--";

  function lancer() {
    audio.play().catch(e => {
      // AbortError : on a changé de morceau entre-temps. Les fichiers illisibles sont gérés par l'événement « error ».
      if (e.name === "NotAllowedError") message("Appuie encore une fois pour lancer la musique");
    });
  }

  function choisir(i) {
    if (i === actuel) { if (audio.paused) lancer(); else audio.pause(); return; }
    actuel = i;
    audio.src = MORCEAUX[i].fichier;
    lancer();
    infosTelephone();
    afficher();
  }

  function arreter() {
    if (actuel < 0) return;
    actuel = -1;
    audio.pause();
    audio.removeAttribute("src");
    audio.load();
    if ("mediaSession" in navigator) navigator.mediaSession.metadata = null;
    afficher();
  }

  // Titre, pochette et boutons sur l'écran verrouillé du téléphone
  function infosTelephone() {
    if (!("mediaSession" in navigator) || !window.MediaMetadata) return;
    const m = MORCEAUX[actuel];
    navigator.mediaSession.metadata = new MediaMetadata({
      title: m.titre, artist: m.artiste, artwork: [{ src: new URL(m.pochette, location.href).href }]
    });
  }
  function boutonsTelephone() {
    if (!("mediaSession" in navigator)) return;
    const actions = {
      play: lancer,
      pause: () => audio.pause(),
      previoustrack: () => { if (actuel > 0) choisir(actuel - 1); else audio.currentTime = 0; },
      nexttrack: () => { if (actuel >= 0) choisir((actuel + 1) % MORCEAUX.length); },
      seekto: d => { audio.currentTime = d.seekTime; }
    };
    for (const [nom, action] of Object.entries(actions)) {
      try { navigator.mediaSession.setActionHandler(nom, action); } catch (e) {}   // action inconnue de ce téléphone
    }
  }

  // ===== AFFICHAGE =====
  function pochette(m) {
    const i = el("img", "mu-pochette");
    i.alt = "";
    i.src = m.pochette;
    return i;
  }

  function creerCartes() {
    cartes = MORCEAUX.map((m, n) => {
      const carte = el("div", "carte");
      const ligne = el("div", "mu-ligne");
      const textes = el("div", "mu-textes");
      textes.append(el("b", "", m.titre), el("span", "", m.artiste));
      const bouton = el("button", "rond");
      bouton.type = "button";
      bouton.addEventListener("click", () => choisir(n));
      ligne.append(pochette(m), textes, bouton);

      const suivi = el("div", "mu-suivi hidden");
      const ecoule = el("span", "", "0:00"), duree = el("span", "", "-:--");
      const barre = el("input");
      barre.type = "range"; barre.min = 0; barre.max = 1000; barre.value = 0;
      barre.setAttribute("aria-label", "Position dans " + m.titre);
      barre.addEventListener("input", () => { glisse = true; ecoule.textContent = temps(barre.value / 1000 * audio.duration); });
      barre.addEventListener("change", () => {
        glisse = false;
        if (isFinite(audio.duration)) audio.currentTime = barre.value / 1000 * audio.duration;
        avancer();
      });
      suivi.append(ecoule, barre, duree);
      carte.append(ligne, suivi);
      return { carte, bouton, suivi, ecoule, barre, duree };
    });
    $("liste-musique").replaceChildren(...cartes.map(c => c.carte));
  }

  function afficher() {
    const joue = actuel >= 0 && !audio.paused;
    cartes.forEach((c, n) => {
      const ici = n === actuel;
      c.carte.classList.toggle("mu-actif", ici);
      c.suivi.classList.toggle("hidden", !ici);
      c.bouton.innerHTML = ici && joue ? ICONE_PAUSE : ICONE_LECTURE;
      c.bouton.setAttribute("aria-label", (ici && joue ? "Pause : " : "Écouter : ") + MORCEAUX[n].titre);
    });
    $("mini-lecteur").classList.toggle("hidden", actuel < 0);
    if (actuel >= 0) {
      $("ml-titre").textContent = MORCEAUX[actuel].titre;
      $("ml-lecture").innerHTML = joue ? ICONE_PAUSE : ICONE_LECTURE;
      $("ml-lecture").setAttribute("aria-label", joue ? "Pause" : "Lecture");
    }
    avancer();
  }

  function avancer() {
    if (actuel < 0) return;
    const part = isFinite(audio.duration) && audio.duration > 0 ? audio.currentTime / audio.duration : 0;
    $("ml-avance").style.width = part * 100 + "%";
    if (glisse) return;
    const c = cartes[actuel];
    c.barre.value = part * 1000;
    c.ecoule.textContent = temps(audio.currentTime);
    c.duree.textContent = temps(audio.duration);
  }

  if (!MORCEAUX.length) return;
  VUES.push("musique");
  creerCartes();
  boutonsTelephone();
  ["play", "pause"].forEach(e => audio.addEventListener(e, afficher));   // aussi quand le téléphone coupe le son (appel…)
  ["timeupdate", "durationchange"].forEach(e => audio.addEventListener(e, avancer));
  audio.addEventListener("ended", () => { if (actuel + 1 < MORCEAUX.length) choisir(actuel + 1); });
  audio.addEventListener("error", () => {
    if (actuel < 0) return;
    arreter();      // un nouvel appui sur le morceau réessaie depuis le début
    message("Morceau impossible à charger");
  });
  $("menu-musique").classList.remove("hidden");
  $("menu-musique").addEventListener("click", () => { fermerMenu(); aller("musique"); });
  $("ml-ouvrir").addEventListener("click", () => aller("musique"));
  $("ml-lecture").addEventListener("click", () => choisir(actuel));
  $("ml-fermer").addEventListener("click", arreter);
  db.auth.onAuthStateChange(evenement => { if (evenement === "SIGNED_OUT") arreter(); });
  afficher();
})();
