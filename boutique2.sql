-- =====================================================================
-- boutique2.sql : avatar masculin ou féminin
-- À lancer dans Supabase (SQL Editor) APRÈS boutique.sql. Peut être relancé sans risque.
-- (Si boutique.sql est relancé un jour, relancer ce script ensuite.)
-- Même fonction que dans boutique.sql, avec le choix gratuit « genre » en plus : m ou f.
-- =====================================================================

create or replace function public.definir_avatar(p_avatar jsonb) returns json
language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := auth.uid();
  v_propre jsonb := '{}'::jsonb;
  v_cle text; v_val text;
begin
  if v_user is null then raise exception 'non_connecte'; end if;

  -- choix gratuits
  if p_avatar->>'genre' in ('m','f') then
    v_propre := v_propre || jsonb_build_object('genre', p_avatar->>'genre');
  end if;
  if p_avatar->>'teint' in ('0','1','2','3') then
    v_propre := v_propre || jsonb_build_object('teint', p_avatar->>'teint');
  end if;
  if p_avatar->>'coiffure' in ('courte','longue','afro','rasee') then
    v_propre := v_propre || jsonb_build_object('coiffure', p_avatar->>'coiffure');
  end if;
  if p_avatar->>'cheveux' in ('0','1','2','3') then
    v_propre := v_propre || jsonb_build_object('cheveux', p_avatar->>'cheveux');
  end if;

  -- articles : il faut les avoir achetés, et les porter au bon endroit
  foreach v_cle in array array['lunettes','chapeau','haut','pantalon','chaussures'] loop
    v_val := p_avatar->>v_cle;
    if v_val is not null then
      if not exists (select 1 from achats a join boutique_articles b on b.id = a.article_id
                     where a.user_id = v_user and b.visuel = v_val and b.categorie = v_cle) then
        return json_build_object('statut', 'non_possede', 'article', v_val);
      end if;
      v_propre := v_propre || jsonb_build_object(v_cle, v_val);
    end if;
  end loop;

  update profiles set avatar = v_propre where id = v_user;
  return json_build_object('statut', 'ok', 'avatar', v_propre);
end $$;

revoke execute on function public.definir_avatar(jsonb) from public, anon;
grant execute on function public.definir_avatar(jsonb) to authenticated;
