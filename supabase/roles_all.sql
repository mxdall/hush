-- every public badge in one call, so a client can draw profiles without a
-- request per person. Highest-ranked role first; plain members get an empty list.
create or replace function roles_all()
returns jsonb language sql stable security definer set search_path = public, extensions as $$
  select coalesce(jsonb_object_agg(t.user_id, t.roles), '{}'::jsonb) from (
    select ur.user_id,
           jsonb_agg(jsonb_build_object('key', r.key, 'label', r.label, 'emoji', r.emoji, 'color', r.color)
                     order by r.rank desc, r.label) as roles
      from user_roles ur join roles r on r.key = ur.role
     where ur.expires_at is null or ur.expires_at > now()
     group by ur.user_id
  ) t;
$$;
grant execute on function roles_all() to anon, authenticated;
