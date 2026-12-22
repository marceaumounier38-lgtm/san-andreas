-- =====================================================================
-- notifications_commandes.sql : prévient le joueur quand sa commande est prête ou annulée
-- À lancer dans Supabase (SQL Editor) APRÈS notifications.sql et menu.sql. Relançable sans perte.
-- Recoller ensuite supabase/functions/notifier/index.ts dans l'Edge Function « notifier ».
-- =====================================================================

-- Une ligne = le joueur a déjà été prévenu de ce statut : jamais deux fois la même notification
create table if not exists public.push_commandes (
  commande_id bigint not null references public.commandes(id) on delete cascade,
  statut text not null,
  primary key (commande_id, statut)
);
alter table public.push_commandes enable row level security;
revoke all on public.push_commandes from anon, authenticated;

-- Appelée par l'Edge Function avec le compte de l'admin : texte à envoyer et téléphones de CE joueur seulement
create or replace function public.push_commande(p_commande bigint) returns json
language plpgsql security definer set search_path = public as $$
declare
  v_cmd commandes;
  v_nouveau integer;
begin
  if not public.est_admin() then raise exception 'reserve_admin'; end if;
  select * into v_cmd from commandes where id = p_commande;
  if not found or v_cmd.statut not in ('prete', 'annulee') then raise exception 'commande_non_concernee'; end if;

  insert into push_commandes (commande_id, statut) values (v_cmd.id, v_cmd.statut) on conflict do nothing;
  get diagnostics v_nouveau = row_count;

  return json_build_object('restants', 0,
    'duree', 1800,          -- téléphone éteint : au-delà de 30 minutes, la notification n'a plus d'intérêt
    'texte', case v_cmd.statut
      when 'prete' then 'Ta commande est prête : ' || v_cmd.nom_item || '. Elle arrive, reste joignable !'
      else 'Ta commande a été annulée : ' || v_cmd.nom_item || '.' end,
    'telephones', (select coalesce(json_agg(json_build_object('id', a.id, 'endpoint', a.endpoint, 'p256dh', a.p256dh, 'auth', a.auth)), '[]'::json)
                   from push_abonnements a where a.user_id = v_cmd.user_id and v_nouveau = 1));
end $$;

revoke execute on function public.push_commande(bigint) from public, anon;
grant execute on function public.push_commande(bigint) to authenticated;
