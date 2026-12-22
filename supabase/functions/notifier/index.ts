// =====================================================================
// Edge Function « notifier » : envoie une annonce aux téléphones abonnés, 100 à la fois,
// ou prévient un joueur que sa commande est prête ou annulée (notifications_commandes.sql).
// À coller dans Supabase > Edge Functions, avec l'option « Verify JWT » DÉSACTIVÉE :
// c'est la base (notifications.sql) qui vérifie que l'appelant est connecté ET admin.
// Secrets à créer dans Supabase, jamais dans le dépôt : VAPID_PUBLIC et VAPID_PRIVATE.
// =====================================================================
import webpush from "npm:web-push@3.6.7";

const LOT = 100;
const ENTETES = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-supabase-api-version",
};
const repondre = (contenu: unknown, status = 200) => Response.json(contenu, { status, headers: ENTETES });

type Telephone = { id: number; endpoint: string; p256dh: string; auth: string };

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: ENTETES });
  try {
    const url = Deno.env.get("SUPABASE_URL")!;
    const publicKey = Deno.env.get("VAPID_PUBLIC")?.trim(), privateKey = Deno.env.get("VAPID_PRIVATE")?.trim();
    if (!publicKey || !privateKey) return repondre({ erreur: "secrets_manquants" }, 500);

    // Appelle une fonction de la base avec l'identité de la personne connectée
    const rpc = async (nom: string, parametres: unknown) => {
      const r = await fetch(`${url}/rest/v1/rpc/${nom}`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          apikey: req.headers.get("apikey") ?? "",
          Authorization: req.headers.get("Authorization") ?? "",
        },
        body: JSON.stringify(parametres),
      });
      const texte = await r.text();
      const contenu = texte ? JSON.parse(texte) : null;
      if (!r.ok) throw new Error(contenu?.message ?? "erreur_base");
      return contenu;
    };

    const { annonce_id, commande_id, test } = await req.json();
    const lot = test ? await rpc("push_test", {})
      : commande_id ? await rpc("push_commande", { p_commande: commande_id })
      : await rpc("push_lot", { p_annonce: annonce_id, p_taille: LOT });
    const message = JSON.stringify({
      texte: lot.texte, id: test ? "test" : commande_id ? "commande-" + commande_id : annonce_id, commande: !!commande_id,
    });

    let envoyes = 0;
    const disparus: number[] = [], echecs: string[] = [];
    const envoyer = async (t: Telephone, dernierEssai: boolean): Promise<void> => {
      let raison: string, passager = true;       // passager = ça vaut la peine de réessayer
      try {
        const d = webpush.generateRequestDetails(
          { endpoint: t.endpoint, keys: { p256dh: t.p256dh, auth: t.auth } }, message,
          { TTL: lot.duree, urgency: "high", vapidDetails: { subject: url, publicKey, privateKey } });
        const r = await fetch(d.endpoint, {
          method: "POST", headers: d.headers as Record<string, string>, body: new Uint8Array(d.body!),
          signal: AbortSignal.timeout(20000),
        });
        if (r.ok) { await r.body?.cancel(); envoyes++; return; }
        const detail = (await r.text()).slice(0, 150);
        if (r.status === 404 || r.status === 410) { disparus.push(t.id); return; }   // appli désinstallée
        raison = `${new URL(t.endpoint).hostname} ${r.status} ${detail}`;
        passager = r.status === 429 || r.status >= 500;
      } catch (e) {
        raison = (e as Error).message;
      }
      if (passager && !dernierEssai) {
        await new Promise((ok) => setTimeout(ok, 2000));
        return envoyer(t, true);
      }
      echecs.push(raison);
    };
    await Promise.all(lot.telephones.map((t: Telephone) => envoyer(t, false)));
    if (echecs.length) console.error("Échecs :", [...new Set(echecs)].slice(0, 10));

    await rpc("push_bilan", { p_annonce: annonce_id ?? null, p_envoyes: envoyes, p_disparus: disparus });
    return repondre({ envoyes, disparus: disparus.length, echecs: echecs.length, raisons: [...new Set(echecs)].slice(0, 3), restants: lot.restants });
  } catch (e) {
    return repondre({ erreur: (e as Error).message }, 400);
  }
});
