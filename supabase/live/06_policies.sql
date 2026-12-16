-- Hush live database schema, dumped from the Supabase project qgdicbumwnqahjxunlma
-- on 2026-12-16 (EET) by the STEP 0 audit. Generated from pg_catalog, not hand written.

CREATE POLICY blocks_own ON public.blocks AS PERMISSIVE FOR ALL TO authenticated USING ((auth.uid() = blocker)) WITH CHECK ((auth.uid() = blocker));
CREATE POLICY calls_participants ON public.calls AS PERMISSIVE FOR ALL TO authenticated USING (((auth.uid() = caller) OR (auth.uid() = callee))) WITH CHECK (((auth.uid() = caller) OR (auth.uid() = callee)));
CREATE POLICY own_chat_prefs ON public.chat_prefs AS PERMISSIVE FOR ALL TO public USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));
CREATE POLICY chat_themes_own ON public.chat_themes AS PERMISSIVE FOR ALL TO authenticated USING ((auth.uid() = owner)) WITH CHECK ((auth.uid() = owner));
CREATE POLICY "remove friendship" ON public.friendships AS PERMISSIVE FOR DELETE TO authenticated USING (((requester = auth.uid()) OR (addressee = auth.uid())));
CREATE POLICY "respond or cancel" ON public.friendships AS PERMISSIVE FOR UPDATE TO authenticated USING (((requester = auth.uid()) OR (addressee = auth.uid()))) WITH CHECK (((requester = auth.uid()) OR (addressee = auth.uid())));
CREATE POLICY "see own friendships" ON public.friendships AS PERMISSIVE FOR SELECT TO authenticated USING (((requester = auth.uid()) OR (addressee = auth.uid())));
CREATE POLICY "send friend request" ON public.friendships AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((requester = auth.uid()) AND (status = 'pending'::text)));
CREATE POLICY gcm_insert ON public.group_call_members AS PERMISSIVE FOR INSERT TO public WITH CHECK ((EXISTS ( SELECT 1
   FROM (group_calls c
     JOIN group_members m ON ((m.group_id = c.group_id)))
  WHERE ((c.id = group_call_members.call_id) AND (m.user_id = auth.uid())))));
CREATE POLICY gcm_select ON public.group_call_members AS PERMISSIVE FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM (group_calls c
     JOIN group_members m ON ((m.group_id = c.group_id)))
  WHERE ((c.id = group_call_members.call_id) AND (m.user_id = auth.uid())))));
CREATE POLICY gcm_update ON public.group_call_members AS PERMISSIVE FOR UPDATE TO public USING ((EXISTS ( SELECT 1
   FROM (group_calls c
     JOIN group_members m ON ((m.group_id = c.group_id)))
  WHERE ((c.id = group_call_members.call_id) AND (m.user_id = auth.uid())))));
CREATE POLICY gc_insert ON public.group_calls AS PERMISSIVE FOR INSERT TO public WITH CHECK ((EXISTS ( SELECT 1
   FROM group_members m
  WHERE ((m.group_id = group_calls.group_id) AND (m.user_id = auth.uid())))));
CREATE POLICY gc_select ON public.group_calls AS PERMISSIVE FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM group_members m
  WHERE ((m.group_id = group_calls.group_id) AND (m.user_id = auth.uid())))));
CREATE POLICY gc_update ON public.group_calls AS PERMISSIVE FOR UPDATE TO public USING ((EXISTS ( SELECT 1
   FROM group_members m
  WHERE ((m.group_id = group_calls.group_id) AND (m.user_id = auth.uid())))));
CREATE POLICY group_channels_read ON public.group_channels AS PERMISSIVE FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM group_members m
  WHERE ((m.group_id = group_channels.group_id) AND (m.user_id = auth.uid())))));
CREATE POLICY gm_delete ON public.group_members AS PERMISSIVE FOR DELETE TO public USING (((user_id = auth.uid()) OR is_group_member(group_id)));
CREATE POLICY gm_insert ON public.group_members AS PERMISSIVE FOR INSERT TO public WITH CHECK ((is_group_member(group_id) OR (EXISTS ( SELECT 1
   FROM groups g
  WHERE ((g.id = group_members.group_id) AND (g.created_by = auth.uid()))))));
CREATE POLICY gm_read ON public.group_members AS PERMISSIVE FOR SELECT TO public USING (is_group_member(group_id));
CREATE POLICY gmsg_insert ON public.group_messages AS PERMISSIVE FOR INSERT TO public WITH CHECK (((sender = auth.uid()) AND is_group_member(group_id)));
CREATE POLICY gmsg_read ON public.group_messages AS PERMISSIVE FOR SELECT TO public USING (is_group_member(group_id));
CREATE POLICY groups_delete ON public.groups AS PERMISSIVE FOR DELETE TO public USING ((created_by = auth.uid()));
CREATE POLICY groups_insert ON public.groups AS PERMISSIVE FOR INSERT TO public WITH CHECK ((created_by = auth.uid()));
CREATE POLICY groups_read ON public.groups AS PERMISSIVE FOR SELECT TO public USING ((is_group_member(id) OR (created_by = auth.uid())));
CREATE POLICY groups_update ON public.groups AS PERMISSIVE FOR UPDATE TO public USING (is_group_member(id)) WITH CHECK (is_group_member(id));
CREATE POLICY own_marks ON public.message_marks AS PERMISSIVE FOR ALL TO public USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));
CREATE POLICY rx_del ON public.message_reactions AS PERMISSIVE FOR DELETE TO authenticated USING ((user_id = auth.uid()));
CREATE POLICY rx_ins ON public.message_reactions AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((user_id = auth.uid()));
CREATE POLICY rx_read ON public.message_reactions AS PERMISSIVE FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM messages m
  WHERE ((m.id = message_reactions.message_id) AND ((m.sender = auth.uid()) OR (m.recipient = auth.uid()))))));
CREATE POLICY rx_upd ON public.message_reactions AS PERMISSIVE FOR UPDATE TO authenticated USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));
CREATE POLICY messages_update_own ON public.messages AS PERMISSIVE FOR UPDATE TO public USING ((sender = auth.uid())) WITH CHECK ((sender = auth.uid()));
CREATE POLICY "read own messages" ON public.messages AS PERMISSIVE FOR SELECT TO authenticated USING (((sender = auth.uid()) OR (recipient = auth.uid())));
CREATE POLICY "send to friends" ON public.messages AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((sender = auth.uid()) AND (EXISTS ( SELECT 1
   FROM friendships f
  WHERE ((f.status = 'accepted'::text) AND (((f.requester = auth.uid()) AND (f.addressee = messages.recipient)) OR ((f.addressee = auth.uid()) AND (f.requester = messages.recipient))))))));
CREATE POLICY nicknames_own ON public.nicknames AS PERMISSIVE FOR ALL TO authenticated USING ((auth.uid() = owner)) WITH CHECK ((auth.uid() = owner));
CREATE POLICY os_read ON public.owner_shouts AS PERMISSIVE FOR SELECT TO authenticated USING (true);
CREATE POLICY os_update ON public.owner_shouts AS PERMISSIVE FOR UPDATE TO authenticated USING (is_owner(auth.uid())) WITH CHECK (is_owner(auth.uid()));
CREATE POLICY os_write ON public.owner_shouts AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (is_owner(auth.uid()));
CREATE POLICY p_ins ON public.presence AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((user_id = auth.uid()));
CREATE POLICY p_read ON public.presence AS PERMISSIVE FOR SELECT TO authenticated USING ((visible OR (user_id = auth.uid())));
CREATE POLICY p_upd ON public.presence AS PERMISSIVE FOR UPDATE TO authenticated USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));
CREATE POLICY "insert own profile" ON public.profiles AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((id = auth.uid()));
CREATE POLICY "profiles readable by signed-in users" ON public.profiles AS PERMISSIVE FOR SELECT TO authenticated USING (true);
CREATE POLICY "update own profile" ON public.profiles AS PERMISSIVE FOR UPDATE TO authenticated USING ((id = auth.uid())) WITH CHECK ((id = auth.uid()));
CREATE POLICY ps_own ON public.push_subs AS PERMISSIVE FOR ALL TO authenticated USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));
CREATE POLICY reports_insert ON public.reports AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((reporter = auth.uid()));
CREATE POLICY reports_read ON public.reports AS PERMISSIVE FOR SELECT TO authenticated USING (((reporter = auth.uid()) OR is_owner(auth.uid())));
CREATE POLICY own_stickers ON public.stickers AS PERMISSIVE FOR ALL TO public USING ((owner = auth.uid())) WITH CHECK ((owner = auth.uid()));
CREATE POLICY stories_delete ON public.stories AS PERMISSIVE FOR DELETE TO public USING ((owner = auth.uid()));
CREATE POLICY stories_insert ON public.stories AS PERMISSIVE FOR INSERT TO public WITH CHECK ((owner = auth.uid()));
CREATE POLICY stories_select ON public.stories AS PERMISSIVE FOR SELECT TO public USING (((expires_at > now()) AND ((owner = auth.uid()) OR (audience = 'everyone'::text) OR ((audience = 'friends'::text) AND (EXISTS ( SELECT 1
   FROM friendships f
  WHERE ((f.status = 'accepted'::text) AND (((f.requester = auth.uid()) AND (f.addressee = stories.owner)) OR ((f.addressee = auth.uid()) AND (f.requester = stories.owner))))))))));
CREATE POLICY story_views_insert ON public.story_views AS PERMISSIVE FOR INSERT TO public WITH CHECK (((viewer = auth.uid()) AND (EXISTS ( SELECT 1
   FROM stories s
  WHERE (s.id = story_views.story_id)))));
CREATE POLICY story_views_select ON public.story_views AS PERMISSIVE FOR SELECT TO public USING (((viewer = auth.uid()) OR (EXISTS ( SELECT 1
   FROM stories s
  WHERE ((s.id = story_views.story_id) AND (s.owner = auth.uid()))))));
CREATE POLICY "typing own update" ON public.typing AS PERMISSIVE FOR UPDATE TO authenticated USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));
CREATE POLICY "typing own write" ON public.typing AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((user_id = auth.uid()));
CREATE POLICY "typing read" ON public.typing AS PERMISSIVE FOR SELECT TO authenticated USING (((user_id = auth.uid()) OR (peer_id = auth.uid())));
CREATE POLICY vl_del ON public.video_likes AS PERMISSIVE FOR DELETE TO authenticated USING ((user_id = auth.uid()));
CREATE POLICY vl_ins ON public.video_likes AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((user_id = auth.uid()));
CREATE POLICY vl_read ON public.video_likes AS PERMISSIVE FOR SELECT TO authenticated USING (true);
CREATE POLICY vs_del ON public.video_saves AS PERMISSIVE FOR DELETE TO authenticated USING ((user_id = auth.uid()));
CREATE POLICY vs_ins ON public.video_saves AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((user_id = auth.uid()));
CREATE POLICY vs_read ON public.video_saves AS PERMISSIVE FOR SELECT TO authenticated USING (true);
CREATE POLICY vsh_ins ON public.video_shares AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((user_id = auth.uid()));
CREATE POLICY vsh_read ON public.video_shares AS PERMISSIVE FOR SELECT TO authenticated USING (true);
CREATE POLICY videos_delete ON public.videos AS PERMISSIVE FOR DELETE TO public USING ((owner = auth.uid()));
CREATE POLICY videos_insert ON public.videos AS PERMISSIVE FOR INSERT TO public WITH CHECK ((owner = auth.uid()));
CREATE POLICY videos_read ON public.videos AS PERMISSIVE FOR SELECT TO authenticated USING (((audience = 'everyone'::text) OR (owner = auth.uid()) OR ((audience = 'friends'::text) AND are_friends(owner, auth.uid()))));
CREATE POLICY videos_update ON public.videos AS PERMISSIVE FOR UPDATE TO authenticated USING ((owner = auth.uid())) WITH CHECK (((owner = auth.uid()) AND ((pinned IS NOT TRUE) OR is_owner(auth.uid()))));
