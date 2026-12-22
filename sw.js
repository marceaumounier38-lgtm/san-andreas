// Service worker : petit script que le téléphone réveille quand une notification arrive, même appli fermée.
// Il ne garde AUCUN fichier en mémoire (pas de « fetch » ici, exprès) : les joueurs ont toujours la dernière version.
self.addEventListener("install", () => self.skipWaiting());
self.addEventListener("activate", e => e.waitUntil(self.clients.claim()));

self.addEventListener("push", e => {
  let m = {};
  try { m = e.data.json(); } catch { /* message vide : on affiche quand même quelque chose, l'iPhone l'exige */ }
  e.waitUntil(self.registration.showNotification("San Andreas", {
    body: m.texte || "Nouvelle annonce, ouvre l'appli !",
    icon: "icon-192.png",
    tag: "annonce-" + (m.id || ""),
    data: { commande: !!m.commande },
    renotify: true      // sinon Android remplace en silence une notification du même nom (cas du bouton de test)
  }));
});

// Appui sur la notification : on revient dans l'appli si elle est ouverte, sinon on l'ouvre
self.addEventListener("notificationclick", e => {
  e.notification.close();
  const commande = !!(e.notification.data && e.notification.data.commande);   // ouvre alors « Mes commandes »
  e.waitUntil((async () => {
    const fenetres = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
    const appli = fenetres.find(f => f.url.startsWith(self.registration.scope));
    if (!appli) return self.clients.openWindow(commande ? "./?v=commandes" : "./");
    appli.postMessage(commande ? "commande" : "annonce");
    return appli.focus();
  })());
});
