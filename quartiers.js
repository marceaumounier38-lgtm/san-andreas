// ===== GUERRE DES QUARTIERS =====
// Chargé après le script principal de index.html : utilise $, el, garder, db, equipesListe, monEquipe et jourDe.
// Les règles et les résultats sont calculés dans Supabase (quartiers.sql) : ici on ne fait qu'afficher.
// La carte est dessinée en code (SVG, 2000 x 1136) d'après la carte du groupe.

// Pour chaque territoire : contour, bâtiments [x, y, largeur, hauteur, rotation], position du numéro et du nom
const QUARTIERS = {
  clavieres: { nom: "Clavières", num: [304, 750], texte: [312, 868],
    forme: "M237 676Q275 672 335 710L478 755Q500 770 498 815Q495 895 465 893Q430 893 400 872Q370 865 362 900Q345 1005 313 1012Q215 995 126 953L117 932Z",
    bat: [[215, 727, 47, 68], [375, 735, 102, 56, 12], [170, 909, 80, 51], [272, 926, 63, 51]] },
  croupillac: { nom: "Croupillac", num: [816, 415], texte: [822, 545],
    forme: "M645 685L625 525Q625 495 655 482L750 437Q800 345 865 318Q965 280 980 325Q1003 430 1005 610Q1000 650 945 654Q790 665 645 685Z",
    bat: [[835, 341, 125, 147], [727, 463, 51, 51], [650, 500, 51, 51], [670, 591, 91, 39]] },
  basse_meuh_ouest: { nom: "Basse Meuh Ouest", num: [1380, 494], texte: [1660, 730],
    forme: "M1297 252L1325 363L1387 422L1455 388Q1500 378 1501 400L1500 500L1478 605Q1465 640 1440 625L1350 510Q1240 430 1202 330Q1198 305 1212 295Z",
    bat: [[1227, 318, 51, 40], [1409, 437, 57, 32], [1403, 545, 51, 32]] },
  basse_meuh_est: { nom: "Basse Meuh Est", num: [1465, 256], texte: [1690, 78],
    forme: "M1314 244Q1420 215 1510 140Q1575 100 1605 145Q1625 190 1590 245Q1550 320 1512 357Q1430 375 1345 363Z",
    bat: [[1340, 207, 205, 17, -23], [1330, 241, 226, 17, -21], [1335, 281, 227, 17, -20]] },
  pinede: { nom: "Pinède", num: [1768, 360], texte: [1775, 580],
    forme: "M1675 375Q1675 232 1770 232Q1862 240 1861 385Q1855 522 1797 523Q1730 510 1675 375Z",
    bat: [[1712, 280, 44, 180, -12], [1788, 304, 46, 50, 20]] }
};

const CARTE_FOND = (() => {
  const VERTS = ["M1510 0H2000V668L1612 658Q1530 620 1530 500Q1620 390 1660 228Q1630 130 1510 75Z", "M489 188L1012 160L1018 215Q750 270 489 265Z",
    "M216 455L345 440L385 540L296 612Z", "M672 750Q860 725 1050 772L1057 897Q930 845 783 863Q715 830 672 750Z",
    "M1136 818Q1240 795 1341 840L1363 965Q1240 985 1148 935Z", "M1614 862Q1800 820 2000 882V1020Q1800 975 1637 1000Z", "M0 975L102 943L134 1136H0Z"];
  const PETITES = "M375 306L330 455M488 297L455 560M240 345L545 387L602 465M330 440L580 522M0 635L426 560M1010 270L1028 650M1138 0L1185 170L1142 345M1040 100L1185 170" +
    "M650 705L705 860L1070 942M498 815L635 908L705 860L910 1136M635 908L548 1136M340 1022L372 1136M0 838L114 1000M0 1130L92 1056" +
    "M1260 725L1284 885L1250 1136M1115 958L1284 885L1420 968M1470 383Q1505 400 1510 490Q1525 595 1570 602Q1600 598 1608 533L1855 478Q1885 460 1881 362L1948 590L1955 772L1705 796L1475 1025M1705 796L2000 1130";
  const GRANDES = "M165 0Q205 120 160 215Q215 420 426 556Q520 590 556 693M426 556Q440 690 600 810Q800 940 945 1136M170 252Q380 240 555 293Q800 300 1030 238" +
    "M556 693Q850 705 1030 655L1080 708L1374 700M1398 0Q1400 110 1365 170L1280 235Q1220 300 1139 351L1070 371M1139 351L1280 485Q1380 550 1376 700Q1400 900 1482 1136";
  const AVENUE = "M1028 0Q1030 200 1060 370Q1090 560 1082 710Q1080 900 1115 1136";
  const RONDS = [[426, 556, 26], [556, 693, 21], [1082, 710, 31], [1139, 351, 21], [1374, 700, 21]];
  const RUES = [["M205 245Q235 370 350 470", "Avenue Gaston Ribot"], ["M600 275Q760 272 910 240", "Boulevard Charles Péguy"],
    ["M708 738Q860 728 990 706", "Avenue Vincent d'Indy"], ["M1118 850Q1125 980 1142 1110", "Avenue de Croupillac"], ["M1424 838Q1440 940 1482 1070", "Chemin de Perusse"]];
  const trait = (d, couleur, l) => `<path d="${d}" fill="none" stroke="${couleur}" stroke-width="${l}" stroke-linecap="round" stroke-linejoin="round"/>`;
  return `<rect width="2000" height="1136" fill="#CFC39A"/>` + VERTS.map(d => `<path d="${d}" fill="#8FA567"/>`).join("") +
    trait("M-20 275Q120 135 475 75L728 118Q880 100 1020 0", "#5F86AB", 46) +
    trait(PETITES, "#6F6753", 17) + trait(PETITES, "#E6DECA", 12) + trait(GRANDES, "#4A463C", 34) + trait(GRANDES, "#F1ECDB", 26) +
    trait(AVENUE, "#33322F", 46) + trait(AVENUE, "#8A8984", 36) +
    RONDS.map(([x, y, r]) => `<circle cx="${x}" cy="${y}" r="${r}" fill="#F1ECDB"/><circle cx="${x}" cy="${y}" r="${r * .45}" fill="#8FA567"/>`).join("") +
    `<g class="q-rues">` + RUES.map(([d, nom], i) => `<path id="q-rue${i}" d="${d}" fill="none"/><text><textPath href="#q-rue${i}">${nom}</textPath></text>`).join("") + `</g>`;
})();

// Que des textes fixes et des couleurs vérifiées par Supabase (#RRGGBB) dans ce dessin
function dessinerCarte(jours, equipes, aujourdhui) {
  const zones = [], noms = [];
  jours.forEach(j => {
    const q = QUARTIERS[j.territoire];
    if (!q) return;
    const e = equipes.get(j.equipe_id), enJeu = j.jour === aujourdhui && !j.fige;
    const couleur = e ? e.couleur : "#F5E9C8";
    zones.push(`<path d="${q.forme}" fill="${couleur}" fill-opacity="${e ? .62 : .4}" stroke="${e ? couleur : enJeu ? "#FFD04A" : "#4A463C"}" stroke-width="${e || enJeu ? 13 : 7}" stroke-linejoin="round"${enJeu ? ' class="q-enjeu"' : ""}/>` +
      `<g fill="#14082B" fill-opacity=".28">` + q.bat.map(([x, y, l, h, r]) => `<rect x="${x}" y="${y}" width="${l}" height="${h}"${r ? ` transform="rotate(${r} ${x + l / 2} ${y + h / 2})"` : ""}/>`).join("") + `</g>`);
    noms.push(`<circle cx="${q.num[0]}" cy="${q.num[1]}" r="40" fill="${e ? couleur : enJeu ? "#FFD04A" : "#F5E9C8"}" stroke="#14082B" stroke-width="7"/>` +
      `<text class="q-num" x="${q.num[0]}" y="${q.num[1] + 19}">${j.numero}</text><text class="q-nom" x="${q.texte[0]}" y="${q.texte[1]}">${q.nom}</text>`);
  });
  $("q-carte").innerHTML = `<svg viewBox="0 0 2000 1136" role="img" aria-label="Carte des quartiers">${CARTE_FOND}${zones.join("")}${noms.join("")}</svg>`;
}

function dessinerQuartiers(g) {
  const equipes = new Map(equipesListe.map(e => [e.id, e]));
  const nomEquipe = id => equipes.has(id) ? equipes.get(id).nom : "Personne";
  const nombre = n => Number(n).toLocaleString("fr-FR", { minimumFractionDigits: 1, maximumFractionDigits: 1 });
  const date = j => jourDe(j.jour + "T12:00:00Z");
  const pluriel = (n, mot) => n + " " + mot + (n > 1 ? "s" : "");
  const ligne = (id, nom, info, terne) => {
    const l = el("div", "eq-ligne" + (id !== null && id === monEquipe ? " mienne" : "") + (terne ? " q-terne" : ""));
    const p = el("span", "pastille");
    if (equipes.has(id)) p.style.background = equipes.get(id).couleur;
    l.append(p, el("span", "eq-nom", nom), el("span", "eq-info", info));
    return l;
  };
  dessinerCarte(g.jours, equipes, g.aujourdhui);

  const blocs = [], enJeu = g.jours.find(j => j.jour === g.aujourdhui), suivant = g.jours.find(j => j.jour > g.aujourdhui);
  const fini = g.jours.every(j => j.fige), premier = g.bilan[0];
  if (fini) {
    blocs.push(el("p", "pause", premier.territoires ? nomEquipe(premier.equipe_id) + " remporte la guerre des quartiers !" : "La guerre est finie, sans vainqueur."));
  } else if (enJeu) {
    blocs.push(el("h3", "section", "En jeu aujourd'hui : " + QUARTIERS[enJeu.territoire].nom));
    if (!g.direct.length) blocs.push(el("p", "", "Personne n'a encore marqué aujourd'hui. À toi de jouer !"));
    g.direct.forEach(s => {
      const ok = s.actifs >= g.min_actifs;
      blocs.push(ligne(s.equipe_id, nomEquipe(s.equipe_id), nombre(s.moyenne) + " pts en moyenne\n" +
        (ok ? pluriel(s.actifs, "joueur actif").replace("joueur actifs", "joueurs actifs") : s.actifs + " / " + g.min_actifs + " joueurs actifs"), !ok));
    });
  } else if (suivant) {
    blocs.push(el("p", "pause", "Prochaine bataille : " + QUARTIERS[suivant.territoire].nom + ", " + date(suivant)));
  }

  if (g.jours.some(j => j.fige)) {
    blocs.push(el("h3", "section", "Territoires gagnés"));
    g.bilan.forEach(b => blocs.push(ligne(b.equipe_id, nomEquipe(b.equipe_id), pluriel(b.territoires, "territoire") + "\n" + nombre(b.moyenne) + " pts en moyenne")));
  }
  blocs.push(el("h3", "section", "Les batailles"));
  g.jours.forEach(j => blocs.push(ligne(j.equipe_id, j.numero + ". " + QUARTIERS[j.territoire].nom,
    date(j) + "\n" + (j.fige ? nomEquipe(j.equipe_id) : j.jour === g.aujourdhui ? "En jeu" : "À venir"))));

  blocs.push(el("h3", "section", "Les règles"));
  [ "Chaque jour, un quartier est en jeu jusqu'à minuit.",
    "L'équipe qui a la meilleure moyenne de points par joueur actif le prend. Tu es actif dès que tu gagnes 1 point dans la journée, avec un défi ou un jeu.",
    "Il faut au moins " + pluriel(g.min_actifs, "joueur").replace(/$/, g.min_actifs > 1 ? " actifs" : " actif") + " dans l'équipe ce jour-là.",
    "À la fin, l'équipe qui a le plus de quartiers gagne. En cas d'égalité, c'est la meilleure moyenne sur la semaine."
  ].forEach(t => blocs.push(el("p", "q-regle", t)));
  $("q-infos").replaceChildren(...blocs);
}

async function chargerQuartiers() {
  if (!$("q-carte").firstChild) $("q-infos").replaceChildren(el("p", "vide", "Chargement…"));
  const { data, error } = await garder("quartiers", 60, () => db.rpc("guerre_etat"));
  if (error || !data) { $("q-infos").replaceChildren(el("p", "vide", "Carte indisponible : " + (error ? error.message : "réessaie"))); return; }
  dessinerQuartiers(data);
}

$("q-zoom").addEventListener("click", () => {
  const grand = $("q-carte").classList.toggle("grand");
  $("q-zoom").textContent = grand ? "Réduire la carte" : "Agrandir la carte";
});
$("menu-quartiers").addEventListener("click", () => { fermerMenu(); aller("quartiers"); });
