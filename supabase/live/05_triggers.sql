-- Hush live database schema, dumped from the Supabase project qgdicbumwnqahjxunlma
-- on 2026-12-16 (EET) by the STEP 0 audit. Generated from pg_catalog, not hand written.

CREATE TRIGGER guard_comments_off_t BEFORE INSERT ON public.comments FOR EACH ROW EXECUTE FUNCTION guard_comments_off();
CREATE TRIGGER guard_caps_group_call BEFORE INSERT ON public.group_calls FOR EACH ROW EXECUTE FUNCTION guard_caps('group_call');
CREATE TRIGGER guard_group_calls_flag BEFORE INSERT ON public.group_calls FOR EACH ROW EXECUTE FUNCTION guard_flag('group_calls');
CREATE TRIGGER guard_channel_belongs_t BEFORE INSERT ON public.group_messages FOR EACH ROW EXECUTE FUNCTION guard_channel_belongs();
CREATE TRIGGER guard_group_locked_t BEFORE INSERT ON public.group_messages FOR EACH ROW EXECUTE FUNCTION guard_group_locked();
CREATE TRIGGER guard_words_group BEFORE INSERT ON public.group_messages FOR EACH ROW EXECUTE FUNCTION guard_blocked_words();
CREATE TRIGGER groups_make_general AFTER INSERT ON public.groups FOR EACH ROW EXECUTE FUNCTION make_general_channel();
CREATE TRIGGER guard_caps_send BEFORE INSERT ON public.messages FOR EACH ROW EXECUTE FUNCTION guard_caps('send');
CREATE TRIGGER guard_rate_limit_t BEFORE INSERT ON public.messages FOR EACH ROW EXECUTE FUNCTION guard_rate_limit();
CREATE TRIGGER guard_words_dm BEFORE INSERT ON public.messages FOR EACH ROW EXECUTE FUNCTION guard_blocked_words();
CREATE TRIGGER messages_guard_banned BEFORE INSERT ON public.messages FOR EACH ROW EXECUTE FUNCTION guard_banned_sender();
CREATE TRIGGER on_message_push AFTER INSERT ON public.messages FOR EACH ROW EXECUTE FUNCTION notify_new_message();
CREATE TRIGGER guard_signups_flag BEFORE INSERT ON public.profiles FOR EACH ROW EXECUTE FUNCTION guard_signups();
CREATE TRIGGER profile_role_guard BEFORE INSERT OR UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION guard_profile_role();
CREATE TRIGGER guard_stickers_flag BEFORE INSERT ON public.stickers FOR EACH ROW EXECUTE FUNCTION guard_flag('stickers');
CREATE TRIGGER guard_caps_story BEFORE INSERT ON public.stories FOR EACH ROW EXECUTE FUNCTION guard_caps('story');
CREATE TRIGGER guard_stories_flag BEFORE INSERT ON public.stories FOR EACH ROW EXECUTE FUNCTION guard_flag('stories');
CREATE TRIGGER guard_caps_video BEFORE INSERT ON public.videos FOR EACH ROW EXECUTE FUNCTION guard_caps('video');
CREATE TRIGGER guard_videos_flag BEFORE INSERT ON public.videos FOR EACH ROW EXECUTE FUNCTION guard_flag('video_upload');
