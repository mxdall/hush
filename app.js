/* Hush - a quiet messenger
   Accounts, profiles, friends and chats on Supabase (free tier). */

/* The client is vendored and loaded by index.html as a plain script, so the
   boot path has no third-party request in it: with no network the app still
   starts and works from what it cached. */
const createClient = (window.supabase && window.supabase.createClient) || null;

const SUPABASE_URL = 'https://qgdicbumwnqahjxunlma.supabase.co';
const SUPABASE_KEY = 'sb_publishable_NG2WJjrm8GZln2cGJtO0dA_Ik0KyUwx';
const EMAIL_DOMAIN = 'hush.local';
const VAPID_PUBLIC = 'BHifVEkQOXLG4Dmfl5NyUeW8SW0u7oBpc3xDCWm3NUsGlkPKxKVkdtZboBtdEm51IqGHJ1qleawIZ3GwH8vL2NY';

const db = createClient(SUPABASE_URL, SUPABASE_KEY, {
  auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: false }
});

const $ = (s, r = document) => r.querySelector(s);
const $$ = (s, r = document) => Array.from(r.querySelectorAll(s));
const esc = (v) => String(v ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const USERNAME_RE = /^[a-z0-9._]{3,20}$/;

const EMOJIS = ['🙂','😎','🔥','🌙','🎧','👾','🕊️','🌊','⚡','🖤','🍒','🐍','🎮','💫','🦴','🥀','🪐','🌵'];
const SWATCHES = ['#ffb86b','#6f7cff','#ff6b6b','#7ee787','#57d4ff','#c084fc','#ff8bd1','#f4f4f6'];
const SEEN_KEY = 'hush.seen.v1';

const S = {
  me: null,
  profiles: new Map(),
  reactions: new Map(),
  friendships: [],
  messages: [],
  activePeer: null,
  replyTo: null,
  channel: null,
  groupChannels: new Map(),   /* group id -> the channels the server returned */
  activeChannelId: null,
  channelPins: new Map(),     /* channel id -> the messages pinned in it */
  seen: loadSeen(),
  videos: [],
  myVideos: [],
  videoStats: new Map(),
  shareVideoId: null,
  identities: [],
  notice: null,
  presence: new Map(),
  showLastSeen: true,
  groups: [],
  groupMembers: new Map(),
  groupMessages: [],
  activeGroup: null,
  authMode: 'in',
  draft: null,
  pickKind: null,
  uploading: false,
  marks: new Map(),
  prefs: new Map(),
  stickers: [],
  streaks: {},
  streaksToday: {},
  calls: [],
  stories: [],
  rolesByUser: {},
  storySeen: new Set(),
  storyViews: new Map(),
  storyOpen: null,
  failed: new Map(),
  editing: null,
  effect: null,
  showArchived: false
};

/* ---------------- tiny utils ---------------- */
function loadSeen() { try { return JSON.parse(localStorage.getItem(SEEN_KEY) || '{}'); } catch { return {}; } }
function saveSeen() { try { localStorage.setItem(SEEN_KEY, JSON.stringify(S.seen)); } catch {} }

/* ---------------- offline: last known data + a queue for sending ----------------
   The app shell is precached by sw.js. This keeps the data itself on the
   device so a cold start with no network paints the conversations he already
   had instead of an empty list, and holds anything he sends until it can go. */
const CACHE_KEY = 'hush.cache.v1';
const OUTBOX_KEY = 'hush.outbox.v1';

function readJSON(key, fallback) {
  try {
    const raw = localStorage.getItem(key);
    return raw ? JSON.parse(raw) : fallback;
  } catch { return fallback; }
}

function saveCache() {
  if (!S.me) return;
  try {
    localStorage.setItem(CACHE_KEY, JSON.stringify({
      at: Date.now(),
      me: S.me,
      friendships: S.friendships,
      profiles: Array.from(S.profiles.values()),
      messages: S.messages.slice(-400),
      blocks: Array.from(S.blocks || []),
      groups: S.groups || [],
      groupMessages: (S.groupMessages || []).slice(-400)
    }));
  } catch {}
}

function cachedAt() {
  const c = readJSON(CACHE_KEY, null);
  return c && c.at ? c.at : 0;
}

/* Paints what was stored, before any request is attempted. */
function hydrateFromCache() {
  const c = readJSON(CACHE_KEY, null);
  if (!c || !c.me) return false;
  if (!S.me) S.me = c.me;
  if (!S.friendships || !S.friendships.length) S.friendships = c.friendships || [];
  (c.profiles || []).forEach((p) => { if (p && p.id && !S.profiles.has(p.id)) S.profiles.set(p.id, p); });
  if (!S.messages || !S.messages.length) S.messages = c.messages || [];
  if (!S.blocks || !S.blocks.size) S.blocks = new Set(c.blocks || []);
  if (!S.groups || !S.groups.length) S.groups = c.groups || [];
  if (!S.groupMessages || !S.groupMessages.length) S.groupMessages = c.groupMessages || [];
  return true;
}

function outbox() { return readJSON(OUTBOX_KEY, []); }
function saveOutbox(list) { try { localStorage.setItem(OUTBOX_KEY, JSON.stringify(list)); } catch {} }

function isNetworkError(err) {
  if (!navigator.onLine) return true;
  const m = (err && (err.message || err.error_description || err.toString())) || '';
  return /failed to fetch|networkerror|network request failed|load failed|fetch failed|timeout/i.test(m);
}

function ensureOfflineBar() {
  let el = document.getElementById('offline-bar');
  if (!el) {
    el = document.createElement('div');
    el.id = 'offline-bar';
    el.className = 'offline-bar';
    el.hidden = true;
    document.body.appendChild(el);
  }
  return el;
}

function setOffline(on, pending) {
  const el = ensureOfflineBar();
  document.body.classList.toggle('is-offline', !!on);
  if (!on) { el.hidden = true; return; }
  const n = pending || 0;
  el.hidden = false;
  el.textContent = n
    ? 'Offline \u00b7 showing what you had \u00b7 ' + n + (n === 1 ? ' message' : ' messages') + ' waiting to send'
    : 'Offline \u00b7 showing what you had';
}

/* Keeps the bubble on screen, marks it as waiting, and stores it for later. */
function queueMessage(m) {
  const list = outbox();
  if (!list.some((x) => x.id === m.id)) list.push(m);
  saveOutbox(list);
  const node = document.querySelector('#bubble-list [data-mid="' + m.id + '"]');
  if (node) { node.classList.remove('is-sending'); node.classList.add('is-waiting'); }
  setOffline(true, list.length);
  renderChats();
}

async function flushOutbox() {
  const list = outbox();
  if (!list.length) { setOffline(!navigator.onLine, 0); return; }
  if (!S.me) return;
  const keep = [];
  for (const item of list) {
    try {
      const { data, error } = await db.from('messages')
        .insert({ sender: item.sender, recipient: item.recipient, body: item.body, reply_to: item.reply_to || null })
        .select().single();
      if (error) throw error;
      S.messages = S.messages.filter((m) => m.id !== item.id);
      if (!S.messages.some((m) => m.id === data.id)) S.messages.push(data);
      const node = document.querySelector('#bubble-list [data-mid="' + item.id + '"]');
      if (node) {
        const dup = document.querySelector('#bubble-list [data-mid="' + data.id + '"]');
        if (dup && dup !== node) node.remove();
        else { node.dataset.mid = data.id; node.classList.remove('is-waiting', 'is-sending'); }
      }
    } catch (e) {
      if (isNetworkError(e)) keep.push(item);
    }
  }
  saveOutbox(keep);
  saveCache();
  setOffline(!navigator.onLine || keep.length > 0, keep.length);
  renderThread();
  renderChats();
}
function normalizeUsername(v) { return String(v || '').trim().toLowerCase().replace(/^@/, ''); }
function emailFor(u) { return `${u}@${EMAIL_DOMAIN}`; }
function nameOf(p) {
  if (p && p.id && S.nicknames && S.nicknames.has(p.id)) return S.nicknames.get(p.id);
  return (p && (p.display_name || p.username)) || 'Someone';
}

/* nickname for a friend, stored per account so it follows him to another device */
function isOwner(p) { return !!(p && p.role === 'owner'); }
/* testers get the owner-only themes too, by his call on 15 Dec */
function isTester(p) { return !!(p && p.role === 'tester'); }
function unlockedThemes(p) { return isOwner(p) || isTester(p); }
function ownerBadge(p) {
  const r = p && p.role;
  if (r === 'owner') return '<span class="role-badge is-owner">OWNER</span>';
  if (r === 'tester') return '<span class="role-badge is-tester">TESTER</span>';
  return '';
}
function roleClass(p) { return p && p.role === 'owner' ? ' is-owner' : p && p.role === 'tester' ? ' is-tester' : ''; }
function nameWithBadge(p) { return esc(nameOf(p)) + ownerBadge(p); }

const APP_THEMES = [
  ['midnight', 'Midnight', '#0a0a0c', '#14141a'], ['slate', 'Slate', '#101216', '#1a1e24'],
  ['ocean', 'Ocean', '#081420', '#0e2130'], ['forest', 'Forest', '#08150f', '#0e2418'],
  ['violet', 'Violet', '#0f0a1c', '#1a1230'], ['rose', 'Rose', '#170b12', '#26131f'],
  ['sunset', 'Sunset', '#170f0a', '#271a12'], ['mono', 'Mono', '#000000', '#101010'],
  ['light', 'Light', '#f7f7fa', '#ffffff'], ['ice', 'Ice', '#eef3f8', '#ffffff'],
  ['paper', 'Paper', '#f6f1e7', '#fffdf7'],
  ['crimson', 'Crimson', '#1a0507', '#2a0a0e', true],
  ['royal', 'Royal', '#0b0620', '#170f38', true],
  ['gold', 'Gold', '#12100a', '#221d10', true],
];

function applyAppTheme(name) {
  const t = name || 'midnight';
  document.documentElement.setAttribute('data-theme', t);
  const pick = document.getElementById('theme-row');
  if (pick) pick.querySelectorAll('[data-theme-pick]').forEach((b) => {
    b.classList.toggle('is-on', b.getAttribute('data-theme-pick') === t);
  });
}

async function setAppTheme(name) {
  S.appTheme = name;
  applyAppTheme(name);
  const { error } = await db.from('profiles').update({ app_theme: name }).eq('id', S.me.id);
  if (error) { toast('Could not save the theme.'); return; }
  S.me.app_theme = name;
  toast('Theme applied');
}

const CHAT_BGS = [
  ['', 'Default'], ['dusk', 'Dusk'], ['mint', 'Mint'], ['sand', 'Sand'], ['rose', 'Rose'], ['midnight', 'Midnight'],
  ['aurora', 'Aurora'], ['sunset', 'Sunset'], ['ocean', 'Ocean'], ['forest', 'Forest'], ['candy', 'Candy'], ['mono', 'Mono'],
  ['stripes', 'Stripes'], ['dots', 'Dots'], ['grid', 'Grid'], ['waves', 'Waves'], ['mesh', 'Mesh'], ['confetti', 'Confetti'],
];

async function loadChatThemes() {
  if (!S.me) return;
  const { data } = await db.from('chat_themes').select('peer,theme').eq('owner', S.me.id);
  S.chatThemes = new Map((data || []).map((t) => [t.peer, t.theme]));
}

function applyChatTheme() {
  const sc = $('#thread-scroll');
  if (!sc) return;
  const theme = (S.chatThemes && S.activePeer && S.chatThemes.get(S.activePeer)) || '';
  sc.style.backgroundImage = '';
  if (theme.indexOf('img:') === 0) {
    sc.className = 'thread-scroll chatbg-photo';
    sc.style.backgroundImage = "url('" + theme.slice(4) + "')";
  } else {
    sc.className = 'thread-scroll' + (theme ? ' chatbg-' + theme : '');
  }
}

async function handleBgFile(file) {
  if (!file) return;
  if (file.type && !/^image\//.test(file.type)) { toast('Pick an image.'); return; }
  toast('Uploading background…');
  try {
    const bytes = new Uint8Array(await file.arrayBuffer());
    let payload = new Blob([bytes], { type: file.type || 'image/jpeg' });
    try { payload = await compressImage(payload, 1200); } catch (err) {}
    if (payload.size > 4.5 * 1024 * 1024) { toast('That image is too big. Try a smaller one.'); return; }
    const ext = (payload.type || '').includes('png') ? 'png' : 'jpg';
    const url = await uploadMedia(S.me.id + '/bg-' + Date.now() + '.' + ext, payload);
    await setChatTheme('img:' + url);
  } catch (err) {
    console.warn('hush: bg upload failed', err);
    toast('Upload failed. Try again.');
  }
}

function openBgSheet() {
  const uid = S.activePeer;
  if (!uid) return;
  let el = document.getElementById('bg-sheet');
  if (!el) {
    el = document.createElement('div');
    el.id = 'bg-sheet';
    el.className = 'overlay nick';
    el.hidden = true;
    el.innerHTML = `<div class="nick-card">
      <p class="nick-title">Chat background</p>
      <div class="bg-row" id="bg-row"></div>
      <button class="btn btn-ghost btn-block" id="bg-photo" style="margin-top:12px">Use your own photo</button>
      <input type="file" id="bg-file" accept="image/*" hidden>
      <div class="nick-actions"><button class="btn btn-ghost btn-sm" id="bg-close">Done</button></div>
    </div>`;
    document.body.appendChild(el);
    el.addEventListener('click', (e) => { if (e.target === el) el.hidden = true; });
    el.querySelector('#bg-close').onclick = () => { el.hidden = true; };
    el.querySelector('#bg-photo').onclick = () => { const f = document.getElementById('bg-file'); f.value = ''; f.click(); };
    el.querySelector('#bg-file').addEventListener('change', (e) => { const f = e.target.files && e.target.files[0]; if (f) handleBgFile(f); });
    el.querySelector('#bg-row').addEventListener('click', (e) => {
      const b = e.target.closest('[data-bg]');
      if (b) setChatTheme(b.dataset.bg);
    });
  }
  const cur = (S.chatThemes && S.chatThemes.get(uid)) || '';
  document.getElementById('bg-row').innerHTML = CHAT_BGS.map(([k, label]) =>
    `<button class="bg-pick ${k === cur ? 'is-on' : ''}" data-bg="${k}"><span class="bg-swatch ${k ? 'chatbg-' + k : ''}"></span><span>${label}</span></button>`
  ).join('');
  el.hidden = false;
}

async function setChatTheme(theme) {
  const uid = S.activePeer;
  if (!uid || !S.me) return;
  const { error } = theme
    ? await db.from('chat_themes').upsert({ owner: S.me.id, peer: uid, theme }, { onConflict: 'owner,peer' })
    : await db.from('chat_themes').delete().eq('owner', S.me.id).eq('peer', uid);
  if (error) { toast('Could not change the background.'); return; }
  if (!S.chatThemes) S.chatThemes = new Map();
  if (theme) S.chatThemes.set(uid, theme); else S.chatThemes.delete(uid);
  applyChatTheme();
  openBgSheet();
  toast(theme ? 'Background set' : 'Background cleared');
}

async function loadNicknames() {
  if (!S.me) return;
  const { data } = await db.from('nicknames').select('peer,nickname').eq('owner', S.me.id);
  S.nicknames = new Map((data || []).map((n) => [n.peer, n.nickname]));
}

function openNicknameSheet(id) {
  const uid = id || S.activePeer;
  if (!uid) return;
  S.nickPeer = uid;
  const peer = S.profiles.get(uid) || {};
  let el = document.getElementById('nick-sheet');
  if (!el) {
    el = document.createElement('div');
    el.id = 'nick-sheet';
    el.className = 'overlay nick';
    el.hidden = true;
    el.innerHTML = `<div class="nick-card">
      <p class="nick-title">Nickname for <b id="nick-who"></b></p>
      <input id="nick-input" type="text" maxlength="24" placeholder="What you call them" />
      <p class="field-hint">Only you see this. Their real name stays the same for everyone else.</p>
      <div class="nick-actions">
        <button class="btn btn-ghost btn-sm" id="nick-clear">Clear</button>
        <button class="btn btn-primary btn-sm" id="nick-save">Save</button>
      </div>
    </div>`;
    document.body.appendChild(el);
    el.addEventListener('click', (e) => { if (e.target === el) el.hidden = true; });
    el.querySelector('#nick-save').onclick = saveNickname;
    el.querySelector('#nick-clear').onclick = () => { const i = document.getElementById('nick-input'); i.value = ''; saveNickname(); };
  }
  document.getElementById('nick-who').textContent = (peer.display_name || peer.username || 'them');
  document.getElementById('nick-input').value = (S.nicknames && S.nicknames.get(uid)) || '';
  el.hidden = false;
  setTimeout(() => document.getElementById('nick-input').focus(), 50);
}

async function saveNickname() {
  const uid = S.nickPeer || S.activePeer;
  if (!uid || !S.me) return;
  const val = document.getElementById('nick-input').value.trim().slice(0, 24);
  const { error } = val
    ? await db.from('nicknames').upsert({ owner: S.me.id, peer: uid, nickname: val }, { onConflict: 'owner,peer' })
    : await db.from('nicknames').delete().eq('owner', S.me.id).eq('peer', uid);
  if (error) { toast('Could not save the nickname.'); return; }
  await loadNicknames();
  document.getElementById('nick-sheet').hidden = true;
  renderChats();
  renderFriends();
  if (S.activePeer) renderThread();
  if (S.profiles.get(uid) && document.getElementById('peek') && !document.getElementById('peek').hidden) openPeek(uid);
  toast(val ? 'Nickname saved' : 'Nickname cleared');
}

let toastTimer;
function toast(msg) {
  const t = $('#toast');
  t.textContent = msg;
  t.hidden = false;
  requestAnimationFrame(() => t.classList.add('is-on'));
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => {
    t.classList.remove('is-on');
    setTimeout(() => { t.hidden = true; }, 240);
  }, 2400);
}

function fmtListTime(iso) {
  const d = new Date(iso), now = new Date();
  if (d.toDateString() === now.toDateString()) return d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
  const days = (now - d) / 86400000;
  if (days < 7) return d.toLocaleDateString([], { weekday: 'short' });
  return d.toLocaleDateString([], { day: 'numeric', month: 'short' });
}
function fmtClock(iso) {
  return new Date(iso).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
}
function fmtDay(iso) {
  const d = new Date(iso), now = new Date();
  if (d.toDateString() === now.toDateString()) return 'Today';
  const y = new Date(now); y.setDate(y.getDate() - 1);
  if (d.toDateString() === y.toDateString()) return 'Yesterday';
  return d.toLocaleDateString([], { day: 'numeric', month: 'long' });
}

const RINGS = [['none', 'None'], ['glow', 'Glow'], ['dash', 'Dashed'], ['thick', 'Bold'], ['double', 'Double']];
const BANNERS = ['aurora', 'sunset', 'ocean', 'forest', 'candy', 'mono'];
const STATUS_LABEL = { online: 'Online', away: 'Away', dnd: 'Do not disturb', offline: 'Offline' };
const STATUS_CHOICES = [['online', 'Online'], ['away', 'Away'], ['dnd', 'Do not disturb'], ['offline', 'Appear offline']];

function statusOf(uid) {
  if (!uid || !S.me) return 'offline';
  if (uid === S.me.id) return S.myStatus || 'online';
  const manual = (S.profiles.get(uid) || {}).presence || 'online';
  if (manual === 'offline') return 'offline';
  if (!S.online || !S.online.has(uid)) return 'offline';
  return manual === 'dnd' ? 'dnd' : manual === 'away' ? 'away' : 'online';
}

function avatarHTML(p, cls = 'av-46', withDot = false) {
  const accent = (p && p.accent) || '#ffb86b';
  const inner = p && p.avatar_url
    ? `<img src="${esc(p.avatar_url)}" alt="" loading="lazy">`
    : esc((p && p.avatar_emoji) || '🙂');
  const av = `<span class="av ${cls} ring-${esc((p && p.ring) || 'none')}" style="--accent:${esc(accent)}">${inner}</span>`;
  if (!withDot || !p || !p.id) return av;
  const st = statusOf(p.id);
  return `<span class="av-wrap">${av}<i class="dot is-${st}" data-status-of="${esc(p.id)}" title="${STATUS_LABEL[st]}"></i></span>`;
}

/* presence: who is actually connected right now */
function joinPresence() {
  if (!S.me) return;
  if (S.presenceChannel) { try { db.removeChannel(S.presenceChannel); } catch {} }
  S.online = new Set();
  const ch = db.channel('hush-presence', { config: { presence: { key: S.me.id } } });
  ch.on('presence', { event: 'sync' }, () => {
    S.online = new Set(Object.keys(ch.presenceState() || {}));
    refreshStatusDots();
  });
  ch.subscribe(async (status) => {
    if (status !== 'SUBSCRIBED') return;
    if (S.myStatus === 'offline') { try { await ch.untrack(); } catch {} }
    else { try { await ch.track({ user_id: S.me.id, at: Date.now() }); } catch {} }
  });
  S.presenceChannel = ch;
}

function refreshStatusDots() {
  document.querySelectorAll('[data-status-of]').forEach((el) => {
    const st = statusOf(el.getAttribute('data-status-of'));
    el.className = 'dot is-' + st;
    el.title = STATUS_LABEL[st];
  });
  const hdr = $('#thread-status');
  if (hdr && S.activePeer) {
    const st = statusOf(S.activePeer);
    hdr.textContent = STATUS_LABEL[st];
    hdr.className = 'thread-status is-' + st;
  }
  const pick = $('#status-picker');
  if (pick) {
    pick.querySelectorAll('[data-set-status]').forEach((b) => {
      b.classList.toggle('is-on', b.getAttribute('data-set-status') === (S.myStatus || 'online'));
    });
  }
}

async function setStatus(st) {
  const prev = S.myStatus;
  S.myStatus = st;
  if (S.me) S.me.presence = st;
  refreshStatusDots();
  const ch = S.presenceChannel;
  if (ch) {
    try { if (st === 'offline') await ch.untrack(); else await ch.track({ user_id: S.me.id, at: Date.now() }); } catch {}
  }
  const { error } = await db.from('profiles').update({ presence: st }).eq('id', S.me.id);
  if (error) { S.myStatus = prev; refreshStatusDots(); toast('Could not change your status.'); return; }
  toast(st === 'offline' ? 'You appear offline' : 'Status set to ' + STATUS_LABEL[st].toLowerCase());
}

/* Role badges on a profile. One call fills the whole map, so drawing a card
   never waits on a request and a plain member shows nothing at all. */
function roleChipsFor(uid) {
  const list = (S.rolesByUser || {})[uid];
  if (!Array.isArray(list) || !list.length) return '';
  return list.map((r) => `<span class="pill role-pill" style="border-color:${esc(r.color || '#8b8b93')};color:${esc(r.color || '#d8d8de')}">${esc(r.emoji || '')} ${esc(r.label || r.key)}</span>`).join('');
}

function loadRoleBadges() {
  return db.rpc('roles_all').then(({ data, error }) => {
    if (error || !data) return;
    S.rolesByUser = data;
    if (S.tab === 'profile') { try { renderProfile(); } catch (e) {} }
    if (typeof window.__hushRoleRefresh === 'function') window.__hushRoleRefresh();
  }).catch(() => {});
}

function profileCardHTML(p, opts = {}) {
  const accent = esc(p.accent || '#ffb86b');
  const bannerStyle = p.banner_url
    ? `--accent:${accent};background-image:url('${esc(p.banner_url)}')`
    : `--accent:${accent}`;
  const bannerClass = p.banner_url ? '' : ' style-' + esc(p.banner_style || 'aurora');
  const av = p.avatar_url
    ? `<img src="${esc(p.avatar_url)}" alt="">`
    : esc(p.avatar_emoji || '🙂');
  const chips = [];
  const roleChips = roleChipsFor(p.id);
  if (roleChips) chips.push(roleChips);
  if (p.pronouns) chips.push(`<span class="pill">${esc(p.pronouns)}</span>`);
  if (p.link) {
    const href = /^https?:\/\//i.test(p.link) ? p.link : `https://${p.link}`;
    chips.push(`<a class="pill pill-link" href="${esc(href)}" target="_blank" rel="noopener noreferrer">${esc(p.link.replace(/^https?:\/\//i, ''))}</a>`);
  }
  return `<div class="pcard${roleClass(p)}">
    <div class="pcard-banner${bannerClass}" style="${bannerStyle}"></div>
    <div class="pcard-body">
      <div class="pcard-av ring-${esc(p.ring || 'none')}">${av}${isOwner(p) ? '<span class="pcard-crown">\ud83d\udc51</span>' : ''}</div>
      <div class="pcard-name">${esc(nameOf(p))}${ownerBadge(p)}</div>
      <div class="pcard-handle">@${esc(p.username)}</div>
      ${p.mood ? `<div class="pcard-mood">${esc(p.mood)}</div>` : ''}
      ${p.bio ? `<div class="pcard-bio">${esc(p.bio)}</div>` : ''}
      ${chips.length ? `<div class="pcard-chips">${chips.join('')}</div>` : ''}
      ${opts.extra || ''}
    </div>
  </div>`;
}

/* ---------------- auth ---------------- */
function showAuth() {
  paintLastUsed();
  closeEmailForm();
  $('#auth').hidden = false;
  $('#app').hidden = true;
  $('#thread').hidden = true;
  $('#editor').hidden = true;
  $('#peek').hidden = true;
}
function showApp() {
  $('#auth').hidden = true;
  $('#app').hidden = false;
}
function authError(msg) {
  const box = $('#auth-error');
  if (!msg) { box.hidden = true; box.textContent = ''; return; }
  box.textContent = msg;
  box.hidden = false;
}
function setAuthMode(mode) {
  S.authMode = mode;
  const fd = $('#field-display');
  if (fd) fd.hidden = mode !== 'up';
  const sub = $('#auth-submit');
  if (sub) sub.textContent = mode === 'up' ? 'Create account' : 'Continue';
  const pw = $('#auth-password');
  if (pw) pw.setAttribute('autocomplete', mode === 'up' ? 'new-password' : 'current-password');
  authError('');
}

const LAST_AUTH_KEY = 'hush.lastAuth';

function openEmailForm() {
  const f = $('#auth-form');
  const a = $('#auth-actions');
  if (f) f.hidden = false;
  if (a) a.hidden = true;
  setAuthMode('in');
  setTimeout(() => { const u = $('#auth-username'); if (u) u.focus(); }, 60);
}

function closeEmailForm() {
  const f = $('#auth-form');
  const a = $('#auth-actions');
  if (f) f.hidden = true;
  if (a) a.hidden = false;
  authError('');
}

function markLastUsed(which) {
  try { localStorage.setItem(LAST_AUTH_KEY, which); } catch {}
  paintLastUsed();
}

function paintLastUsed() {
  let which = null;
  try { which = localStorage.getItem(LAST_AUTH_KEY); } catch {}
  ['apple', 'google', 'email'].forEach((k) => {
    const b = document.getElementById('auth-' + k);
    if (!b) return;
    const had = b.querySelector('.last-used');
    if (had) had.remove();
    if (which === k) {
      const tag = document.createElement('span');
      tag.className = 'last-used';
      tag.textContent = 'Last used';
      b.appendChild(tag);
    }
  });
}

let oauthProviders = null;

async function loadAuthProviders() {
  try {
    const r = await fetch(SUPABASE_URL + '/auth/v1/settings', { headers: { apikey: SUPABASE_KEY } });
    const j = await r.json();
    oauthProviders = j.external || {};
  } catch { oauthProviders = {}; }
  ['apple', 'google'].forEach((k) => {
    const b = document.getElementById('auth-' + k);
    if (b) b.classList.toggle('is-unavailable', !oauthProviders[k]);
  });
}

async function oauthStart(provider) {
  const label = provider === 'apple' ? 'Apple' : 'Google';
  /* never navigate to a provider that is not switched on: that lands on an error page */
  if (oauthProviders === null) await loadAuthProviders();
  if (!oauthProviders || !oauthProviders[provider]) {
    authError(label + ' sign-in is not switched on yet. Use email for now.');
    const f = $('#auth-form');
    if (f) f.hidden = false;
    const a = $('#auth-actions');
    if (a) a.hidden = false;
    return;
  }
  try {
    const { error } = await db.auth.signInWithOAuth({
      provider,
      /* cache-busting query: GitHub Pages caches the HTML, and a stale page
         would drop the tokens Google sends back in the URL hash */
      options: { redirectTo: location.origin + location.pathname + '?from=oauth' }
    });
    if (error) throw error;
    markLastUsed(provider);
  } catch (err) {
    const m = (err && err.message) || '';
    authError(/not enabled|provider/i.test(m)
      ? label + ' sign-in is not switched on yet. Use email below for now.'
      : 'Could not open ' + label + ' sign-in.');
    const f = $('#auth-form');
    if (f) f.hidden = false;
  }
}
function setAuthBusy(busy) {
  const btn = $('#auth-submit');
  btn.disabled = busy;
  btn.textContent = busy ? (S.authMode === 'up' ? 'Creating…' : 'Signing in…') : (S.authMode === 'up' ? 'Create account' : 'Sign in');
}
function mapAuthError(err) {
  const m = (err && err.message) || 'Something went wrong.';
  if (/invalid login credentials/i.test(m)) return 'Wrong username or password.';
  if (/already registered|already exists/i.test(m)) return 'That username is taken. Try another.';
  if (/database error saving new user/i.test(m)) return 'That username was just taken. Try another.';
  if (/password should be at least/i.test(m)) return 'Password is too short.';
  if (/email address .* is invalid/i.test(m)) return 'That username cannot be used.';
  if (/rate limit|too many/i.test(m)) return 'Too many tries. Wait a minute and try again.';
  if (/failed to fetch|network/i.test(m)) return 'Could not reach the server. Check your connection.';
  return m;
}

async function usernameAvailable(u) {
  const { data, error } = await db.rpc('username_available', { u });
  if (error) return true; // let the database decide; unique index still protects us
  return data !== false;
}

async function onAuthSubmit(e) {
  e.preventDefault();
  const username = normalizeUsername($('#auth-username').value);
  const password = $('#auth-password').value;
  const display = $('#auth-display').value.trim();
  authError('');

  if (!USERNAME_RE.test(username)) return authError('Usernames are 3-20 characters: lowercase letters, numbers, dots or underscores.');
  if (password.length < 8) return authError('Password needs at least 8 characters.');

  setAuthBusy(true);
  try {
    const free = await usernameAvailable(username);
    if (S.authMode === 'up' && !free) { authError('That username is taken. Try another.'); return; }
    if (S.authMode === 'up') {
      const { data, error } = await db.auth.signUp({
        email: emailFor(username),
        password,
        options: { data: { username, display_name: display || username } }
      });
      if (error) { authError(mapAuthError(error)); return; }
      if (!data.session) { authError('Account made, but sign-in did not start. Try signing in.'); setAuthMode('in'); return; }
    } else if (!free) {
      const { error } = await db.auth.signInWithPassword({ email: emailFor(username), password });
      if (error) { authError(mapAuthError(error)); return; }
    } else {
      /* new username: make the account in one step, no separate sign-up screen */
      const { data, error } = await db.auth.signUp({
        email: emailFor(username),
        password,
        options: { data: { username, display_name: display || username } }
      });
      if (error) { authError(mapAuthError(error)); return; }
      if (!data.session) { authError('Account made, but sign-in did not start. Try again.'); return; }
    }
    markLastUsed('email');
    await afterAuth();
  } catch (err) {
    authError(mapAuthError(err));
  } finally {
    setAuthBusy(false);
  }
}

async function signOut() {
  if (S.channel) { try { await db.removeChannel(S.channel); } catch {} S.channel = null; }
  await db.auth.signOut();
  S.me = null; S.profiles.clear(); S.friendships = []; S.messages = []; S.activePeer = null;
  /* the offline copy is his own messages: it goes when he signs out */
  try { localStorage.removeItem(CACHE_KEY); localStorage.removeItem(OUTBOX_KEY); } catch {}
  const bar = document.getElementById('offline-bar');
  if (bar) bar.hidden = true;
  document.body.classList.remove('is-offline');
  showAuth();
  setAuthMode('in');
}

/* ---------------- data ---------------- */
async function loadMe() {
  const { data: { user } } = await db.auth.getUser();
  if (!user) return null;
  let { data, error } = await db.from('profiles').select('*').eq('id', user.id).maybeSingle();
  if (error) throw error;
  if (!data) {
    /* someone signing in with Google may already have a Hush account under the
       same email: adopt that account instead of quietly making a second one */
    let adopted = null;
    try {
      const ad = await db.rpc('adopt_account_by_email');
      const rows = Array.isArray(ad.data) ? ad.data : (ad.data ? [ad.data] : []);
      adopted = rows[0] || null;
    } catch (e) { adopted = null; }
    if (adopted && adopted.id) {
      data = adopted;
    } else {
      const uname = normalizeUsername(user.user_metadata?.username || 'user' + user.id.slice(0, 6));
      const realEmail = user.email && !/@hush\.local$/i.test(user.email) ? user.email.toLowerCase() : null;
      const ins = await db.from('profiles')
        .insert({ id: user.id, username: uname, display_name: user.user_metadata?.display_name || uname, email: realEmail })
        .select().single();
      if (ins.error) throw ins.error;
      data = ins.data;
      /* a Google sign-in with no Hush account behind it: say so once, before
         he wonders where his chats went */
      if (realEmail) {
        try { localStorage.setItem('hush.freshGoogle', realEmail); } catch {}
      }
    }
  }
  S.me = data;
  S.profiles.set(data.id, data);
  return data;
}

/* Profiles used to be fetched only when this session had never seen them, and
   the offline copy restored them at launch, so a picture or banner changed on
   another device never reached this one: the row was already in memory and was
   skipped for the rest of the session, reload included. Every load now asks for
   the rows it holds, and a database change patches them live. */
async function refreshProfiles(ids) {
  const list = [...new Set(ids || [])].filter(Boolean);
  if (!list.length) return;
  const { data, error } = await db.from('profiles').select('*').in('id', list);
  if (error || !data) return;
  data.forEach((row) => {
    S.profiles.set(row.id, row);
    if (S.me && row.id === S.me.id) S.me = row;
  });
}

function watchProfiles() {
  if (S.profileWatch) return;
  S.profileWatch = db.channel('hush-profiles')
    .on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'profiles' }, (p) => {
      const row = p.new;
      if (!row || !row.id) return;
      if (!S.profiles.has(row.id) && !(S.me && row.id === S.me.id)) return;
      S.profiles.set(row.id, row);
      if (S.me && row.id === S.me.id) S.me = row;
      renderAll();
    })
    .subscribe();
}

async function loadFriendships() {
  const uid = S.me.id;
  const { data, error } = await db.from('friendships')
    .select('*')
    .or(`requester.eq.${uid},addressee.eq.${uid}`)
    .order('created_at', { ascending: false });
  if (error) throw error;
  S.friendships = data || [];
  const ids = new Set();
  S.friendships.forEach((f) => ids.add(f.requester === uid ? f.addressee : f.requester));
  await refreshProfiles([...ids]);
}

async function loadMessages() {
  const uid = S.me.id;
  const { data, error } = await db.from('messages')
    .select('*')
    .or(`sender.eq.${uid},recipient.eq.${uid}`)
    .order('created_at', { ascending: false })
    .limit(400);
  if (error) throw error;
  S.messages = (data || []).slice().reverse();
}

async function loadBlocks() {
  if (!S.me) return;
  const { data } = await db.from('blocks').select('blocked').eq('blocker', S.me.id);
  S.blocks = new Set((data || []).map((b) => b.blocked));
}

/* Streaks live in one place - the chat_streaks view - so the web, the iPhone app
   and Android all read the same number instead of each counting messages. */
async function loadStreaks() {
  if (!S.me) return;
  const { data, error } = await db.from('chat_streaks').select('user_a,user_b,count,counted_today');
  if (error) { console.warn('hush: streaks', error); return; }
  const map = {};
  const today = {};
  (data || []).forEach((r) => {
    const peer = r.user_a === S.me.id ? r.user_b : r.user_a;
    map[peer] = r.count;
    today[peer] = !!r.counted_today;
  });
  S.streaks = map;
  S.streaksToday = today;
}

/* The calls table already holds every call, both directions, with the status
   each side wrote. A missed call is a call the callee never accepted, which is
   what the table says as status 'missed'. */
async function loadCalls() {
  if (!S.me) return;
  const { data, error } = await db.from('calls')
    .select('*')
    .or(`caller.eq.${S.me.id},callee.eq.${S.me.id}`)
    .order('created_at', { ascending: false })
    .limit(60);
  if (error) { console.warn('hush: calls', error); return; }
  S.calls = data || [];
  const missing = [...new Set(S.calls.flatMap((c) => [c.caller, c.callee]))].filter((id) => id && !S.profiles.get(id));
  if (missing.length) {
    const { data: rows } = await db.from('profiles').select('*').in('id', missing);
    (rows || []).forEach((p) => S.profiles.set(p.id, p));
  }
}

async function refreshAll() {
  await Promise.all([loadFriendships(), loadMessages(), loadBlocks(), loadNicknames(), loadChatThemes(), loadGroups(), loadMarks(), loadPrefs(), loadStickers(), loadStreaks(), loadStories(), loadCalls()]);
  saveCache();
  renderAll();
}

/* ---------------- derived state ---------------- */
function otherId(f) { return f.requester === S.me.id ? f.addressee : f.requester; }
function friendRows() {
  return S.friendships.filter((f) => f.status === 'accepted' && !(S.blocks && S.blocks.has(otherId(f))));
}
function friendIds() { return new Set(friendRows().map(otherId)); }
function threadWith(peerId) { return S.messages.filter((m) => ((m.sender === peerId && m.recipient === S.me.id) || (m.sender === S.me.id && m.recipient === peerId)) && msgVisible(m)); }
function lastMessageWith(peerId) { const t = threadWith(peerId); return t.length ? t[t.length - 1] : null; }
function unreadCount(peerId) {
  const since = S.seen[peerId] || 0;
  return S.messages.filter((m) => m.sender === peerId && m.recipient === S.me.id && new Date(m.created_at).getTime() > since && msgVisible(m) && !m.deleted_at).length;
}
function markSeen(peerId) {
  S.seen[peerId] = Date.now(); saveSeen();
  if (S.me && peerId) {
    db.rpc('mark_messages_seen', { peer: peerId }).then(() => {}).catch(() => {});
  }
}

/* ---------------- render: shell ---------------- */
function renderAll() {
  renderMe();
  renderChats();
  renderFriends();
  renderProfile();
  renderSettings();
}

function renderMe() {
  if (S.me) {
    if (!S.myStatus) S.myStatus = S.me.presence || 'online';
    if (!S.appTheme) S.appTheme = S.me.app_theme || 'midnight';
    applyAppTheme(S.appTheme);
    if (!S.presenceChannel) joinPresence();
    if (!S.callWatch) watchIncomingCalls();
  }
  const btn = $('#me-avatar');
  btn.innerHTML = S.me && S.me.avatar_url
    ? `<img src="${esc(S.me.avatar_url)}" alt="">`
    : esc((S.me && S.me.avatar_emoji) || '🙂');
  btn.style.background = S.me ? `color-mix(in srgb, ${S.me.accent} 30%, #15151b)` : '';
}

function totalUnread() {
  if (!S.me) return 0;
  let n = 0;
  friendRows().forEach((f) => { n += unreadCount(otherId(f)); });
  S.groups.forEach((g) => { n += unreadGroupCount(g.id); });
  return n;
}

/* the little number on the Home Screen icon */
function syncAppBadge() {
  try {
    if (!('setAppBadge' in navigator)) return;
    const n = totalUnread();
    if (n > 0) navigator.setAppBadge(n).catch(() => {});
    else navigator.clearAppBadge().catch(() => {});
  } catch (e) {}
}

function renderChats() {
  const list = $('#chat-list');
  if (!list) return;
  if (!S.me) { list.innerHTML = ''; return; }
  const dm = friendRows().map((f) => {
    const id = otherId(f);
    const p = S.profiles.get(id) || { id, username: 'unknown', display_name: 'Unknown' };
    const last = lastMessageWith(id);
    return { kind: 'dm', id, p, last, unread: unreadCount(id), muted: isMuted(id), archived: isArchived(id), at: last ? new Date(last.created_at).getTime() : 0 };
  });
  const grp = S.groups.map((g) => {
    const last = lastGroupMessage(g.id);
    return { kind: 'group', id: g.id, g, last, unread: unreadGroupCount(g.id), muted: isMuted(g.id), archived: isArchived(g.id), at: last ? new Date(last.created_at).getTime() : 0 };
  });
  const archivedCount = dm.concat(grp).filter((r) => r.archived).length;
  const rows = dm.concat(grp).filter((r) => S.showArchived || !r.archived).sort((a, b) => {
    if (a.at !== b.at) return b.at - a.at;
    const an = a.kind === 'group' ? groupName(a.g) : nameOf(a.p);
    const bn = b.kind === 'group' ? groupName(b.g) : nameOf(b.p);
    return an.localeCompare(bn);
  });

  list.innerHTML = rows.map((r) => {
    if (r.kind === 'group') {
      const count = membersOf(r.id).length;
      const sub = r.last ? previewFor(r.last, true) : (count + (count === 1 ? ' member' : ' members'));
      return `<li>
      <button class="row" data-open-group="${esc(r.id)}">
        ${groupAvatarHTML(r.g, 'av-52')}
        <span class="row-main">
          <span class="row-top">
            <span class="row-name">${esc(groupName(r.g))}</span>
            ${r.last ? `<span class="row-time">${esc(fmtListTime(r.last.created_at))}</span>` : ''}
          </span>
          <span class="row-sub ${r.last ? '' : 'is-empty'}">${sub}</span>
        </span>
        ${r.unread ? '<span class="unread"></span>' : ''}
      </button>
    </li>`;
    }
    const preview = r.last ? previewFor(r.last) : 'Say something';
    return `<li>
      <button class="row${r.muted ? ' is-muted' : ''}" data-open-thread="${esc(r.id)}">
        ${avatarHTML(r.p, 'av-52', true)}
        <span class="row-main">
          <span class="row-top">
            <span class="row-name">${nameWithBadge(r.p)}${streakChip(r.id)}${r.muted ? '<span class="mute-ico" aria-label="Muted">\ud83d\udd15</span>' : ''}</span>
            ${r.last ? `<span class="row-time">${esc(fmtListTime(r.last.created_at))}</span>` : ''}
          </span>
          <span class="row-sub ${r.last ? '' : 'is-empty'}">${preview}</span>
        </span>
        ${r.unread ? '<span class="unread"></span>' : ''}
      </button>
    </li>`;
  }).join('');

  if (S.calls && S.calls.length) {
    const last = S.calls[0];
    const other = last.caller === S.me.id ? last.callee : last.caller;
    const p = S.profiles.get(other) || { id: other, username: 'unknown' };
    const missed = last.status === 'missed' || last.status === 'declined';
    const when = fmtListTime(last.created_at);
    list.insertAdjacentHTML('afterbegin', '<li class="arch-item"><button class="row arch-row calls-row' + (missed ? ' is-missed' : '') + '" type="button" data-calls-open="1">'
      + '<span class="arch-ico call-ico' + (missed ? ' is-missed' : '') + '" aria-hidden="true">'
      + (last.kind === 'video' ? '\u{1F4F9}' : '\u260E') + '</span>'
      + '<span class="row-main"><span class="row-name">Calls</span>'
      + '<span class="row-sub">' + (missed ? 'Missed call' : 'Last call') + ' \u00b7 ' + esc(nameOf(p)) + ' \u00b7 ' + esc(when) + '</span></span>'
      + '<span class="arch-chev" aria-hidden="true">\u203a</span></button></li>');
  }
  if (archivedCount) {
    /* at the top, as its own entry, not a footnote at the bottom of the list */
    list.insertAdjacentHTML('afterbegin', '<li class="arch-item"><button class="row arch-row" type="button" data-archived-toggle="1" aria-expanded="' + (S.showArchived ? 'true' : 'false') + '">'
      + '<span class="arch-ico" aria-hidden="true">\ud83d\uddc4</span>'
      + '<span class="row-main"><span class="row-name">Archived</span>'
      + '<span class="row-sub">' + archivedCount + ' chat' + (archivedCount === 1 ? '' : 's') + (S.showArchived ? ' shown' : '') + '</span></span>'
      + '<span class="arch-chev" aria-hidden="true">' + (S.showArchived ? '\u2304' : '\u203a') + '</span></button></li>');
  }
  $('#chats-empty').hidden = rows.length > 0 || archivedCount > 0;
  syncAppBadge();
}

function previewFor(m, inGroup) {
  const who = m.sender === S.me.id ? 'You: '
    : (inGroup ? nameOf(S.profiles.get(m.sender) || {}) + ': ' : '');
  if (m.deleted_at) return who + 'Message deleted';
  if (m.attachment_type === 'image') return who + '\ud83d\udcf7 Photo';
  if (m.attachment_type === 'video') return who + '\ud83c\udfac Video';
  if (m.attachment_type === 'audio') return who + '\ud83c\udfa4 Voice note';
  return who + esc((m.body || '').replace(/\s+/g, ' ').slice(0, 90));
}

function renderFriends() {
  if (!S.me) return;
  const uid = S.me.id;
  const incoming = S.friendships.filter((f) => f.addressee === uid && f.status === 'pending');
  const outgoing = S.friendships.filter((f) => f.requester === uid && f.status === 'pending');
  const friends = friendRows().map((f) => ({ f, p: S.profiles.get(otherId(f)) }))
    .filter((x) => x.p)
    .sort((a, b) => nameOf(a.p).localeCompare(nameOf(b.p)));

  $('#requests-block').hidden = incoming.length === 0;
  $('#request-list').innerHTML = incoming.map((f) => {
    const p = S.profiles.get(f.requester) || {};
    return `<li class="row">
      ${avatarHTML(p, 'av-46', true)}
      <span class="row-main">
        <span class="row-name">${esc(nameOf(p))}</span>
        <span class="row-sub">@${esc(p.username || '')}</span>
      </span>
      <span class="row-actions">
        <button class="mini is-on" data-accept="${esc(f.id)}">Accept</button>
        <button class="mini is-muted" data-decline="${esc(f.id)}">No</button>
      </span>
    </li>`;
  }).join('');

  $('#sent-block').hidden = outgoing.length === 0;
  $('#sent-list').innerHTML = outgoing.map((f) => {
    const p = S.profiles.get(f.addressee) || {};
    return `<li class="row">
      ${avatarHTML(p, 'av-46', true)}
      <span class="row-main">
        <span class="row-name">${esc(nameOf(p))}</span>
        <span class="row-sub">Waiting for them to accept</span>
      </span>
      <span class="row-actions"><button class="mini is-muted" data-cancel="${esc(f.id)}">Cancel</button></span>
    </li>`;
  }).join('');

  $('#friend-list').innerHTML = friends.map(({ f, p }) => `<li class="row-wrap">
      <button class="row" data-open-thread="${esc(p.id)}">
        ${avatarHTML(p, 'av-46', true)}
        <span class="row-main">
          <span class="row-name">${esc(nameOf(p))}</span>
          <span class="row-sub">@${esc(p.username)}</span>
        </span>
      </button>
      <span class="row-acts">
        <button class="mini is-muted" data-remove="${esc(f.id)}">Remove</button>
        <button class="mini is-muted" data-block="${esc(p.id)}">Block</button>
      </span>
    </li>`).join('');

  const blockedIds = [...(S.blocks || [])];
  const blockedBlock = $('#blocked-block');
  if (blockedBlock) {
    blockedBlock.hidden = blockedIds.length === 0;
    const bl = $('#blocked-list');
    if (bl) bl.innerHTML = blockedIds.map((uid) => {
      const p = S.profiles.get(uid) || { id: uid, username: 'unknown' };
      return `<li class="row-wrap">
        <span class="row">${avatarHTML(p, 'av-46')}
          <span class="row-main"><span class="row-name">${nameWithBadge(p)}</span><span class="row-sub">@${esc(p.username || '')}</span></span>
        </span>
        <button class="mini is-muted" data-unblock="${esc(uid)}">Unblock</button>
      </li>`;
    }).join('');
  }

  $('#friends-empty').hidden = friends.length > 0 || incoming.length > 0 || outgoing.length > 0;
}

function renderProfile() {
  const cur = S.myStatus || 'online';
  const picker = `<div class="status-block">
    <p class="status-label">Status</p>
    <div class="status-picker" id="status-picker">${STATUS_CHOICES.map(([k, l]) =>
      `<button class="status-chip${k === cur ? ' is-on' : ''}" data-set-status="${k}"><i class="dot is-${k}"></i>${l}</button>`).join('')}</div>
  </div>`;
  const themeCur = S.appTheme || (S.me && S.me.app_theme) || 'midnight';
  const themeBlock = `<div class="status-block">
    <p class="status-label">App theme</p>
    <div class="theme-row" id="theme-row">${APP_THEMES.map(([k, label, bg, panel]) =>
      `<button class="theme-pick${k === themeCur ? ' is-on' : ''}" data-theme-pick="${k}">
         <span class="theme-swatch" style="background:${bg}"><i style="background:${panel}"></i><b style="background:${panel}"></b></span>
         <span>${label}</span>
       </button>`).join('')}</div>
  </div>`;
  $('#profile-card').innerHTML = (S.me ? profileCardHTML(S.me) : '');
  if (S.me) {
    const card = $('#profile-card');
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'mood-open';
    btn.setAttribute('data-mood-open', '1');
    btn.innerHTML = '<span>' + (S.me.mood ? esc(S.me.mood) : 'Set a mood') + '</span><b>Change</b>';
    card.appendChild(btn);
  }
}

function fmtLastSeen(ts) {
  const t = new Date(ts).getTime();
  if (!t) return '';
  const m = Math.floor((Date.now() - t) / 60000);
  if (m < 1) return 'Last seen just now';
  if (m < 60) return 'Last seen ' + m + 'm ago';
  const h = Math.floor(m / 60);
  if (h < 24) return 'Last seen ' + h + 'h ago';
  const d = Math.floor(h / 24);
  return d === 1 ? 'Last seen yesterday' : 'Last seen ' + d + 'd ago';
}

function lastSeenLine(uid) {
  const p = S.presence.get(uid);
  if (!p || !p.last_seen) return '';
  return fmtLastSeen(p.last_seen);
}

async function loadPresence() {
  if (!S.me) return;
  const ids = [...S.profiles.keys()];
  const out = new Map();
  try {
    const { data } = await db.from('presence').select('*').in('user_id', ids.length ? ids : [S.me.id]);
    (data || []).forEach((r) => out.set(r.user_id, r));
  } catch (err) { console.warn('hush: presence', err); }
  S.presence = out;
  const mine = out.get(S.me.id);
  if (mine) S.showLastSeen = !!mine.visible;
}

async function beatPresence() {
  if (!S.me) return;
  try {
    await db.from('presence').upsert({ user_id: S.me.id, last_seen: new Date().toISOString(), visible: S.showLastSeen }, { onConflict: 'user_id' });
  } catch (err) { console.warn('hush: beat', err); }
}

async function setLastSeen(on) {
  S.showLastSeen = !!on;
  await beatPresence();
  renderSettings();
  toast(on ? 'Others can see when you were last online' : 'Last seen is off');
}

function urlB64ToUint8Array(base64String) {
  const padding = '='.repeat((4 - (base64String.length % 4)) % 4);
  const base64 = (base64String + padding).replace(/-/g, '+').replace(/_/g, '/');
  const raw = atob(base64);
  const out = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) out[i] = raw.charCodeAt(i);
  return out;
}

function pushSupported() {
  return ('serviceWorker' in navigator) && ('PushManager' in window) && ('Notification' in window);
}

async function pushState() {
  if (!pushSupported()) return 'unsupported';
  if (Notification.permission === 'denied') return 'blocked';
  try {
    const reg = await navigator.serviceWorker.getRegistration('/hush/');
    const sub = reg ? await reg.pushManager.getSubscription() : null;
    if (sub && Notification.permission === 'granted') return 'on';
  } catch {}
  return Notification.permission === 'granted' ? 'ready' : 'off';
}

function hidePushBanner() {
  const b = document.getElementById('push-banner');
  if (b) b.hidden = true;
}

async function refreshPushBanner() {
  const b = document.getElementById('push-banner');
  if (!b || !S.me) return;
  const st = await pushState();
  S.pushState = st;
  const dismissed = (() => { try { return localStorage.getItem('hush.pushOff') === '1'; } catch { return false; } })();
  b.hidden = (st === 'on') || dismissed || st === 'unsupported' || st === 'blocked';
}

async function enablePush() {
  if (!pushSupported()) { toast('This browser cannot show notifications.'); return; }
  let perm = Notification.permission;
  if (perm !== 'granted') perm = await Notification.requestPermission();
  if (perm !== 'granted') {
    toast('Notifications are blocked. Allow them in your phone settings for Hush.');
    renderSettings();
    await refreshPushBanner();
    return;
  }
  try {
    const reg = await navigator.serviceWorker.register('/hush/sw.js', { scope: '/hush/' });
    await navigator.serviceWorker.ready;
    let sub = await reg.pushManager.getSubscription();
    if (!sub) sub = await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: urlB64ToUint8Array(VAPID_PUBLIC) });
    const j = sub.toJSON();
    const { error } = await db.from('push_subs').upsert({
      endpoint: j.endpoint, user_id: S.me.id, p256dh: j.keys.p256dh, auth: j.keys.auth
    }, { onConflict: 'endpoint' });
    if (error) throw error;
    try { localStorage.removeItem('hush.pushOff'); } catch {}
    hidePushBanner();
    renderSettings();
    toast('Notifications on');
  } catch (err) {
    console.warn('hush: push on', err);
    toast('Could not turn on notifications.');
  }
}

async function disablePush() {
  try {
    const reg = await navigator.serviceWorker.getRegistration('/hush/');
    const sub = reg ? await reg.pushManager.getSubscription() : null;
    if (sub) {
      await db.from('push_subs').delete().eq('endpoint', sub.endpoint);
      await sub.unsubscribe();
    }
    try { localStorage.setItem('hush.pushOff', '1'); } catch {}
    renderSettings();
    toast('Notifications off');
  } catch (err) { toast('Could not turn that off.'); }
}

function hasGoogleIdentity() {
  return (S.identities || []).some((i) => i.provider === 'google');
}

async function loadIdentities() {
  try {
    if (!db.auth.getUserIdentities) { S.identities = []; return; }
    const { data } = await db.auth.getUserIdentities();
    S.identities = (data && data.identities) || [];
  } catch { S.identities = []; }
}

/* connect Google to the account you are already signed in to, so Google
   sign-in lands in this account instead of making a second one */
async function linkGoogle() {
  if (hasGoogleIdentity()) { toast('Google is already connected to this account.'); return; }
  if (!db.auth.linkIdentity) { toast('This browser cannot link Google.'); return; }
  try {
    /* remember the session we are leaving with: if the Google account turns
       out to belong to someone else, we put this one back */
    const cur = await db.auth.getSession();
    const sess = cur && cur.data ? cur.data.session : null;
    if (sess) {
      localStorage.setItem('hush.oauthBefore', JSON.stringify({
        id: sess.user.id,
        access_token: sess.access_token,
        refresh_token: sess.refresh_token
      }));
      localStorage.setItem('hush.linking', '1');
    }
    const { error } = await db.auth.linkIdentity({
      provider: 'google',
      options: { redirectTo: location.origin + location.pathname + '?from=oauth' }
    });
    if (error) throw error;
  } catch (err) {
    console.warn('hush: link google', err);
    const m = (err && err.message) || '';
    toast(/already|exists|linked/i.test(m)
      ? 'That Google account is already tied to another Hush account.'
      : 'Could not connect Google.');
  }
}

function settingsHTML() {
  const cur = S.myStatus || 'online';
  const themeCur = S.appTheme || (S.me && S.me.app_theme) || 'midnight';
  return `<div class="status-block">
      <p class="status-label">Status</p>
      <div class="status-picker" id="status-picker">${STATUS_CHOICES.map(([k, l]) =>
        `<button class="status-chip${k === cur ? ' is-on' : ''}" data-set-status="${k}"><i class="dot is-${k}"></i>${l}</button>`).join('')}</div>
    </div>
    <div class="status-block">
      <p class="status-label">App theme</p>
      <div class="theme-row" id="theme-row">${APP_THEMES.filter(([k, label, bg, panel, own]) => !own || unlockedThemes(S.me)).map(([k, label, bg, panel, own]) =>
        `<button class="theme-pick${k === themeCur ? ' is-on' : ''}${own ? ' is-owner-theme' : ''}" data-theme-pick="${k}">
           <span class="theme-swatch" style="background:${bg}"><i style="background:${panel}"></i><b style="background:${panel}"></b></span>
           <span>${label}${own ? ' \ud83d\udc51' : ''}</span>
         </button>`).join('')}</div>
    </div>
    <div class="status-block">
      <p class="status-label">Notifications</p>
      <button class="settings-row" id="set-push"><span>Message notifications</span><b id="set-push-val">${
        S.pushState === 'on' ? 'On' : S.pushState === 'blocked' ? 'Blocked' : S.pushState === 'unsupported' ? 'Not supported' : 'Off'}</b></button>
    </div>
    <div class="status-block">
      <p class="status-label">Privacy</p>
      <button class="settings-row" id="set-lastseen"><span>Show last seen</span><b id="set-lastseen-val">${S.showLastSeen ? 'On' : 'Off'}</b></button>
      <button class="settings-row" id="set-recovery"><span>Recovery code</span><b id="set-recovery-val">Create</b></button>
    </div>
    <div class="status-block">
      <p class="status-label">Videos</p>
      <button class="settings-row" id="set-sound">
        <span>Play videos with sound</span><b id="set-sound-val">${soundOn() ? 'On' : 'Off'}</b>
      </button>
    </div>
    ${isOwner(S.me) ? `<div class="status-block">
      <p class="status-label">Owner</p>
      <button class="settings-row" id="set-owner-panel"><span>Owner panel</span><b>Open</b></button>
      <button class="settings-row" id="own-wave"><span>Send a wave</span><b>Send</b></button>
      <button class="settings-row" id="own-notice"><span>Announcement</span><b>Post</b></button>
      <button class="settings-row" id="own-notice-clear"><span>Clear announcement</span><b>Clear</b></button>
      <button class="settings-row" id="own-reset"><span>Reset someone's password</span><b>Open</b></button>
    </div>` : ''}
    <div class="status-block">
      <p class="status-label">Sign-in</p>
      <button class="settings-row" id="set-link-google"><span>${hasGoogleIdentity() ? 'Google connected' : 'Connect Google'}</span><b>${hasGoogleIdentity() ? 'On' : 'Link'}</b></button>
    </div>
    <div class="status-block">
      <p class="status-label">Account</p>
      <button class="settings-row" id="set-signout"><span>Sign out</span><b>@${esc((S.me && S.me.username) || '')}</b></button>
    </div>`;
}

function openSettings() {
  let el = document.getElementById('settings');
  if (!el) {
    el = document.createElement('div');
    el.id = 'settings';
    el.className = 'overlay thread settings-sheet';
    el.hidden = true;
    el.innerHTML = '<header class="thread-bar"><button class="icon-btn" id="set-close" aria-label="Close">'
      + '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M15 5l-7 7 7 7"/></svg></button>'
      + '<span class="sheet-title">Settings</span></header><div class="scroll" id="settings-body"></div>';
    document.body.appendChild(el);
    el.querySelector('#set-close').onclick = () => { el.hidden = true; };
    el.querySelector('#settings-body').addEventListener('click', (e) => {
      const st = e.target.closest('[data-set-status]');
      if (st) { setStatus(st.getAttribute('data-set-status')); return; }
      const th = e.target.closest('[data-theme-pick]');
      if (th) { setAppTheme(th.dataset.themePick); return; }
      if (e.target.closest('#set-signout')) { el.hidden = true; signOut(); return; }
      if (e.target.closest('#set-sound')) { setSound(!soundOn()); renderSettings(); }
      if (e.target.closest('#set-link-google')) { linkGoogle(); return; }
      if (e.target.closest('#set-owner-panel')) { window.location.href = 'owner.html'; return; }
      if (e.target.closest('#set-recovery')) { createRecoveryCode(); return; }
      if (e.target.closest('#own-reset')) { openResetSheet('owner'); return; }
      if (e.target.closest('#set-push')) { if (S.pushState === 'on') disablePush(); else enablePush(); return; }
      if (e.target.closest('#set-lastseen')) { setLastSeen(!S.showLastSeen); return; }
      if (e.target.closest('#own-wave')) { sendShout('wave', 'THE OWNER IS HERE'); return; }
      if (e.target.closest('#own-notice')) { openShoutSheet(); return; }
      if (e.target.closest('#own-notice-clear')) { clearNotice(); return; }
    });
  }
  el.hidden = false;
  renderSettings();
}

function renderSettings() {
  const body = document.getElementById('settings-body');
  if (body) body.innerHTML = settingsHTML();
}

/* ---------------- render: thread ---------------- */
function setReplyTo(mid) {
  const m = S.messages.find((x) => x.id === mid);
  if (!m) return;
  S.replyTo = mid;
  const who = m.sender === S.me.id ? 'You' : nameOf(S.profiles.get(m.sender) || {});
  const snippet = m.attachment_type === 'image' ? 'Photo'
    : m.attachment_type === 'video' ? 'Video'
    : m.attachment_type === 'audio' ? 'Voice note'
    : m.attachment_type === 'file' ? 'File'
    : (m.body || '').replace(/\s+/g, ' ').slice(0, 60);
  $('#reply-quote').innerHTML = `<b>${esc(who)}</b> ${esc(snippet)}`;
  $('#reply-bar').hidden = false;
  $('#composer-input').focus();
}
function clearReply() {
  S.replyTo = null;
  $('#reply-bar').hidden = true;
  $('#reply-quote').textContent = '';
}

function openSearch() {
  const p = $('#search-panel');
  if (!p) return;
  p.hidden = false;
  const inp = $('#search-input');
  if (inp) { inp.value = ''; setTimeout(() => inp.focus(), 80); }
  runMessageSearch('');
}
function closeSearch() {
  const p = $('#search-panel');
  if (p) p.hidden = true;
}
function runMessageSearch(q) {
  const box = $('#search-results');
  if (!box || !S.me) return;
  const term = (q || '').trim().toLowerCase();
  if (!term) {
    box.innerHTML = '<p class="empty">Type a word to find it in your chats.</p>';
    return;
  }
  const hits = S.messages.filter((m) => (m.body || '').toLowerCase().includes(term)).slice(-60).reverse();
  if (!hits.length) {
    box.innerHTML = '<p class="empty">Nothing matches that.</p>';
    return;
  }
  box.innerHTML = hits.map((m) => {
    const other = m.sender === S.me.id ? m.recipient : m.sender;
    const peer = S.profiles.get(other) || {};
    const i = (m.body || '').toLowerCase().indexOf(term);
    const from = Math.max(0, i - 24);
    const snip = (m.body || '').slice(from, from + 90);
    return '<button class="search-hit" data-search-open="' + esc(other) + '">'
      + '<span class="search-hit-who">' + esc(nameOf(peer)) + ' \u00b7 ' + esc(fmtClock(m.created_at)) + '</span>'
      + '<span class="search-hit-body">' + (from > 0 ? '...' : '') + esc(snip) + '</span>'
      + '</button>';
  }).join('');
}

function openThread(peerId) {
  S.activeGroup = null;
  S.activePeer = peerId;
  openFromRow();
  markSeen(peerId);
  hidePeerTyping();
  clearReply();
  cancelEdit();
  S.effect = null;
  paintEffectBtn();
  liveThreadCount = -1;
  renderThread();
  $('#thread').hidden = false;
  pinBottomSoon();
  renderChats();
  checkPeerTyping();
  startTypingPoll();
}
let typingPoll = null;
function startTypingPoll() {
  stopTypingPoll();
  typingPoll = setInterval(() => {
    if (document.hidden || !S.activePeer) return;
    checkPeerTyping();
  }, 4000);
}
function stopTypingPoll() {
  if (typingPoll) { clearInterval(typingPoll); typingPoll = null; }
}
function closeThread() {
  hidePeerTyping();
  stopTypingPoll();
  clearReply();
  S.activePeer = null;
  S.activeGroup = null;
  $('#thread').hidden = true;
  renderChats();
}

const GAP_MS = 10 * 60 * 1000;

function oneBubble(m, st, opts) {
  const out = [];
  const t = new Date(m.created_at).getTime();
  const day = fmtDay(m.created_at);
  if (day !== st.lastDay) {
    out.push(`<li class="day-sep">${esc(day)}</li>`);
    st.lastDay = day; st.lastSender = ''; st.lastTime = 0;
  }
  if (!st.lastTime || (t - st.lastTime) > GAP_MS) {
    out.push(`<li class="day-sep time-sep">${esc(fmtClock(m.created_at))}</li>`);
    st.lastSender = '';
  }
  const mine = m.sender === S.me.id;
  const gap = st.lastSender !== m.sender || (t - st.lastTime) > 5 * 60 * 1000;
  if (opts && opts.who && !mine && gap) {
    const who = S.profiles.get(m.sender) || {};
    const wav = who.avatar_url
      ? '<img src="' + esc(who.avatar_url) + '" alt="">'
      : '<span class="who-emoji">' + esc(who.avatar_emoji || '\ud83d\ude42') + '</span>';
    out.push('<li class="bubble-who"><span class="who-av" style="--accent:' + esc(who.accent || '#ffb86b') + '">' + wav + '</span><span class="who-name">' + esc(nameOf(who)) + '</span></li>');
  }
  const gone = !!m.deleted_at;
  const media = gone ? '' : mediaHTML(m);
  const quoted = gone ? '' : quotedHTML(m);
  const text = gone ? '<span class="bubble-text is-gone">Message deleted</span>'
    : (m.body ? `<span class="bubble-text">${esc(m.body)}</span>` : '');
  const meta = m.attachment_meta || {};
  const fx = meta.effect ? ' fx-' + esc(meta.effect) : '';
  const fwd = (!gone && m.forwarded_from) ? '<span class="bubble-fwd">Forwarded</span>' : '';
  const edited = (!gone && m.edited_at) ? '<span class="bubble-edited">edited</span>' : '';
  const fromOwner = !mine && isOwner(S.profiles.get(m.sender));
  /* A bubble animates in once, the first time this device draws it, so a
     re-render of the whole thread does not replay every animation. */
  const fresh = !drawnBubbles.has(m.id);
  if (fresh) drawnBubbles.add(m.id);
  const cls = `bubble ${mine ? 'me' : 'them'}${gap ? ' gap' : ''}${media ? ' has-media' : ''}${quoted ? ' has-quote' : ''}${fromOwner ? ' from-owner' : ''}${gone ? ' is-gone' : ''}${fresh ? ' is-fresh' : ''}${mine && !String(m.id).startsWith('tmp-') ? ' is-sent' : ''}${fx}`;
  out.push(`<li class="${cls}" data-mid="${esc(m.id)}">${fwd}${quoted}${media}${text}${edited}<span class="rx-strip" data-rx="${esc(m.id)}" hidden></span></li>`);
  st.lastSender = m.sender; st.lastTime = t;
  return out.join('');
}

/* ---------------- message reactions ---------------- */
const RX_EMOJI = ['\u2764\ufe0f', '\ud83d\ude02', '\ud83d\udc4d', '\ud83d\ude2e', '\ud83d\ude22', '\ud83d\udd25'];

function rxMap(mid) {
  let m = S.reactions.get(mid);
  if (!m) { m = new Map(); S.reactions.set(mid, m); }
  return m;
}

function applyReactionChips(root) {
  if (!S.me) return;
  const scope = root || document;
  /* a bubble's id changes when a just-sent message is confirmed, so the strip
     inside it follows the bubble rather than keeping a stale key */
  scope.querySelectorAll('.bubble[data-mid]').forEach((b) => {
    const s = b.querySelector('[data-rx]');
    if (s && s.getAttribute('data-rx') !== b.dataset.mid) s.setAttribute('data-rx', b.dataset.mid);
  });
  scope.querySelectorAll('[data-rx]').forEach((el) => {
    const mid = el.getAttribute('data-rx');
    const map = S.reactions.get(mid);
    if (!map || !map.size) { el.hidden = true; el.innerHTML = ''; return; }
    const counts = new Map();
    map.forEach((e) => counts.set(e, (counts.get(e) || 0) + 1));
    const mine = map.get(S.me.id);
    el.innerHTML = [...counts.entries()]
      .sort((a, b) => b[1] - a[1])
      .map(([e, n]) => '<button type="button" class="rx-chip' + (mine === e ? ' is-mine' : '') + '" data-rx-emoji="' + esc(e) + '">' + esc(e) + (n > 1 ? '<b>' + n + '</b>' : '') + '</button>')
      .join('');
    el.hidden = false;
  });
}

async function loadReactions(ids) {
  const list = (ids || []).filter((id) => id && !String(id).startsWith('tmp-'));
  if (!list.length) return;
  const { data, error } = await db.from('message_reactions').select('message_id,user_id,emoji').in('message_id', list);
  if (error) return;
  (data || []).forEach((r) => rxMap(r.message_id).set(r.user_id, r.emoji));
  applyReactionChips();
}

async function toggleReaction(mid, emoji) {
  if (!S.me || !mid || String(mid).startsWith('tmp-')) return;
  const map = rxMap(mid);
  const had = map.get(S.me.id) || null;
  const next = had === emoji ? null : emoji;
  if (next) map.set(S.me.id, next); else map.delete(S.me.id);
  applyReactionChips();
  const res = next
    ? await db.from('message_reactions').upsert({ message_id: mid, user_id: S.me.id, emoji: next }, { onConflict: 'message_id,user_id' })
    : await db.from('message_reactions').delete().eq('message_id', mid).eq('user_id', S.me.id);
  if (res.error) {
    if (had) map.set(S.me.id, had); else map.delete(S.me.id);
    applyReactionChips();
    toast('Could not save that reaction.');
  }
}

let rxSuppressClick = false;
function closeReactionPicker() {
  const el = document.getElementById('rx-picker');
  if (el) el.remove();
  document.removeEventListener('pointerdown', onRxOutside, true);
}
function onRxOutside(e) {
  const el = document.getElementById('rx-picker');
  if (el && !el.contains(e.target)) closeReactionPicker();
}
function openReactionPicker(bubbleEl, mid) {
  closeReactionPicker();
  const r = bubbleEl.getBoundingClientRect();
  const el = document.createElement('div');
  el.className = 'rx-picker';
  el.id = 'rx-picker';
  const msg = S.messages.find((x) => x.id === mid) || S.groupMessages.find((x) => x.id === mid) || {};
  const owned = msg.sender === S.me.id && !msg.deleted_at;
  const acts = [];
  if (owned && msg.body) acts.push(['edit', 'Edit']);
  acts.push(['forward', 'Forward']);
  acts.push(['pin', (S.activeGroup ? !!msg.pinned : markHas(mid, 'pin')) ? 'Unpin' : 'Pin']);
  acts.push(['star', markHas(mid, 'star') ? 'Unstar' : 'Star']);
  if (owned) acts.push(['delete', 'Delete']);
  el.innerHTML = '<div class="rx-row">'
    + RX_EMOJI.map((e) => '<button type="button" class="rx-pick" data-pick="' + esc(e) + '">' + esc(e) + '</button>').join('')
    + '<button type="button" class="rx-pick rx-copy" data-copy="1" aria-label="Copy text">\u2398</button>'
    + '</div><div class="rx-acts">'
    + acts.map(([k, l]) => '<button type="button" class="rx-act" data-act="' + k + '">' + l + '</button>').join('')
    + '</div>';
  document.body.appendChild(el);
  const w = el.offsetWidth || 296;
  const left = Math.max(8, Math.min(r.left + r.width / 2 - w / 2, window.innerWidth - w - 8));
  const top = r.top > 90 ? r.top - 56 : r.bottom + 8;
  el.style.left = left + 'px';
  el.style.top = top + 'px';
  el.addEventListener('click', async (ev) => {
    if (ev.target.closest('[data-copy]')) {
      const text = (bubbleEl.querySelector('.bubble-text') || {}).textContent || '';
      closeReactionPicker();
      try { await navigator.clipboard.writeText(text); toast('Copied'); } catch (e) { toast('Could not copy.'); }
      return;
    }
    const act = ev.target.closest('[data-act]');
    if (act) {
      const k = act.getAttribute('data-act');
      closeReactionPicker();
      runMessageAction(k, mid);
      return;
    }
    const b = ev.target.closest('[data-pick]');
    if (!b) return;
    toggleReaction(mid, b.getAttribute('data-pick'));
    closeReactionPicker();
  });
  rxSuppressClick = true;
  setTimeout(() => document.addEventListener('pointerdown', onRxOutside, true), 0);
}

/* The shell is a fixed column, so its height decides where the tab bar and the
   composer land. Two things get that wrong on iOS: visualViewport.height can
   come back short of the screen on first paint in an installed app (which
   leaves a dead band under the tab bar), and the keyboard shrinks the visible
   area. Take the screen height when we are installed, and only follow the
   visual viewport while the keyboard is actually up. */
function fitShell() {
  const root = document.documentElement;
  const app = document.getElementById('app');
  const vv = window.visualViewport;
  const installed = (window.matchMedia && window.matchMedia('(display-mode: standalone)').matches) || navigator.standalone === true;
  let base = Math.max(root.clientHeight || 0, window.innerHeight || 0);
  const screenH = Math.round((window.screen && window.screen.height) || 0);
  if (installed && screenH > base && screenH - base < 140) base = screenH;
  if (!base) return;
  const vvH = vv ? Math.round(vv.height) : base;
  const keyboard = !!vv && base - vvH > 90;
  const h = keyboard ? vvH : base;
  const top = keyboard ? (Math.round(vv.offsetTop) || 0) : 0;
  root.style.setProperty('--app-h', h + 'px');
  root.style.setProperty('--app-top', top + 'px');
  if (app) { app.style.height = h + 'px'; app.style.top = top + 'px'; }
}
window.addEventListener('resize', fitShell);
window.addEventListener('orientationchange', () => setTimeout(fitShell, 120));
window.addEventListener('pageshow', () => { fitShell(); setTimeout(fitShell, 250); });
document.addEventListener('visibilitychange', () => { if (!document.hidden) fitShell(); });
if (window.visualViewport) {
  window.visualViewport.addEventListener('resize', fitShell);
  window.visualViewport.addEventListener('scroll', fitShell);
}
/* the first measurement can land before iOS settles the status bar area, so
   take it again a few times instead of trusting the boot value */
[0, 80, 300, 900, 2000].forEach((ms) => setTimeout(fitShell, ms));

function pinBottom() {
  const sc = $('#thread-scroll');
  if (!sc || sc.offsetParent === null) return;
  sc.scrollTop = sc.scrollHeight;
}

/* Open a conversation at the newest message: layout, images and the thread view
   all settle at different moments, so pin a few times and stop. */
function pinBottomSoon() {
  pinBottom();
  requestAnimationFrame(pinBottom);
  setTimeout(pinBottom, 120);
  setTimeout(pinBottom, 400);
}

function applyComposerState() {
  const input = $('#composer-input');
  const send = $('#send-btn');
  const ch = S.activeGroup ? activeChannel() : null;
  const readonly = !!(ch && ch.readonly);
  if (input) {
    input.disabled = readonly;
    input.placeholder = readonly ? 'Read-only channel' : 'Message';
  }
  if (send) send.disabled = readonly;
}

function renderThread() {
  applyComposerState();
  if (S.activeGroup) { renderGroupThread(); paintThreadExtras(); return; }
  const callsOn = document.querySelector('.thread-calls:not(.thread-gcalls)');
  if (callsOn) callsOn.style.display = '';
  const gcallsOn = document.querySelector('.thread-gcalls');
  if (gcallsOn) gcallsOn.style.display = 'none';
  const peer = S.profiles.get(S.activePeer);
  if (!peer) return;
  $('#thread-av').innerHTML = peer.avatar_url ? `<img src="${esc(peer.avatar_url)}" alt="">` : esc(peer.avatar_emoji || '🙂');
  $('#thread-av').style.setProperty('--accent', peer.accent || '#ffb86b');
  $('#thread-name').innerHTML = '<span class="nm">' + esc(nameOf(peer)) + '</span>' + ownerBadge(peer);
  ensureCallButtons();
  const pst = statusOf(S.activePeer);
  const seen = pst === 'online' ? '' : lastSeenLine(peer.id);
  /* one line only: when there is a last-seen time, that is the line. "Offline"
     plus a truncated time told him nothing. */
  $('#thread-handle').innerHTML = '@' + esc(peer.username) + (seen
    ? ' · <span class="thread-seen">' + esc(seen) + '</span><span id="thread-status" class="thread-status is-' + pst + '" hidden></span>'
    : ' · <span id="thread-status" class="thread-status is-' + pst + '">' + STATUS_LABEL[pst] + '</span>');
  paintThreadExtras();

  const msgs = threadWith(S.activePeer).slice().sort((a, b) => new Date(a.created_at) - new Date(b.created_at));
  const st = { lastDay: '', lastSender: '', lastTime: 0 };
  const out = [];
  msgs.forEach((m) => out.push(oneBubble(m, st)));
  if (!msgs.length) {
    const d = fmtDay(new Date().toISOString());
    out.push(`<li class="day-sep">${esc(d)}</li>`);
    st.lastDay = d;
  }
  const lastMine = msgs.filter((m) => m.sender === S.me.id).slice(-1)[0];
  if (lastMine && lastMine.seen_at) out.push('<li class="seen-tag">Seen</li>');
  $('#bubble-list').innerHTML = out.join('');
  S.sep = st;
  applyChatTheme();
  applyReactionChips();
  loadReactions(msgs.map((m) => m.id)).catch(() => {});
  pinBottom();
}

function updateSeenTag() {
  const list = $('#bubble-list');
  if (!list || !S.me || S.activeGroup) return;
  const old = list.querySelector('.seen-tag');
  if (old) old.remove();
  const msgs = threadWith(S.activePeer) || [];
  const lastMine = msgs.filter((m) => m.sender === S.me.id).slice(-1)[0];
  if (lastMine && lastMine.seen_at) list.insertAdjacentHTML('beforeend', '<li class="seen-tag">Seen</li>');
}

/* Append one message without rebuilding the thread (keeps media, avoids lag/jump). */
function appendMessage(m) {
  const list = $('#bubble-list');
  if (!list || !S.sep || !S.me) { renderThread(); return null; }
  const existing = list.querySelector('[data-mid="' + m.id + '"]');
  if (existing) return existing;
  const only = list.children.length === 1 && list.firstElementChild.classList.contains('day-sep') ? list.firstElementChild : null;
  const html = oneBubble(m, S.sep, { who: !!S.activeGroup });
  const sending = String(m.id).startsWith('tmp-');
  if (only) only.remove();
  list.insertAdjacentHTML('beforeend', html);
  const made = list.querySelector('[data-mid="' + m.id + '"]');
  if (made) {
    made.classList.add('is-new');
    if (sending) made.classList.add('is-sending');
  }
  updateSeenTag();
  pinBottom();
  return made;
}

let typingSentAt = 0;
function pingTyping() {
  if (!S.activePeer || !S.me) return;
  const now = Date.now();
  if (now - typingSentAt < 2500) return;
  typingSentAt = now;
  db.from('typing')
    .upsert({ user_id: S.me.id, peer_id: S.activePeer, updated_at: new Date().toISOString() }, { onConflict: 'user_id,peer_id' })
    .then(() => {})
    .catch(() => {});
}

let peerTypingTimer = null;
function showPeerTyping() {
  const el = $('#typing-indicator');
  if (!el) return;
  el.hidden = false;
  const sc = $('#thread-scroll');
  if (sc) requestAnimationFrame(() => { sc.scrollTop = sc.scrollHeight; });
  clearTimeout(peerTypingTimer);
  peerTypingTimer = setTimeout(() => { el.hidden = true; }, 5000);
}
function hidePeerTyping() {
  const el = $('#typing-indicator');
  if (el) el.hidden = true;
  clearTimeout(peerTypingTimer);
}
async function checkPeerTyping() {
  if (!S.activePeer || !S.me) return;
  const { data } = await db.from('typing').select('user_id,updated_at')
    .eq('peer_id', S.me.id).eq('user_id', S.activePeer).limit(1);
  const row = data && data[0];
  if (row && Date.now() - new Date(row.updated_at).getTime() < 6000) showPeerTyping();
}

/* ---------------- media messages ---------------- */
let recorder = null, recChunks = [], recStart = 0, recTimer = null, recStream = null;

/* The call list. Nothing on the web showed a missed call before this: the row
   was written to the calls table and never read back, so a call he missed while
   the page was shut left no trace anywhere. */
function callsSheet() {
  let el = document.getElementById('calls');
  if (!el) {
    el = document.createElement('div');
    el.id = 'calls';
    el.className = 'overlay thread settings-sheet';
    el.hidden = true;
    el.innerHTML = '<header class="thread-bar"><button class="icon-btn" id="calls-close" aria-label="Close">'
      + '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M15 5l-7 7 7 7"/></svg></button>'
      + '<span class="sheet-title">Calls</span></header><div class="scroll" id="calls-body"></div>';
    document.body.appendChild(el);
    el.querySelector('#calls-close').onclick = () => { el.hidden = true; };
    el.querySelector('#calls-body').addEventListener('click', (e) => {
      const back = e.target.closest('[data-call-back]');
      if (back) {
        const id = back.getAttribute('data-call-back');
        const kind = back.getAttribute('data-call-kind') || 'audio';
        el.hidden = true;
        openThread(id);
        startCall(kind === 'video' ? 'video' : 'audio');
        return;
      }
      const row = e.target.closest('[data-call-peer]');
      if (row) { el.hidden = true; openThread(row.getAttribute('data-call-peer')); }
    });
  }
  renderCalls();
  el.hidden = false;
}

function renderCalls() {
  const body = document.getElementById('calls-body');
  if (!body || !S.me) return;
  if (!S.calls.length) {
    body.innerHTML = '<p class="hint-block">No calls yet.</p>';
    return;
  }
  body.innerHTML = S.calls.map((c) => {
    const outgoing = c.caller === S.me.id;
    const other = outgoing ? c.callee : c.caller;
    const p = S.profiles.get(other) || { id: other, username: 'unknown' };
    const missed = c.status === 'missed' || c.status === 'declined';
    const label = missed ? (outgoing ? 'No answer' : 'Missed') : (outgoing ? 'Outgoing' : 'Incoming');
    return '<div class="call-row' + (missed ? ' is-missed' : '') + '">'
      + '<button class="call-main" type="button" data-call-peer="' + esc(other) + '">'
      + avatarHTML(p, 'av-44', false)
      + '<span class="row-main"><span class="row-name">' + esc(nameOf(p)) + '</span>'
      + '<span class="row-sub">' + (c.kind === 'video' ? 'Video' : 'Voice') + ' \u00b7 ' + label + ' \u00b7 ' + esc(fmtListTime(c.created_at)) + '</span></span>'
      + '</button>'
      + '<button class="icon-btn call-again" type="button" data-call-back="' + esc(other) + '" data-call-kind="' + esc(c.kind || 'audio') + '" aria-label="Call back">'
      + '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6.6 3.5c.7 0 1.3.4 1.6 1l1 2.1c.3.7.1 1.5-.5 2l-.9.7c.9 1.9 2.4 3.4 4.3 4.3l.7-.9c.5-.6 1.3-.8 2-.5l2.1 1c.6.3 1 .9 1 1.6v2c0 1-.8 1.8-1.8 1.7C9.7 18.7 5.3 14.3 4.9 6.3c0-1 .8-1.8 1.7-1.8z"/></svg></button>'
      + '</div>';
  }).join('');
}

function openSheet() { $('#sheet').hidden = false; }
function closeSheet() { $('#sheet').hidden = true; }

function pickMedia() {
  closeSheet();
  const inp = $('#media-input');
  inp.value = '';
  inp.click();
}

function pickDoc() {
  closeSheet();
  const inp = $('#doc-input');
  inp.value = '';
  inp.click();
}

function fileSize(bytes) {
  const b = Number(bytes) || 0;
  if (b < 1024) return b + ' B';
  if (b < 1024 * 1024) return (b / 1024).toFixed(0) + ' KB';
  return (b / (1024 * 1024)).toFixed(1) + ' MB';
}

async function onDocPicked(file) {
  if (!file) return;
  if (file.size > 25 * 1024 * 1024) { toast('That file is over 25 MB.'); return; }
  const name = (file.name || 'file').slice(0, 120);
  const ext = ((name.split('.').pop() || 'bin').toLowerCase().replace(/[^a-z0-9]/g, '').slice(0, 8)) || 'bin';
  toast('Sending file\u2026');
  try {
    const blob = new Blob([await file.arrayBuffer()], { type: file.type || 'application/octet-stream' });
    const path = S.me.id + '/file-' + Date.now() + '.' + ext;
    const url = await uploadMedia(path, blob);
    await sendAttachment(url, 'file', null, { name: name, size: file.size, mime: file.type || '' });
  } catch (err) {
    console.warn('hush: file failed', err);
    toast('Could not send that file.');
  }
}

function extFor(type) {
  const t = type || '';
  if (t.includes('png')) return 'png';
  if (t.includes('mp4')) return 'mp4';
  if (t.includes('quicktime')) return 'mov';
  if (t.includes('webm')) return 'webm';
  if (t.includes('mpeg')) return 'mp3';
  return 'jpg';
}

async function onMediaPicked(file) {
  if (!file) return;
  const isVideo = /^video\//.test(file.type);
  const maxBytes = (isVideo ? 24 : 12) * 1024 * 1024;
  if (file.size > maxBytes) { toast('That file is too big.'); return; }
  toast(isVideo ? 'Sending video\u2026' : 'Sending photo\u2026');
  try {
    let payload;
    if (isVideo) {
      payload = new Blob([await file.arrayBuffer()], { type: file.type || 'video/mp4' });
    } else {
      const raw = new Blob([await file.arrayBuffer()], { type: file.type || 'image/jpeg' });
      try { payload = await compressImage(raw, 1600); } catch { payload = raw; }
    }
    const path = `${S.me.id}/msg-${Date.now()}.${extFor(payload.type || file.type)}`;
    const url = await uploadMedia(path, payload);
    await sendAttachment(url, isVideo ? 'video' : 'image', null, isVideo ? { name: file.name || '' } : null);
  } catch (err) {
    console.warn('hush: media failed', err);
    toast('Could not send that. Try again.');
  }
}

async function sendAttachment(url, type, caption, meta) {
  if (S.activeGroup) {
    const gid = S.activeGroup;
    const res = await db.from('group_messages').insert({
      group_id: gid,
      sender: S.me.id,
      body: caption || null,
      attachment_url: url,
      attachment_type: type,
      attachment_meta: meta || null,
      reply_to: S.replyTo || null
    }).select().single();
    if (res.error) { console.warn('hush: group attach', res.error); toast('Message did not send.'); return; }
    if (!S.groupMessages.some((m) => m.id === res.data.id)) S.groupMessages.push(res.data);
    clearReply();
    renderThread();
    renderChats();
    sendFeedback();
    return;
  }
  const peer = S.activePeer;
  if (!peer || !S.me) return;
  const { data, error } = await db.from('messages').insert({
    sender: S.me.id,
    recipient: peer,
    body: caption || null,
    attachment_url: url,
    attachment_type: type,
    attachment_meta: meta || null,
    reply_to: S.replyTo || null
  }).select().single();
  if (error) { console.warn('hush: attach insert', error); toast('Message did not send.'); return; }
  if (!S.messages.some((m) => m.id === data.id)) S.messages.push(data);
  clearReply();
  renderThread();
  renderChats();
  sendFeedback();
}

async function startRecording() {
  closeSheet();
  if (!navigator.mediaDevices || !window.MediaRecorder) { toast('Voice notes are not supported in this browser.'); return; }
  try {
    recStream = await navigator.mediaDevices.getUserMedia({ audio: true });
  } catch {
    toast('Microphone permission is needed for voice notes.');
    return;
  }
  const mime = MediaRecorder.isTypeSupported('audio/mp4') ? 'audio/mp4'
    : MediaRecorder.isTypeSupported('audio/webm') ? 'audio/webm' : '';
  recorder = mime ? new MediaRecorder(recStream, { mimeType: mime }) : new MediaRecorder(recStream);
  recChunks = [];
  recStart = Date.now();
  recorder.ondataavailable = (e) => { if (e.data && e.data.size) recChunks.push(e.data); };
  recorder.start();
  $('#recbar').hidden = false;
  $('#rec-time').textContent = '0:00';
  clearInterval(recTimer);
  recTimer = setInterval(() => {
    const sec = Math.floor((Date.now() - recStart) / 1000);
    $('#rec-time').textContent = `${Math.floor(sec / 60)}:${String(sec % 60).padStart(2, '0')}`;
  }, 250);
}

function stopRecording(send) {
  if (!recorder) return;
  const dur = Math.max(1, Math.round((Date.now() - recStart) / 1000));
  const rec = recorder;
  recorder = null;
  clearInterval(recTimer);
  $('#recbar').hidden = true;
  const done = async () => {
    if (recStream) { recStream.getTracks().forEach((t) => t.stop()); recStream = null; }
    if (!send) { recChunks = []; return; }
    const type = rec.mimeType || 'audio/webm';
    const blob = new Blob(recChunks, { type });
    recChunks = [];
    if (!blob.size) { toast('Nothing recorded.'); return; }
    toast('Sending voice note\u2026');
    try {
      const path = `${S.me.id}/voice-${Date.now()}.${type.includes('mp4') ? 'm4a' : 'webm'}`;
      const url = await uploadMedia(path, blob);
      await sendAttachment(url, 'audio', null, { duration: dur });
    } catch (err) {
      console.warn('hush: voice failed', err);
      toast('Could not send that voice note.');
    }
  };
  rec.onstop = done;
  try { rec.stop(); } catch { done(); }
}

function quotedHTML(m) {
  if (!m.reply_to) return '';
  const q = S.messages.find((x) => x.id === m.reply_to) || S.groupMessages.find((x) => x.id === m.reply_to);
  if (!q) return '';
  const who = q.sender === S.me.id ? 'You' : (S.activeGroup ? nameOf(S.profiles.get(q.sender) || {}) : '');
  const snippet = q.attachment_type === 'image' ? 'Photo'
    : q.attachment_type === 'video' ? 'Video'
    : q.attachment_type === 'audio' ? 'Voice note'
    : q.attachment_type === 'file' ? 'File'
    : (q.body || '').replace(/\s+/g, ' ').slice(0, 70);
  return `<span class="quoted">${who ? `<span class="quoted-who">${esc(who)}</span>` : ''}<span class="quoted-text">${esc(snippet)}</span></span>`;
}

function mediaHTML(m) {
  if (!m.attachment_url) return '';
  const u = esc(m.attachment_url);
  if (m.attachment_type === 'image') {
    const stick = m.attachment_meta && m.attachment_meta.sticker;
    return `<img class="bubble-img${stick ? ' bubble-sticker' : ''}" src="${u}" alt="" loading="lazy">`;
  }
  if (m.attachment_type === 'video') return `<video class="bubble-video" src="${u}" controls playsinline preload="metadata"></video>`;
  if (m.attachment_type === 'file') {
    const meta = m.attachment_meta || {};
    const nm = esc(meta.name || 'File');
    const sz = esc(fileSize(meta.size));
    return '<a class="bubble-file" href="' + u + '" download="' + nm + '" target="_blank" rel="noopener">'
      + '<span class="bf-ico" aria-hidden="true">\ud83d\udcc4</span>'
      + '<span class="bf-meta"><b>' + nm + '</b><span>' + sz + '</span></span>'
      + '</a>';
  }
  if (m.attachment_type === 'audio') {
    const d = m.attachment_meta && m.attachment_meta.duration;
    return `<span class="voice"><audio class="bubble-audio" src="${u}" controls preload="metadata"></audio>${d ? `<span class="voice-dur">${esc(d)}s</span>` : ''}</span>`;
  }
  return '';
}

async function sendMessage() {
  const input = $('#composer-input');
  const body = input.value.trim();
  if (!body || !S.me) return;
  if (S.editing && !S.activeGroup) { await saveEdit(body); return; }
  if (S.activeGroup) {
    input.value = '';
    autosize(input);
    await sendGroupMessage(body);
    return;
  }
  if (!S.activePeer) return;
  const peer = S.activePeer;
  const replyTo = S.replyTo;
  const dis = disappearSeconds(peer);
  const exp = dis ? new Date(Date.now() + dis * 1000).toISOString() : null;
  const fxMeta = S.effect ? { effect: S.effect } : null;
  const temp = { id: 'tmp-' + Date.now(), sender: S.me.id, recipient: peer, body, created_at: new Date().toISOString(), reply_to: replyTo || null, expires_at: exp, attachment_meta: fxMeta };
  input.value = '';
  autosize(input);
  S.messages.push(temp);
  const node = appendMessage(temp);
  if (replyTo) clearReply();
  renderChats();

  if (!navigator.onLine) {
    queueMessage(temp);
    return;
  }
  let sent = null;
  let error = null;
  try {
    const row = { sender: S.me.id, recipient: peer, body, reply_to: replyTo || null };
    if (exp) row.expires_at = exp;
    if (fxMeta) row.attachment_meta = fxMeta;
    const res = await db.from('messages').insert(row).select().single();
    sent = res.data;
    error = res.error;
  } catch (e) {
    error = e;
  }
  if (error) {
    if (isNetworkError(error)) {
      /* the connection went while he was typing: hold it, do not lose it */
      queueMessage(temp);
      return;
    }
    /* keep the bubble on screen as failed rather than making the message
       vanish, so a tap can try again with the same words */
    S.failed = S.failed || new Map();
    S.failed.set(temp.id, { message: temp, peer, reason: error.message || '' });
    temp.failed = true;
    const at = S.messages.findIndex((m) => m.id === temp.id);
    if (at >= 0) S.messages[at] = temp;
    if (node) {
      node.classList.remove('is-sending');
      node.classList.add('is-failed');
      const label = document.createElement('span');
      label.className = 'fail-tag';
      label.textContent = 'Failed · tap to retry';
      node.appendChild(label);
    }
    toast(/row-level security|policy/i.test(error.message || '') ? 'You can only message friends.' : 'Message did not send. Tap it to try again.');
    return;
  }
  const data = sent;
  if (!data) {
    queueMessage(temp);
    return;
  }
  S.messages = S.messages.filter((m) => m.id !== temp.id);
  if (!S.messages.some((m) => m.id === data.id)) S.messages.push(data);
  if (node) {
    const dup = document.querySelector('#bubble-list [data-mid="' + data.id + '"]');
    if (dup && dup !== node) node.remove(); else { node.dataset.mid = data.id; node.classList.remove('is-sending'); node.classList.add('is-sent'); }
  }
  if (S.effect) { S.effect = null; paintEffectBtn(); }
  sendFeedback();
}

/* A failed bubble carries its own retry: the words never left the screen, so a
   tap re-sends exactly what he wrote. */
async function retryMessage(tempId) {
  const entry = S.failed && S.failed.get(tempId);
  if (!entry || !S.me) return;
  const { message, peer } = entry;
  const node = document.querySelector('#bubble-list [data-mid="' + tempId + '"]');
  if (node) { node.classList.remove('is-failed'); node.classList.add('is-sending'); node.querySelectorAll('.fail-tag').forEach((n) => n.remove()); }
  const row = { sender: S.me.id, recipient: peer, body: message.body, reply_to: message.reply_to || null };
  if (message.expires_at) row.expires_at = message.expires_at;
  if (message.attachment_meta) row.attachment_meta = message.attachment_meta;
  let error = null, data = null;
  try {
    const res = await db.from('messages').insert(row).select().single();
    data = res.data; error = res.error;
  } catch (e) { error = e; }
  if (error || !data) {
    if (node) { node.classList.remove('is-sending'); node.classList.add('is-failed'); }
    toast('Still could not send. Check your connection.');
    return;
  }
  S.failed.delete(tempId);
  S.messages = S.messages.filter((m) => m.id !== tempId);
  if (!S.messages.some((m) => m.id === data.id)) S.messages.push(data);
  if (node) { node.dataset.mid = data.id; node.classList.remove('is-sending', 'is-failed'); }
  renderChats();
  sendFeedback();
}

document.addEventListener('click', (ev) => {
  const bubble = ev.target.closest && ev.target.closest('.bubble.is-failed');
  if (!bubble) return;
  const id = bubble.getAttribute('data-mid');
  if (id) { ev.preventDefault(); ev.stopPropagation(); retryMessage(id); }
}, true);

/* the send button confirms: press, tick draws in through a blur, one pulse */
function sendFeedback() {
  const b = document.getElementById('send-btn');
  if (!b) return;
  b.classList.remove('is-ok');
  void b.offsetWidth;
  b.classList.add('is-ok');
  clearTimeout(b._okTimer);
  b._okTimer = setTimeout(() => b.classList.remove('is-ok'), 620);
}

function iconSwap(el) {
  if (!el) return;
  el.classList.remove('is-swap');
  void el.offsetWidth;
  el.classList.add('is-swap');
  clearTimeout(el._swapTimer);
  el._swapTimer = setTimeout(() => el.classList.remove('is-swap'), 280);
}

/* ---------------- in-app message banner ---------------- */
let notifTimer = null;
function showMessageBanner(m) {
  if (!m || !S.me) return;
  const from = m.sender === S.me.id ? m.recipient : m.sender;
  const p = S.profiles.get(from) || { id: from, username: 'someone' };
  let el = document.getElementById('msg-banner');
  if (!el) {
    el = document.createElement('button');
    el.id = 'msg-banner';
    el.className = 'msg-banner';
    el.hidden = true;
    el.addEventListener('click', () => {
      const uid = el.dataset.from;
      const gid = el.dataset.group;
      el.hidden = true;
      if (gid) openGroup(gid); else if (uid) openThread(uid);
    });
    document.body.appendChild(el);
  }
  const preview = m.attachment_type === 'image' ? '📷 Photo'
    : m.attachment_type === 'video' ? '🎥 Video'
    : m.attachment_type === 'audio' ? '🎤 Voice note'
    : (m.body || '').replace(/\s+/g, ' ').slice(0, 70);
  el.dataset.from = from;
  el.innerHTML = `${avatarHTML(p, 'av-34')}<span class="mb-main"><b>${esc(nameOf(p))}</b><i>${esc(preview)}</i></span>`;
  el.hidden = false;
  clearTimeout(notifTimer);
  notifTimer = setTimeout(() => { if (el) el.hidden = true; }, 5000);
}

/* ---------------- realtime ---------------- */
function subscribe() {
  if (S.channel) { try { db.removeChannel(S.channel); } catch {} }
  S.channel = db.channel('hush-live')
    .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'messages' }, (payload) => {
      const m = payload.new;
      if (!m || !S.me) return;
      if (m.sender !== S.me.id && m.recipient !== S.me.id) return;
      const isNew = !S.messages.some((x) => x.id === m.id);
      if (isNew) S.messages.push(m);
      if (isNew && m.sender !== S.me.id && !isMuted(m.sender) && (S.activePeer !== m.sender || $('#thread').hidden)) {
        showMessageBanner(m);
      }
      if (S.activePeer && (m.sender === S.activePeer || m.recipient === S.activePeer)) {
        if (m.sender === S.activePeer) { markSeen(S.activePeer); hidePeerTyping(); }
        if (isNew) {
          const list = $('#bubble-list');
          const tmp = m.sender === S.me.id && list
            ? [...list.querySelectorAll('[data-mid^="tmp-"]')].find((n) => ((n.querySelector('.bubble-text') || {}).textContent || '') === (m.body || ''))
            : null;
          if (tmp) {
            tmp.dataset.mid = m.id;
            const tmpStrip = tmp.querySelector('[data-rx]');
            if (tmpStrip) tmpStrip.setAttribute('data-rx', m.id);
            applyReactionChips();
            S.messages = S.messages.filter((x) => !String(x.id).startsWith('tmp-'));
          } else appendMessage(m);
        }
      }
      renderChats();
    })
    .on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'messages' }, (payload) => {
      const m = payload.new;
      if (!m || !S.me) return;
      const row = S.messages.find((x) => x.id === m.id);
      if (row) Object.assign(row, m);
      if (!S.activeGroup && S.activePeer && (m.sender === S.activePeer || m.recipient === S.activePeer) && !$('#thread').hidden && (m.deleted_at || m.edited_at)) {
        renderThread();
      }
      if (m.sender === S.me.id && S.activePeer === m.recipient && !$('#thread').hidden) updateSeenTag();
    })
    .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'group_messages' }, (payload) => {
      const m = payload.new;
      if (!m || !S.me) return;
      if (!(S.groupMembers.get(m.group_id) || new Set()).has(S.me.id)) return;
      const isNew = !S.groupMessages.some((x) => x.id === m.id);
      if (isNew) S.groupMessages.push(m);
      const open = S.activeGroup === m.group_id && !$('#thread').hidden;
      if (isNew) bumpChannelCount(m.group_id, m.channel_id);
      if (open && S.activeChannelId && m.channel_id && m.channel_id !== S.activeChannelId) {
        if (m.sender !== S.me.id) showGroupBanner(m);
        renderChats();
        return;
      }
      if (open) {
        if (m.sender !== S.me.id) markGroupSeen(m.group_id);
        if (isNew) {
          const list = $('#bubble-list');
          const tmp = m.sender === S.me.id && list
            ? [...list.querySelectorAll('[data-mid^="tmp-"]')].find((n) => ((n.querySelector('.bubble-text') || {}).textContent || '') === (m.body || ''))
            : null;
          if (tmp) {
            tmp.dataset.mid = m.id;
            const tmpStrip = tmp.querySelector('[data-rx]');
            if (tmpStrip) tmpStrip.setAttribute('data-rx', m.id);
            applyReactionChips();
            S.groupMessages = S.groupMessages.filter((x) => !String(x.id).startsWith('tmp-'));
          } else appendMessage(m);
        }
      } else if (isNew && m.sender !== S.me.id) {
        showGroupBanner(m);
      }
      renderChats();
    })
    .on('postgres_changes', { event: '*', schema: 'public', table: 'typing' }, (payload) => {
      const row = payload.new || payload.old;
      if (!row || !S.me) return;
      if (row.peer_id !== S.me.id) return;
      if (row.user_id === S.activePeer) showPeerTyping();
    })
    .on('postgres_changes', { event: '*', schema: 'public', table: 'message_reactions' }, (payload) => {
      const row = payload.new || payload.old;
      if (!row || !row.message_id || !S.me) return;
      const map = rxMap(row.message_id);
      if (payload.eventType === 'DELETE') map.delete(row.user_id);
      else map.set(row.user_id, row.emoji);
      applyReactionChips();
    })
    .on('postgres_changes', { event: '*', schema: 'public', table: 'friendships' }, () => {
      loadFriendships().then(() => { renderFriends(); renderChats(); }).catch(() => {});
    })
    .subscribe();
}

/* ---------------- friends ---------------- */
let searchTimer;
function onSearchInput() {
  const q = normalizeUsername($('#friend-search').value);
  clearTimeout(searchTimer);
  if (q.length < 2) { $('#search-block').hidden = true; return; }
  searchTimer = setTimeout(() => runSearch(q), 280);
}

async function runSearch(q) {
  const { data, error } = await db.from('profiles')
    .select('*')
    .ilike('username', `%${q.replace(/[%_]/g, '')}%`)
    .neq('id', S.me.id)
    .limit(20);
  if (error) { toast('Search failed. Try again.'); return; }
  const people = data || [];
  people.forEach((p) => S.profiles.set(p.id, p));

  const uid = S.me.id;
  const rel = new Map();
  S.friendships.forEach((f) => {
    const other = f.requester === uid ? f.addressee : f.requester;
    rel.set(other, f);
  });

  $('#search-block').hidden = false;
  $('#search-empty').hidden = people.length > 0;
  $('#search-list').innerHTML = people.map((p) => {
    const f = rel.get(p.id);
    let action = `<button class="mini is-on" data-add="${esc(p.id)}">Add</button>`;
    if (f && f.status === 'accepted') action = `<span class="mini is-muted">Friend</span>`;
    else if (f && f.status === 'pending') action = `<span class="mini is-muted">${f.requester === uid ? 'Sent' : 'They asked you'}</span>`;
    return `<li class="row">
      ${avatarHTML(p, 'av-46', true)}
      <span class="row-main">
        <span class="row-name">${esc(nameOf(p))}</span>
        <span class="row-sub">@${esc(p.username)}</span>
      </span>
      <span class="row-actions">${action}</span>
    </li>`;
  }).join('');
}

async function addFriend(id) {
  const { error } = await db.from('friendships').insert({ requester: S.me.id, addressee: id });
  if (error && !/duplicate|unique/i.test(error.message || '')) { toast('Could not send that request.'); return; }
  toast('Request sent');
  await loadFriendships();
  renderFriends();
  runSearch(normalizeUsername($('#friend-search').value));
}

async function blockUser(uid) {
  if (!uid || !S.me) return;
  const { error } = await db.from('blocks').insert({ blocker: S.me.id, blocked: uid });
  if (error && !/duplicate|unique/i.test(error.message || '')) { toast('Could not block them.'); return; }
  if (S.activePeer === uid) closeThread();
  await loadBlocks();
  renderAll();
  toast('Blocked');
}

async function unblockUser(uid) {
  const { error } = await db.from('blocks').delete().eq('blocker', S.me.id).eq('blocked', uid);
  if (error) { toast('Could not unblock them.'); return; }
  await loadBlocks();
  renderAll();
  toast('Unblocked');
}

async function removeFriend(fid, btn) {
  if (btn && btn.dataset.armed !== '1') {
    btn.dataset.armed = '1';
    const label = btn.textContent;
    btn.textContent = 'Tap again';
    setTimeout(() => { if (btn.isConnected) { btn.dataset.armed = ''; btn.textContent = label; } }, 4000);
    return;
  }
  const row = S.friendships.find((f) => f.id === fid);
  const other = row ? otherId(row) : null;
  const { error } = await db.from('friendships').delete().eq('id', fid);
  if (error) { toast('Could not remove them.'); return; }
  if (other && S.activePeer === other) closeThread();
  await loadFriendships();
  renderAll();
  toast('Removed');
}

async function acceptRequest(fid) {
  const { error } = await db.from('friendships').update({ status: 'accepted', responded_at: new Date().toISOString() }).eq('id', fid);
  if (error) { toast('Could not accept.'); return; }
  await loadFriendships();
  renderAll();
  toast('You are friends now');
}
async function removeFriendship(fid, msg) {
  const { error } = await db.from('friendships').delete().eq('id', fid);
  if (error) { toast('Could not do that.'); return; }
  await loadFriendships();
  renderAll();
  if (msg) toast(msg);
}

/* ---------------- profile editor ---------------- */
function openEditor() {
  S.draft = {
    display_name: S.me.display_name || '',
    username: S.me.username || '',
    bio: S.me.bio || '',
    pronouns: S.me.pronouns || '',
    link: S.me.link || '',
    accent: S.me.accent || '#ffb86b',
    avatar_emoji: S.me.avatar_emoji || '🙂',
    avatar_url: S.me.avatar_url || '',
    banner_url: S.me.banner_url || '',
    ring: S.me.ring || 'none',
    banner_style: S.me.banner_style || 'aurora'
  };
  $('#edit-display').value = S.draft.display_name;
  $('#edit-username').value = S.draft.username;
  $('#edit-bio').value = S.draft.bio;
  $('#edit-pronouns').value = S.draft.pronouns;
  $('#edit-link').value = S.draft.link;
  $('#accent-input').value = /^#[0-9a-f]{6}$/i.test(S.draft.accent) ? S.draft.accent : '#ffb86b';
  $('#bio-count').textContent = String(S.draft.bio.length);
  renderEditorPicks();
  renderEditorPreview();
  editorError('');
  $('#editor').hidden = false;
}

function renderEditorPicks() {
  $('#emoji-row').innerHTML = EMOJIS.map((e) =>
    `<button class="emoji-pick ${(!S.draft.avatar_url && S.draft.avatar_emoji === e) ? 'is-on' : ''}" data-emoji="${esc(e)}">${esc(e)}</button>`
  ).join('');
  $('#swatch-row').innerHTML = SWATCHES.map((c) =>
    `<button class="swatch ${S.draft.accent.toLowerCase() === c.toLowerCase() ? 'is-on' : ''}" style="background:${esc(c)}" data-swatch="${esc(c)}" aria-label="${esc(c)}"></button>`
  ).join('');
  const ringRow = $('#ring-row');
  if (ringRow) ringRow.innerHTML = RINGS.map(([k, label]) =>
    `<button class="ring-pick ${(S.draft.ring || 'none') === k ? 'is-on' : ''}" data-ring="${k}">
       <span class="av av-34 ring-${k}" style="--accent:${esc(S.draft.accent || '#ffb86b')}">${esc(S.draft.avatar_emoji || '🙂')}</span>
       <span>${label}</span>
     </button>`).join('');
  const bannerRow = $('#banner-row');
  if (bannerRow) bannerRow.innerHTML = BANNERS.map((k) =>
    `<button class="banner-pick ${(S.draft.banner_style || 'aurora') === k ? 'is-on' : ''}" data-banner="${k}" aria-label="${k}"><span class="banner-swatch style-${k}"></span></button>`
  ).join('');
}

function renderEditorPreview() {
  const p = { ...S.me, ...S.draft };
  $('#editor-preview').innerHTML = profileCardHTML(p);
}

function editorError(msg) {
  const box = $('#editor-error');
  if (!msg) { box.hidden = true; box.textContent = ''; return; }
  box.textContent = msg; box.hidden = false;
}

function pickFile(kind) {
  S.pickKind = kind;
  const input = $('#file-input');
  input.value = '';
  input.click();
}

async function compressImage(file, maxSide) {
  const url = URL.createObjectURL(file);
  try {
    const img = await new Promise((res, rej) => {
      const i = new Image();
      i.onload = () => res(i);
      i.onerror = () => rej(new Error('image decode failed'));
      i.src = url;
    });
    const scale = Math.min(1, maxSide / Math.max(img.width, img.height));
    const w = Math.max(1, Math.round(img.width * scale));
    const h = Math.max(1, Math.round(img.height * scale));
    const canvas = document.createElement('canvas');
    canvas.width = w; canvas.height = h;
    const ctx = canvas.getContext('2d');
    if (!ctx) throw new Error('no canvas context');
    ctx.drawImage(img, 0, 0, w, h);
    const blob = await new Promise((res) => canvas.toBlob(res, 'image/jpeg', 0.86));
    if (!blob) throw new Error('canvas encode failed');
    return blob;
  } finally {
    URL.revokeObjectURL(url);
  }
}

async function uploadMedia(path, blob) {
  const { data: { session } } = await db.auth.getSession();
  if (!session || !session.access_token) throw new Error('not signed in');
  const url = `${SUPABASE_URL}/storage/v1/object/media/${path}`;
  const bytes = new Uint8Array(await blob.arrayBuffer());
  const res = await fetch(url, {
    method: 'POST',
    headers: {
      authorization: 'Bearer ' + session.access_token,
      apikey: SUPABASE_KEY,
      'content-type': blob.type || 'image/jpeg',
      'x-upsert': 'true'
    },
    body: bytes
  });
  if (!res.ok) {
    const detail = (await res.text().catch(() => '')) || ('HTTP ' + res.status);
    throw new Error(detail.slice(0, 140));
  }
  return `${SUPABASE_URL}/storage/v1/object/public/media/${path}`;
}

async function handleFile(file) {
  const kind = S.pickKind;
  if (!file || !kind) return;
  S.pickKind = null;
  if (file.type && !/^image\//.test(file.type)) { toast('Pick an image.'); return; }
  toast(kind === 'avatar' ? 'Uploading picture\u2026' : 'Uploading banner\u2026');
  let bytes;
  try {
    bytes = new Uint8Array(await file.arrayBuffer());
  } catch (err) {
    console.warn('hush: read failed', err);
    toast('Could not read that image.');
    return;
  }
  const memBlob = new Blob([bytes], { type: file.type || 'image/jpeg' });
  let payload = memBlob;
  try {
    payload = await compressImage(memBlob, kind === 'avatar' ? 512 : 1600);
  } catch (err) {
    console.warn('hush: compression skipped', err && err.message);
    payload = memBlob;
  }
  if (payload.size > 4.5 * 1024 * 1024) { toast('That image is too big. Try a smaller one.'); return; }
  const ext = (payload.type || file.type || 'image/jpeg').includes('png') ? 'png' : 'jpg';
  const path = `${S.me.id}/${kind}-${Date.now()}.${ext}`;
  try {
    const publicUrl = await uploadMedia(path, payload);
    if (kind === 'avatar') S.draft.avatar_url = publicUrl;
    else S.draft.banner_url = publicUrl;
    renderEditorPicks();
    renderEditorPreview();
    toast('Uploaded');
  } catch (err) {
    console.warn('hush: upload threw', err);
    toast('Upload failed: ' + ((err && err.message) || 'unknown'));
  }
}

async function saveEditor() {
  if (S.uploading) return;
  const draft = {
    display_name: $('#edit-display').value.trim().slice(0, 32),
    username: normalizeUsername($('#edit-username').value),
    bio: $('#edit-bio').value.trim().slice(0, 190),
    pronouns: $('#edit-pronouns').value.trim().slice(0, 24),
    link: $('#edit-link').value.trim().slice(0, 120),
    accent: S.draft.accent,
    avatar_emoji: S.draft.avatar_emoji,
    avatar_url: S.draft.avatar_url || null,
    banner_url: S.draft.banner_url || null,
    ring: S.draft.ring || 'none',
    banner_style: S.draft.banner_style || 'aurora'
  };
  editorError('');
  if (!USERNAME_RE.test(draft.username)) { editorError('Usernames are 3-20 characters: lowercase letters, numbers, dots or underscores.'); return; }
  if (!draft.display_name) draft.display_name = draft.username;

  const saveBtns = [$('#editor-save'), $('#editor-save-2')];
  saveBtns.forEach((b) => { b.disabled = true; });
  try {
    if (draft.username !== S.me.username) {
      const free = await usernameAvailable(draft.username);
      if (!free) { editorError('That username is taken. Try another.'); return; }
    }
    const { data, error } = await db.from('profiles')
      .update({ ...draft, updated_at: new Date().toISOString() })
      .eq('id', S.me.id)
      .select()
      .single();
    if (error) {
      editorError(/duplicate|unique/i.test(error.message || '') ? 'That username is taken. Try another.' : 'Could not save. Try again.');
      return;
    }
    S.me = data;
    S.profiles.set(data.id, data);
    $('#editor').hidden = true;
    renderAll();
    if (S.activePeer) renderThread();
    toast('Profile saved');
  } finally {
    saveBtns.forEach((b) => { b.disabled = false; });
  }
}

/* ---------------- peek ---------------- */
function openPeek(id) {
  const p = S.profiles.get(id);
  if (!p) return;
  const isFriend = friendIds().has(id);
  const extra = isFriend
    ? `<button class="btn btn-primary btn-block" style="margin-top:18px" data-open-thread="${esc(id)}">Message</button>
       <button class="btn btn-ghost btn-block" style="margin-top:8px" data-nickname="${esc(id)}">Set nickname</button>
       <button class="btn btn-ghost btn-block" style="margin-top:8px" data-chatbg="${esc(id)}">Chat background</button>`
    : '';
  $('#peek-body').innerHTML = profileCardHTML(p, { extra });
  $('#peek').hidden = false;
}

/* ---------------- tabs ---------------- */
function setTab(tab) {
  $$('.tab').forEach((t) => t.classList.toggle('is-on', t.dataset.tab === tab));
  ['chats', 'friends', 'videos', 'profile'].forEach((v) => { const el = $('#view-' + v); if (el) el.hidden = v !== tab; });
  if (tab === 'friends') { loadFriendships().then(renderFriends).catch(() => {}); }
  if (tab === 'profile') { renderProfile(); loadMyVideos().then(renderPostedVideos).catch(() => {}); }
  if (tab === 'videos') loadVideos().then(renderVideos).catch(() => {});
  else pauseFeedVideos();
}

/* ---------------- composer sizing ---------------- */
function autosize(el) {
  el.style.height = 'auto';
  el.style.height = Math.min(132, el.scrollHeight) + 'px';
}

/* ---------------- calling (WebRTC over Supabase broadcast) ---------------- */
/* Relay credentials are issued by the backend now: the turn-credentials
   function checks the signed-in account and hands back a credential of its own
   that expires an hour later, so no relay password lives in this file. TLS on
   443 stays first in the list: Egyptian networks commonly allow only outbound
   443 and drop UDP. */
const OLD_ICE_SERVERS = [
  /* The single shared credential every install used until Dec 2026. Kept as a
     fallback only while it is still valid (it expires 2027-01-13); delete this
     block and the fallback in iceServers() when it is revoked. */
  { urls: ['turns:eu-central.turnix.io:443?transport=tcp'], username: 'a02be1ae-3aac-4d64-9c26-3853178196aa', credential: '39bb63a8d144cf2f2da59f611dcc35d2' },
  { urls: ['turn:eu-central.turnix.io:3478?transport=tcp'], username: 'a02be1ae-3aac-4d64-9c26-3853178196aa', credential: '39bb63a8d144cf2f2da59f611dcc35d2' },
  { urls: ['turn:eu-central.turnix.io:3478?transport=udp'], username: 'a02be1ae-3aac-4d64-9c26-3853178196aa', credential: '39bb63a8d144cf2f2da59f611dcc35d2' },
  { urls: ['stun:stun.turnix.io:3478'] },
  { urls: 'stun:stun.l.google.com:19302' },
];
let iceCache = { servers: null, at: 0 };
/* One fetch per call, reused for the peer connections inside it. */
async function iceServers() {
  if (iceCache.servers && Date.now() - iceCache.at < 15 * 60 * 1000) return iceCache.servers;
  try {
    const { data: { session } } = await db.auth.getSession();
    if (!session || !session.access_token) throw new Error('no session');
    const res = await fetch(SUPABASE_URL + '/functions/v1/turn-credentials', {
      method: 'POST',
      headers: { 'content-type': 'application/json', apikey: SUPABASE_KEY, authorization: 'Bearer ' + session.access_token },
      body: '{}',
    });
    if (!res.ok) throw new Error('turn credentials ' + res.status);
    const body = await res.json();
    if (!Array.isArray(body.iceServers) || !body.iceServers.length) throw new Error('turn credentials empty');
    iceCache = { servers: body.iceServers, at: Date.now() };
    return body.iceServers;
  } catch (err) {
    console.log('hush turn: backend unavailable, using the old relay credential', err && err.message);
    return OLD_ICE_SERVERS;
  }
}
let ringCtx = null, ringTimer = null;
function ensureAudio() {
  if (ringCtx) { if (ringCtx.state === 'suspended') ringCtx.resume().catch(() => {}); return ringCtx; }
  try { ringCtx = new (window.AudioContext || window.webkitAudioContext)(); } catch { ringCtx = null; }
  return ringCtx;
}
function ringBeep() {
  const ctx = ensureAudio();
  if (!ctx) return;
  const t0 = ctx.currentTime;
  [[0, 880], [0.2, 660]].forEach(([off, freq]) => {
    const o = ctx.createOscillator(), g = ctx.createGain();
    o.type = 'sine'; o.frequency.value = freq;
    g.gain.setValueAtTime(0.0001, t0 + off);
    g.gain.exponentialRampToValueAtTime(0.2, t0 + off + 0.02);
    g.gain.exponentialRampToValueAtTime(0.0001, t0 + off + 0.17);
    o.connect(g).connect(ctx.destination);
    o.start(t0 + off); o.stop(t0 + off + 0.18);
  });
}
function startRing() {
  ensureAudio();
  if (ringTimer) clearInterval(ringTimer);
  ringBeep();
  ringTimer = setInterval(ringBeep, 1900);
  if (navigator.vibrate) { try { navigator.vibrate([320, 180, 320, 700]); } catch {} }
}
function stopRing() {
  if (ringTimer) { clearInterval(ringTimer); ringTimer = null; }
  if (navigator.vibrate) { try { navigator.vibrate(0); } catch {} }
}

const Call = { id: null, accepted: false, relayOnly: false, cands: null, timer: null, role: null, kind: 'audio', peer: null, ch: null, chReady: false, pc: null, local: null, remoteDesc: false, iceQ: [], live: false, connected: false, remoteCands: 0, makingOffer: false, path: null, reconnect: null, answeredAt: 0, pendingAnswer: null };

/* One place decides what a peer's "end" means.

   A callee that answers and then immediately broadcasts end is tearing down its
   own ringing screen, not hanging up - a phone answering through its own UI did
   exactly that, and the caller obeyed it and dropped the call before a single
   packet went through. So an end that lands within a few seconds of the answer,
   while the connection is still being built, is logged and ignored: ICE decides
   from there, and either the connection completes or the twelve second timeout
   and a failed state end the call properly. Every end is logged with who sent
   it and how long after the answer, so the next real test says which side
   closed the call. */
function onPeerEnd(payload) {
  const from = (payload && payload.from) || '?';
  const since = Call.answeredAt ? Date.now() - Call.answeredAt : null;
  const connecting = !!(Call.pc && Call.pc.connectionState !== 'connected');
  console.log('hush call: peer end from', from, 'why', (payload && payload.why) || '?', 'ms after answer', since);
  if (payload && payload.why === 'failed' && !Call.answeredAt) {
    toast('Their microphone is not available.');
    endCall(false, 'failed');
    return;
  }
  if (Call.role === 'caller' && connecting && since !== null && since < 8000) {
    console.log('hush call: ignored an end sent right after the answer, letting ICE finish');
    return;
  }
  endCall(false, 'ended');
}

function ensureCallButtons() {
  const bar = document.querySelector('.thread-actions') || document.querySelector('#thread header');
  if (!bar || document.getElementById('call-audio')) return;
  const wrap = document.createElement('span');
  wrap.className = 'thread-calls';
  wrap.innerHTML = `<button class="icon-btn" id="call-audio" aria-label="Voice call"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6.6 3.5c.7 0 1.3.4 1.6 1l1 2.1c.3.7.1 1.5-.5 2l-.9.7c.9 1.9 2.4 3.4 4.3 4.3l.7-.9c.5-.6 1.3-.8 2-.5l2.1 1c.6.3 1 .9 1 1.6v2c0 1-.8 1.8-1.8 1.7C9.7 18.7 5.3 14.3 4.9 6.3c0-1 .8-1.8 1.7-1.8z"/></svg></button>
    <button class="icon-btn" id="call-video" aria-label="Video call"><svg viewBox="0 0 24 24" aria-hidden="true"><rect x="3" y="6" width="12" height="12" rx="3"/><path d="M15 11.2l4.4-2.6c.6-.4 1.6 0 1.6.8v5.2c0 .8-1 1.2-1.6.8L15 12.8z"/></svg></button>`;
  bar.appendChild(wrap);
  document.getElementById('call-audio').onclick = () => startCall('audio');
  document.getElementById('call-video').onclick = () => startCall('video');
}

/* A group call is a different button from the one-to-one call: it starts a
   call on the group rather than ringing one person. */
function ensureGroupCallButtons() {
  const bar = document.querySelector('.thread-actions') || document.querySelector('#thread header');
  if (!bar || document.getElementById('gcall-audio')) return;
  const wrap = document.createElement('span');
  wrap.className = 'thread-calls thread-gcalls';
  wrap.style.display = 'none';
  wrap.innerHTML = `<button class="icon-btn" id="gcall-audio" aria-label="Group voice call"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6.6 3.5c.7 0 1.3.4 1.6 1l1 2.1c.3.7.1 1.5-.5 2l-.9.7c.9 1.9 2.4 3.4 4.3 4.3l.7-.9c.5-.6 1.3-.8 2-.5l2.1 1c.6.3 1 .9 1 1.6v2c0 1-.8 1.8-1.8 1.7C9.7 18.7 5.3 14.3 4.9 6.3c0-1 .8-1.8 1.7-1.8z"/></svg></button>
    <button class="icon-btn" id="gcall-video" aria-label="Group video call"><svg viewBox="0 0 24 24" aria-hidden="true"><rect x="3" y="6" width="12" height="12" rx="3"/><path d="M15 11.2l4.4-2.6c.6-.4 1.6 0 1.6.8v5.2c0 .8-1 1.2-1.6.8L15 12.8z"/></svg></button>`;
  bar.appendChild(wrap);
  document.getElementById('gcall-audio').onclick = () => startGroupCall('audio');
  document.getElementById('gcall-video').onclick = () => startGroupCall('video');
}

function callOverlay() {
  let el = document.getElementById('call-overlay');
  if (el) return el;
  el = document.createElement('div');
  el.id = 'call-overlay';
  el.className = 'call-overlay';
  el.hidden = true;
  el.innerHTML = `
    <video id="call-remote" class="call-remote" autoplay playsinline></video>
    <audio id="call-audio-el" autoplay playsinline></audio>
    <video id="call-local" class="call-local" autoplay playsinline muted></video>
    <div class="call-head">
      <span class="call-avatar" id="call-av">🙂</span>
      <span class="call-meta"><b id="call-who">Call</b><i id="call-state">Connecting…</i><i class="call-ice" id="call-ice"></i></span>
    </div>
    <div class="call-incoming" id="call-incoming" hidden>
      <button class="call-round is-end" id="call-decline" aria-label="Decline">✕</button>
      <button class="call-round is-accept" id="call-accept" aria-label="Accept">✓</button>
    </div>
    <button class="call-sound" id="call-sound" hidden>Tap for sound</button>
    <button class="call-sound" id="call-retry" hidden>Retry through relay</button>
    <div class="call-bar" id="call-bar">
      <button class="call-round" id="call-mute" aria-label="Mute">🎙</button>
      <button class="call-round" id="call-cam" aria-label="Camera">📷</button>
      <button class="call-round" id="call-flip" aria-label="Flip camera" hidden>🔄</button>
      <button class="call-round" id="call-screen" aria-label="Share screen" hidden>🖥</button>
      <button class="call-round" id="call-min" aria-label="Minimise call">▾</button>
      <button class="call-round is-end" id="call-end" aria-label="Hang up">✕</button>
    </div>`;
  document.body.appendChild(el);
  el.querySelector('#call-end').onclick = () => endCall(true, 'ended');
  el.querySelector('#call-decline').onclick = () => endCall(true, 'declined');
  el.querySelector('#call-accept').onclick = () => acceptCall();
  el.querySelector('#call-sound').onclick = () => { unlockRemoteAudio(); };
  el.querySelector('#call-retry').onclick = () => { retryCall(); };
  el.querySelector('#call-mute').onclick = toggleMute;
  el.querySelector('#call-min').onclick = (e) => { e.stopPropagation(); toggleMiniCall(true); };
  el.addEventListener('pointerdown', () => { const rv = document.getElementById('call-remote'); if (rv) rv.play().catch(() => {}); });
  el.addEventListener('pointerdown', startMiniDrag);
  el.querySelector('#call-flip').onclick = flipCamera;
  const scrBtn = el.querySelector('#call-screen');
  if (scrBtn) {
    scrBtn.hidden = !(navigator.mediaDevices && navigator.mediaDevices.getDisplayMedia);
    scrBtn.onclick = shareScreen;
  }
  el.querySelector('#call-cam').onclick = () => {
    const hasVideo = Call.local && Call.local.getVideoTracks().length > 0;
    if (!hasVideo) addCamera(); else toggleCam();
  };
  return el;
}

async function shareScreen() {
  if (!navigator.mediaDevices || !navigator.mediaDevices.getDisplayMedia) { toast('Screen sharing is not supported on this device.'); return; }
  if (Call.sharing) { stopScreenShare(); return; }
  let s;
  try { s = await navigator.mediaDevices.getDisplayMedia({ video: true }); } catch (e) { return; }
  const track = s.getVideoTracks()[0];
  if (!track) return;
  Call.sharing = s;
  const sender = Call.pc ? Call.pc.getSenders().find((x) => x.track && x.track.kind === 'video') : null;
  try {
    if (sender) await sender.replaceTrack(track);
    else if (Call.pc) Call.pc.addTrack(track, s);
  } catch (e) { toast('Could not start screen sharing.'); return; }
  const lv = document.getElementById('call-local');
  if (lv) { lv.srcObject = s; lv.classList.add('is-screen'); }
  track.addEventListener('ended', () => stopScreenShare());
  const btn = document.getElementById('call-screen');
  if (btn) btn.classList.add('is-on');
  toast('Sharing your screen');
}

function stopScreenShare() {
  const s = Call.sharing;
  Call.sharing = null;
  if (s) s.getTracks().forEach((t) => { try { t.stop(); } catch (e) {} });
  const camTrack = Call.local ? Call.local.getVideoTracks()[0] : null;
  const sender = Call.pc ? Call.pc.getSenders().find((x) => x.track && x.track.kind === 'video') : null;
  if (sender && camTrack) sender.replaceTrack(camTrack).catch(() => {});
  const lv = document.getElementById('call-local');
  if (lv && Call.local) { lv.srcObject = Call.local; lv.classList.remove('is-screen'); }
  const btn = document.getElementById('call-screen');
  if (btn) btn.classList.remove('is-on');
}

function toggleMiniCall(mini) {
  const ov = document.getElementById('call-overlay');
  if (!ov || ov.hidden) return;
  ov.classList.toggle('is-mini', !!mini);
  if (!mini) { ov.style.left = ''; ov.style.top = ''; ov.style.right = ''; ov.style.bottom = ''; }
}

let miniDrag = null;
function startMiniDrag(e) {
  const ov = document.getElementById('call-overlay');
  if (!ov || !ov.classList.contains('is-mini')) return;
  if (e.target.closest('button')) return;
  const r = ov.getBoundingClientRect();
  miniDrag = { x: e.clientX, y: e.clientY, left: r.left, top: r.top, moved: false, id: e.pointerId };
  ov.style.right = 'auto'; ov.style.bottom = 'auto';
  ov.style.left = r.left + 'px'; ov.style.top = r.top + 'px';
  try { ov.setPointerCapture(e.pointerId); } catch {}
  ov.addEventListener('pointermove', moveMiniDrag);
  ov.addEventListener('pointerup', endMiniDrag);
  ov.addEventListener('pointercancel', endMiniDrag);
}
function moveMiniDrag(e) {
  if (!miniDrag) return;
  const ov = document.getElementById('call-overlay');
  const dx = e.clientX - miniDrag.x, dy = e.clientY - miniDrag.y;
  if (Math.abs(dx) > 5 || Math.abs(dy) > 5) miniDrag.moved = true;
  const maxL = window.innerWidth - 120, maxT = window.innerHeight - 160;
  ov.style.left = Math.max(6, Math.min(maxL, miniDrag.left + dx)) + 'px';
  ov.style.top = Math.max(6, Math.min(maxT, miniDrag.top + dy)) + 'px';
}
function endMiniDrag() {
  const ov = document.getElementById('call-overlay');
  if (ov) {
    ov.removeEventListener('pointermove', moveMiniDrag);
    ov.removeEventListener('pointerup', endMiniDrag);
    ov.removeEventListener('pointercancel', endMiniDrag);
  }
  const wasTap = miniDrag && !miniDrag.moved;
  miniDrag = null;
  if (wasTap) toggleMiniCall(false);
}

function setCallState(t) { const el = document.getElementById('call-state'); if (el) el.textContent = t; }
function setCallIce(t) { const el = document.getElementById('call-ice'); if (el) el.textContent = t; }

function candSummary() {
  const c = Call.cands || {};
  const bits = [];
  if (c.relay) bits.push('relay ' + c.relay);
  if (c.srflx) bits.push('public ' + c.srflx);
  if (c.host) bits.push('local ' + c.host);
  return bits.length ? bits.join(' · ') : 'no routes found';
}

/* Shows what each side actually gathered and whether anything arrived from
   the other peer. "no routes found" plus "from them: 0" is a firewall, not a
   slow connection, and it used to look identical to a hang. */
function updateIceLine(state) {
  const el = document.getElementById('call-ice');
  if (!el) return;
  if (state === 'connected' || state === 'completed') return;
  el.textContent = 'network: ' + (state || 'checking') + ' · ' + candSummary() + ' · from them: ' + (Call.remoteCands || 0);
}

/* Which pair won: direct, or relayed through TURN. Relay means both sides are
   behind a firewall and every byte is going through Nuremberg. */
async function noteSelectedPath(pc) {
  try {
    const stats = await pc.getStats();
    let local = null, remote = null;
    stats.forEach((r) => {
      if (r.type === 'candidate-pair' && r.state === 'succeeded' && (r.nominated || r.selected)) {
        local = stats.get(r.localCandidateId);
        remote = stats.get(r.remoteCandidateId);
      }
    });
    if (!local) return;
    Call.path = (local.candidateType || '?') + '→' + (remote && remote.candidateType ? remote.candidateType : '?');
    setCallIce('on ' + Call.path);
    console.log('hush path', Call.path);
  } catch (e) {}
}

/* Keeps the encoder inside a mobile uplink. Without this the browser sends
   whatever the camera gives it, the bandwidth estimate collapses, and the
   picture stutters instead of scaling down. */
async function capSenders(pc) {
  if (!pc) return;
  const caps = { audio: { maxBitrate: 64000 }, video: { maxBitrate: 700000, maxFramerate: 24 } };
  const senders = pc.getSenders();
  for (let i = 0; i < senders.length; i++) {
    const sender = senders[i];
    const kind = sender.track && sender.track.kind;
    const cap = caps[kind];
    if (!cap) continue;
    try {
      const params = sender.getParameters();
      if (!params.encodings || !params.encodings.length) params.encodings = [{}];
      Object.assign(params.encodings[0], cap);
      if (kind === 'video') params.degradationPreference = 'maintain-framerate';
      await sender.setParameters(params);
    } catch (e) { console.log('hush cap', kind, e && e.message); }
  }
}

/* Supabase drops a broadcast sent before the channel finished joining. The
   accept tap can land inside that window, which silently killed the call. */
function sendCall(event, payload) {
  const ch = Call.ch;
  if (!ch) return Promise.resolve();
  const fire = () => ch.send({ type: 'broadcast', event: event, payload: payload });
  if (Call.chReady) return fire();
  return new Promise((resolve) => {
    const started = Date.now();
    const iv = setInterval(() => {
      if (Call.chReady || Date.now() - started > 8000) {
        clearInterval(iv);
        fire().then(resolve, resolve);
      }
    }, 60);
  });
}

function startIceTimeout() {
  clearTimeout(Call.timer);
  Call.timer = setTimeout(() => {
    const pc = Call.pc;
    if (pc && pc.connectionState === 'connected') return;
    setCallState('Could not connect');
    updateIceLine('failed');
    const retry = document.getElementById('call-retry');
    if (retry) retry.hidden = false;
    const snd = document.getElementById('call-sound');
    if (snd) snd.hidden = true;
  }, 12000);
}

/* Rebuilds the peer connection on the same channel, forcing the relay, instead
   of hanging up and ringing the other person all over again. */
async function retryCall() {
  if (!Call.live || !Call.ch || !Call.local) return;
  const stream = Call.local;
  Call.relayOnly = true;
  toast('Retrying through the relay');
  const old = Call.pc;
  Call.pc = null;
  Call.remoteDesc = false;
  Call.iceQ = [];
  if (old) { try { old.close(); } catch (e) {} }
  Call.pc = await makePC();
  stream.getTracks().forEach((t) => { try { t.contentHint = t.kind === 'video' ? 'motion' : 'speech'; } catch (e) {} Call.pc.addTrack(t, stream); });
  capSenders(Call.pc);
  Call.makingOffer = true;
  try {
    const offer = await Call.pc.createOffer({ iceRestart: true });
    await Call.pc.setLocalDescription(offer);
    sendCall('offer', { type: offer.type, sdp: offer.sdp });
    setCallState('Connecting…');
  } catch (e) { setCallState('Could not connect'); }
  Call.makingOffer = false;
}

function playRemote() {
  const a = document.getElementById('call-audio-el');
  const v = document.getElementById('call-remote');
  const hint = document.getElementById('call-sound');
  const tries = [];
  if (a) tries.push(a.play().catch(() => { throw new Error('audio blocked'); }));
  if (v) tries.push(v.play().catch(() => {}));
  return Promise.all(tries).then(() => { if (hint) hint.hidden = true; }).catch(() => { if (hint) hint.hidden = false; });
}

function unlockRemoteAudio() {
  ensureAudio();
  const a = document.getElementById('call-audio-el');
  if (a) { a.muted = false; a.play().then(() => { const h = document.getElementById('call-sound'); if (h) h.hidden = true; }).catch(() => {}); }
}

function showCallUI(state) {
  const el = callOverlay();
  const peer = S.profiles.get(Call.peer) || {};
  el.hidden = false;
  el.classList.toggle('is-video', Call.kind === 'video');
  el.querySelector('#call-who').textContent = nameOf(peer) + (Call.kind === 'video' ? ' · video' : '');
  el.querySelector('#call-av').innerHTML = peer.avatar_url ? `<img src="${esc(peer.avatar_url)}" alt="">` : esc(peer.avatar_emoji || '🙂');
  el.querySelector('#call-incoming').hidden = true;
  el.querySelector('#call-bar').hidden = false;
  el.querySelector('#call-local').hidden = Call.kind !== 'video';
  el.querySelector('#call-retry').hidden = true;
  el.classList.remove('is-mini');
  setCallState(state || '');
}

function joinCallChannel(id) {
  const ch = db.channel('hush-call-' + id, { config: { broadcast: { self: false } } });
  ch.on('broadcast', { event: 'accept' }, () => { if (Call.role === 'caller') sendOffer(); });
  ch.on('broadcast', { event: 'offer' }, ({ payload }) => {
    /* a live connection means this is a renegotiation (a camera switched on),
       and either side can start it — not only the person who was called. With
       no connection and no offer of our own in flight, an offer is also a way
       for the other side to say it has answered, so it is answered too. */
    if (Call.pc || !Call.makingOffer) handleOffer(payload);
  });
  ch.on('broadcast', { event: 'answer' }, ({ payload }) => handleAnswer(payload));
  ch.on('broadcast', { event: 'ice' }, ({ payload }) => handleIce(payload));
  ch.on('broadcast', { event: 'end' }, ({ payload }) => onPeerEnd(payload));
  Call.ch = ch;
  Call.chReady = false;
  ch.subscribe((status, err) => {
    if (status === 'SUBSCRIBED') { Call.chReady = true; return; }
    if (status === 'CHANNEL_ERROR' || status === 'TIMED_OUT') {
      console.log('hush call channel', status, err && err.message);
      setCallState('Could not reach the call server');
    }
  });
}

async function makePC() {
  Call.cands = { host: 0, srflx: 0, relay: 0 };
  Call.remoteCands = 0;
  Call.path = null;
  const pc = new RTCPeerConnection({
    iceServers: await iceServers(),
    iceTransportPolicy: Call.relayOnly ? 'relay' : 'all',
    iceCandidatePoolSize: 10,
  });
  pc.onicecandidate = (e) => {
    if (!e.candidate) return;
    const t = e.candidate.type;
    if (Call.cands && Call.cands[t] !== undefined) { Call.cands[t] += 1; updateIceLine(pc.iceConnectionState); }
    sendCall('ice', e.candidate.toJSON());
  };
  startIceTimeout();
  pc.ontrack = (e) => {
    const stream = (e.streams && e.streams[0]) || new MediaStream([e.track]);
    Call.remote = stream;
    console.log('hush ontrack', e.track && e.track.kind, e.streams && e.streams.length);
    const r = document.getElementById('call-remote');
    const a = document.getElementById('call-audio-el');
    /* the partner's voice plays through #call-audio-el only. #call-remote stays
       muted always: on an audio call it used to be left unmuted with the same
       track, so the partner played twice, and iOS refuses to autoplay an
       unmuted element anyway. Reassigning a live srcObject also re-buffers,
       which is the hiccup heard when the camera is switched on mid-call. */
    if (r) { r.muted = true; if (r.srcObject !== stream) r.srcObject = stream; }
    if (a) { if (a.srcObject !== stream) a.srcObject = stream; }
    if (e.track && e.track.kind === 'video') {
      const ov = document.getElementById('call-overlay');
      if (ov) { ov.classList.add('is-video'); ov.classList.remove('is-mini'); }
      if (r) {
        const kick = () => { r.play().catch(() => {}); };
        kick();
        r.addEventListener('loadedmetadata', kick, { once: true });
        r.addEventListener('canplay', kick, { once: true });
      }
      setCallState('Connected');
    }
    playRemote();
  };
  pc.oniceconnectionstatechange = () => {
    const st = pc.iceConnectionState;
    if (st === 'connected' || st === 'completed') { Call.connected = true; if (Call.live) setCallState('Connected'); return; }
    updateIceLine(st);
    if (st === 'failed') {
      setCallState('Could not connect');
      const retry = document.getElementById('call-retry');
      if (retry) retry.hidden = false;
      const snd = document.getElementById('call-sound');
      if (snd) snd.hidden = true;
    }
  };
  pc.onconnectionstatechange = () => {
    const st = pc.connectionState;
    if (st === 'connected') {
      clearTimeout(Call.timer);
      clearTimeout(Call.reconnect); Call.reconnect = null;
      Call.connected = true;
      setCallState('Connected');
      const retry = document.getElementById('call-retry');
      if (retry) retry.hidden = true;
      capSenders(pc);
      noteSelectedPath(pc);
      playRemote();
    }
    /* a camera switched on mid-call renegotiates, which can dip the connection
       back to 'connecting'; never relabel a call that is already up */
    else if (st === 'connecting') setCallState(Call.connected ? 'Connected' : 'Connecting…');
    else if (st === 'disconnected') {
      setCallState('Reconnecting…');
      /* a relayed path drops when the tunnel breaks. Nothing used to restart
         it, so the call sat on "Reconnecting…" until someone hung up. */
      if (!Call.reconnect) {
        Call.reconnect = setTimeout(() => {
          Call.reconnect = null;
          if (Call.pc !== pc || pc.connectionState === 'connected') return;
          if (Call.role === 'caller') retryCall();
        }, 4000);
      }
    }
    else if (st === 'failed') setCallState('Could not connect');
    else if (st === 'closed') setCallState('Call ended');
  };
  return pc;
}

/* iOS suspends microphone capture for a backgrounded web app unless the page
   says it is holding a live call. Safari 16.4 exposes navigator.audioSession for
   exactly that; everywhere else this is a no-op. */
function setCallAudioSession(on) {
  try {
    if (!navigator.audioSession || typeof navigator.audioSession.type !== 'string') return false;
    navigator.audioSession.type = on ? 'play-and-record' : 'auto';
    return true;
  } catch (e) { return false; }
}

const MEDIA_TIMEOUT_MS = 20000;
const AUDIO_CONSTRAINTS = { echoCancellation: true, noiseSuppression: true, autoGainControl: true, channelCount: 1 };
const VIDEO_CONSTRAINTS = { width: { ideal: 640 }, height: { ideal: 360 }, frameRate: { ideal: 24, max: 24 }, facingMode: 'user' };

/* getUserMedia can sit pending forever: a prompt the page cannot show because
   there was no tap, a device another tab is holding, an in-app browser that
   defers it. There was no timeout on it anywhere, and the offer was only
   created after it resolved, so a pending prompt meant no offer, no ICE, no
   error and no end to the call. It just said "Connecting". */
function withTimeout(promise, ms, label) {
  return new Promise((resolve, reject) => {
    let settled = false;
    const timer = setTimeout(() => { if (!settled) { settled = true; reject(new Error(label)); } }, ms);
    promise.then(
      (v) => { if (!settled) { settled = true; clearTimeout(timer); resolve(v); } },
      (e) => { if (!settled) { settled = true; clearTimeout(timer); reject(e); } }
    );
  });
}

async function getLocalMedia() {
  if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) throw new Error('unsupported');
  setCallAudioSession(true);
  const want = { audio: AUDIO_CONSTRAINTS };
  if (Call.kind === 'video') want.video = VIDEO_CONSTRAINTS;
  return withTimeout(navigator.mediaDevices.getUserMedia(want), MEDIA_TIMEOUT_MS, 'timeout');
}

/* Always called from a tap: the call button, the accept button, or the camera
   button. Asking for the mic from a websocket callback is what hangs on iOS. */
async function openLocal() {
  const live = Call.local && Call.local.getTracks().some((t) => t.readyState === 'live');
  if (live) return Call.local;
  let stream = null;
  try {
    stream = await getLocalMedia();
  } catch (err) {
    const timedOut = err && err.message === 'timeout';
    toast(timedOut
      ? 'The microphone did not start. Tap call again and allow the microphone.'
      : 'Microphone' + (Call.kind === 'video' ? ' or camera' : '') + ' blocked. Allow access in your browser and try again.');
    console.log('hush media failed', err && err.message);
    return null;
  }
  Call.local = stream;
  const lv = document.getElementById('call-local');
  if (lv) { lv.srcObject = stream; lv.hidden = Call.kind !== 'video'; }
  if (stream.getVideoTracks().length) {
    const ov = document.getElementById('call-overlay');
    if (ov) ov.classList.add('is-video');
    const flip = document.getElementById('call-flip');
    if (flip) flip.hidden = false;
  }
  return stream;
}

/* kept for the old call sites */
function attachLocal() { return openLocal(); }

async function startCall(kind) {
  if (!S.activePeer || !S.me) return;
  if (Call.live) { toast('Already in a call.'); return; }
  Call.kind = kind;
  Call.role = 'caller';
  Call.peer = S.activePeer;
  Call.live = true;
  showCallUI('Starting…');
  ensureAudio();
  unlockRemoteAudio();
  /* the mic is opened here, inside the tap, so the permission prompt has a
     gesture behind it and the other person is not rung into a dead call */
  const stream = await openLocal();
  if (!stream) { endCall(false, 'failed'); return; }
  Call.id = (crypto.randomUUID ? crypto.randomUUID() : 'c' + Date.now());
  const { error } = await db.from('calls').insert({ id: Call.id, caller: S.me.id, callee: Call.peer, kind, status: 'ringing' });
  if (error) { toast('Could not start the call.'); endCall(false, 'failed'); return; }
  setCallState('Calling…');
  joinCallChannel(Call.id);
}

async function sendOffer() {
  const stream = await openLocal();
  if (!stream) { endCall(true, 'failed'); return; }
  Call.pc = await makePC();
  stream.getTracks().forEach((t) => {
    try { t.contentHint = t.kind === 'video' ? 'motion' : 'speech'; } catch (e) {}
    Call.pc.addTrack(t, stream);
  });
  capSenders(Call.pc);
  Call.makingOffer = true;
  try {
    const offer = await Call.pc.createOffer();
    await Call.pc.setLocalDescription(offer);
    sendCall('offer', { type: offer.type, sdp: offer.sdp });
    setCallState('Connecting…');
    if (Call.pendingAnswer) { const held = Call.pendingAnswer; Call.pendingAnswer = null; handleAnswer(held); }
  } catch (err) {
    console.log('hush offer failed', err && err.message);
    setCallState('Could not connect');
  }
  Call.makingOffer = false;
}

async function handleOffer(payload) {
  if (!payload || !payload.sdp) return;
  if (Call.pc) {
    /* mid-call upgrade (camera on) — renegotiate on the existing connection */
    if (Call.makingOffer) {
      /* our own offer is still in flight; answering now would collide */
      if (!Call.offerRetry) {
        Call.offerRetry = true;
        setTimeout(() => { Call.offerRetry = false; if (Call.pc) handleOffer(payload); }, 600);
        return;
      }
    }
    try {
      console.log('hush renegotiate: got offer, role', Call.role, 'sdp len', payload.sdp.length);
      await Call.pc.setRemoteDescription({ type: 'offer', sdp: payload.sdp });
      while (Call.iceQ.length) { try { await Call.pc.addIceCandidate(Call.iceQ.shift()); } catch {} }
      const ans = await Call.pc.createAnswer();
      await Call.pc.setLocalDescription(ans);
      sendCall('answer', { type: ans.type, sdp: ans.sdp });
      const recv = Call.pc.getReceivers().map((r) => r.track && r.track.kind);
      console.log('hush renegotiate: answered, receivers', JSON.stringify(recv));
      setCallState(Call.connected || Call.pc.connectionState === 'connected' ? 'Connected' : 'Connecting…');
    } catch (err) { console.log('hush renegotiate failed', err && err.message); setCallState('Could not switch to video'); }
    return;
  }
  const stream = await openLocal();
  if (!stream) { endCall(true, 'failed'); return; }
  Call.pc = await makePC();
  stream.getTracks().forEach((t) => {
    try { t.contentHint = t.kind === 'video' ? 'motion' : 'speech'; } catch (e) {}
    Call.pc.addTrack(t, stream);
  });
  capSenders(Call.pc);
  await Call.pc.setRemoteDescription({ type: 'offer', sdp: payload.sdp });
  Call.remoteDesc = true;
  while (Call.iceQ.length) { try { await Call.pc.addIceCandidate(Call.iceQ.shift()); } catch {} }
  Call.accepted = true;
  Call.answeredAt = Date.now();
  const answer = await Call.pc.createAnswer();
  await Call.pc.setLocalDescription(answer);
  sendCall('answer', { type: answer.type, sdp: answer.sdp });
  setCallState('Connecting…');
}

async function handleAnswer(payload) {
  if (!payload || !payload.sdp) return;
  Call.answeredAt = Date.now();
  /* the answer can land before the caller has built its connection - the accept
     broadcast and the offer are two round trips. Dropping it there left a call
     that could never connect, so it is held until the connection exists. */
  if (!Call.pc) {
    Call.pendingAnswer = payload;
    console.log('hush call: answer arrived before the offer went out, holding it');
    return;
  }
  try {
    await Call.pc.setRemoteDescription({ type: 'answer', sdp: payload.sdp });
    Call.accepted = true;
    Call.remoteDesc = true;
    while (Call.iceQ.length) { try { await Call.pc.addIceCandidate(Call.iceQ.shift()); } catch (e) {} }
    setCallState('Connecting…');
  } catch (err) {
    console.log('hush answer failed', err && err.message);
    /* a stale answer to an offer we already replaced is harmless */
    if (/state/i.test(String(err && err.message))) return;
    setCallState('Could not connect');
  }
}

async function handleIce(payload) {
  if (!payload) return;
  if (!Call.pc || !Call.remoteDesc) { Call.iceQ.push(payload); return; }
  Call.remoteCands = (Call.remoteCands || 0) + 1;
  updateIceLine(Call.pc.iceConnectionState);
  try { await Call.pc.addIceCandidate(payload); } catch (e) {}
}

function showIncoming(c) {
  if (Call.live) return;
  Call.id = c.id; Call.role = 'callee'; Call.kind = c.kind || 'audio'; Call.peer = c.caller; Call.live = true;
  const el = callOverlay();
  const peer = S.profiles.get(Call.peer) || {};
  el.hidden = false;
  el.classList.toggle('is-video', Call.kind === 'video');
  el.querySelector('#call-who').textContent = nameOf(peer) + (Call.kind === 'video' ? ' · video call' : ' · voice call');
  el.querySelector('#call-av').innerHTML = peer.avatar_url ? `<img src="${esc(peer.avatar_url)}" alt="">` : esc(peer.avatar_emoji || '🙂');
  el.querySelector('#call-incoming').hidden = false;
  el.querySelector('#call-bar').hidden = true;
  el.querySelector('#call-local').hidden = Call.kind !== 'video';
  setCallState('Incoming call');
  startRing();
  joinCallChannel(Call.id);
  if (!S.profiles.get(Call.peer)) {
    db.from('profiles').select('*').eq('id', Call.peer).maybeSingle().then(({ data }) => {
      if (!data) return;
      S.profiles.set(data.id, data);
      const who = document.getElementById('call-who');
      if (who) who.textContent = nameOf(data) + (Call.kind === 'video' ? ' · video call' : ' · voice call');
      const av = document.getElementById('call-av');
      if (av) av.innerHTML = data.avatar_url ? `<img src="${esc(data.avatar_url)}" alt="">` : esc(data.avatar_emoji || '🙂');
    }).catch(() => {});
  }
}

async function acceptCall() {
  stopRing();
  ensureAudio();
  unlockRemoteAudio();
  const el = callOverlay();
  el.querySelector('#call-incoming').hidden = true;
  el.querySelector('#call-bar').hidden = false;
  setCallState('Connecting…');
  const stream = await openLocal();
  if (!stream) { endCall(true, 'failed'); return; }
  Call.accepted = true;
  sendCall('accept', { from: S.me.id });
  db.from('calls').update({ status: 'accepted' }).eq('id', Call.id).then(() => {}).catch(() => {});
}

function toggleMute() {
  if (!Call.local) return;
  const t = Call.local.getAudioTracks()[0];
  if (!t) return;
  t.enabled = !t.enabled;
  const b = document.getElementById('call-mute');
  if (b) { b.classList.toggle('is-off', !t.enabled); iconSwap(b); }
}

async function addCamera() {
  if (!Call.pc) return;
  const s = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'user' } }).catch(() => null);
  if (!s) { toast('Camera blocked. Allow access and try again.'); return; }
  const vt = s.getVideoTracks()[0];
  if (!Call.local) Call.local = new MediaStream();
  Call.local.addTrack(vt);
  try { vt.contentHint = 'motion'; } catch (e) {}
  Call.pc.addTrack(vt, Call.local);
  capSenders(Call.pc);
  const lv = document.getElementById('call-local');
  if (lv) { lv.srcObject = Call.local; lv.hidden = false; }
  const ov = document.getElementById('call-overlay');
  if (ov) ov.classList.add('is-video');
  const flip = document.getElementById('call-flip');
  if (flip) flip.hidden = false;
  setCallState('Turning camera on…');
  try {
    Call.makingOffer = true;
    const offer = await Call.pc.createOffer();
    await Call.pc.setLocalDescription(offer);
    Call.makingOffer = false;
    sendCall('offer', { type: offer.type, sdp: offer.sdp });
    console.log('hush camera on: sent offer, senders', JSON.stringify(Call.pc.getSenders().map((x) => x.track && x.track.kind)));
  } catch (err) { Call.makingOffer = false; console.log('hush camera on failed', err && err.message); setCallState('Could not switch to video'); }
}

let facing = 'user';
async function flipCamera() {
  if (!Call.pc || !Call.local) return;
  const sender = Call.pc.getSenders().find((s) => s.track && s.track.kind === 'video');
  const old = Call.local.getVideoTracks()[0];
  if (!sender || !old) { toast('Turn the camera on first.'); return; }
  facing = facing === 'user' ? 'environment' : 'user';
  const s = await navigator.mediaDevices.getUserMedia({ video: { facingMode: facing } }).catch(() => null);
  if (!s) { facing = facing === 'user' ? 'environment' : 'user'; toast('Could not flip the camera.'); return; }
  const nt = s.getVideoTracks()[0];
  try { await sender.replaceTrack(nt); } catch { toast('Could not flip the camera.'); return; }
  Call.local.removeTrack(old);
  old.stop();
  Call.local.addTrack(nt);
  const lv = document.getElementById('call-local');
  if (lv) { lv.srcObject = Call.local; lv.play().catch(() => {}); }
}

function toggleCam() {
  if (!Call.local) return;
  const t = Call.local.getVideoTracks()[0];
  if (!t) { addCamera(); return; }
  t.enabled = !t.enabled;
  const b = document.getElementById('call-cam');
  if (b) { b.classList.toggle('is-off', !t.enabled); iconSwap(b); }
}

function endCall(notify, status) {
  stopRing();
  const missed = Call.role === 'callee' && !Call.accepted;
  console.log('hush endCall', status, notify ? 'telling the other side' : 'silent');
  try { if (notify && Call.ch) Call.ch.send({ type: 'broadcast', event: 'end', payload: { from: S.me && S.me.id, why: status } }); } catch {}
  if (Call.id && S.me) {
    const finalStatus = status === 'failed' ? 'failed' : missed ? 'missed' : (status || 'ended');
    db.from('calls').update({ status: finalStatus }).eq('id', Call.id).then(() => {}).catch(() => {});
  }
  if (Call.pc) { try { Call.pc.close(); } catch {} }
  if (Call.local) { Call.local.getTracks().forEach((t) => { try { t.stop(); } catch {} }); }
  if (Call.ch) { try { db.removeChannel(Call.ch); } catch {} }
  const el = document.getElementById('call-overlay');
  if (el) el.hidden = true;
  const r = document.getElementById('call-remote'); if (r) r.srcObject = null;
  const au = document.getElementById('call-audio-el'); if (au) au.srcObject = null;
  setCallIce('');
  const l = document.getElementById('call-local'); if (l) l.srcObject = null;
  clearTimeout(Call.timer); Call.timer = null; clearTimeout(Call.reconnect); Call.reconnect = null;
  Call.cands = null; Call.relayOnly = false; Call.id = null; Call.ch = null; Call.chReady = false; Call.pc = null; Call.local = null; Call.remoteDesc = false; Call.iceQ = []; Call.live = false; Call.role = null; Call.accepted = false; Call.remoteCands = 0; Call.makingOffer = false; Call.offerRetry = false; Call.path = null; Call.answeredAt = 0; Call.pendingAnswer = null;
  setCallAudioSession(false);
  /* the call list and the row at the top of the chat list both come from the
     calls table, so refresh them once the status write lands */
  setTimeout(() => {
    loadCalls().then(() => {
      const sheetEl = document.getElementById('calls');
      if (sheetEl && !sheetEl.hidden) renderCalls();
      renderChats();
    }).catch(() => {});
  }, 500);
}

function watchIncomingCalls() {
  S.callWatch = db.channel('hush-calls')
    .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'calls' }, (p) => {
      const c = p.new;
      if (!c || c.callee !== S.me.id || c.status !== 'ringing') return;
      showIncoming(c);
    })
    /* The caller starts negotiating on the callee's 'accept' broadcast. If that
       broadcast is missed the call rings into nothing, so the row the callee
       marks 'accepted' is a second trigger: whichever arrives first starts the
       offer and the guard makes the other a no-op. A row that says declined or
       missed is honoured only before we ever got a connection. */
    .on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'calls' }, (p) => {
      const c = p.new;
      if (!c || !Call.live || Call.id !== c.id || Call.role !== 'caller') return;
      if (c.status === 'accepted' && !Call.pc) sendOffer();
      else if ((c.status === 'declined' || c.status === 'missed') && !Call.connected) endCall(false, c.status);
    })
    .subscribe();
}


/* ---------------- group calls: a mesh, on the phones' own protocol ----------------

   Same two tables as the phones (group_calls, group_call_members), same channel
   (realtime:hush-call-group-<callId>), same five events and the same rule for
   who offers: the lower user id. A web participant and two phones are one mesh,
   every pair holding its own connection, so joining adds connections and nobody
   restarts the call.

   hello      { from, kind }                 said once on joining
   offer      { from, to, sdp }              lower id offers to the higher
   answer     { from, to, sdp }
   candidate  { from, to, candidate, mid, index }
   bye        { from }                       that peer left

   Anything addressed to someone else is ignored. */

const GCall = {
  id: null, group: null, kind: 'audio', ch: null, chReady: false,
  pcs: new Map(), pending: new Map(), streams: new Map(), connected: new Set(),
  local: null, audio: null, video: null, muted: false, camOn: false, speakerOff: false,
  audios: new Map(),
  live: false, seconds: 0, timer: null, members: [], offerSent: new Set(),
  /* calls this session said no to: the member row takes a moment to say
     declined, and the slow check must not put the sheet back up in between */
  declined: new Set()
};

function gcOverlay() {
  let el = document.getElementById('gcall-overlay');
  if (el) return el;
  el = document.createElement('div');
  el.id = 'gcall-overlay';
  el.className = 'call-overlay gcall-overlay';
  el.hidden = true;
  el.innerHTML = `
    <div class="gcall-head">
      <span class="gcall-name" id="gcall-name">Group call</span>
      <span class="gcall-state" id="gcall-state">Connecting…</span>
    </div>
    <div class="gcall-grid" id="gcall-grid"></div>
    <div class="gcall-incoming" id="gcall-incoming" hidden>
      <p class="gcall-invite" id="gcall-invite"></p>
      <div class="gcall-invite-actions">
        <button class="call-round is-end" id="gcall-decline" aria-label="Decline">✕</button>
        <button class="call-round is-accept" id="gcall-join" aria-label="Join">✓</button>
      </div>
    </div>
    <div class="gcall-bar" id="gcall-bar" hidden>
      <button class="call-round" id="gcall-mute" aria-label="Mute">🎙</button>
      <button class="call-round" id="gcall-speaker" aria-label="Speaker">🔊</button>
      <button class="call-round" id="gcall-cam" aria-label="Camera">📷</button>
      <button class="call-round is-end" id="gcall-leave" aria-label="Leave">✕</button>
    </div>`;
  document.body.appendChild(el);
  el.querySelector('#gcall-leave').onclick = () => leaveGroupCall(true);
  el.querySelector('#gcall-mute').onclick = () => {
    GCall.muted = !GCall.muted;
    if (GCall.audio) GCall.audio.enabled = !GCall.muted;
    el.querySelector('#gcall-mute').classList.toggle('is-off', GCall.muted);
  };
  el.querySelector('#gcall-speaker').onclick = () => {
    GCall.speakerOff = !GCall.speakerOff;
    GCall.audios.forEach((au) => { au.muted = GCall.speakerOff; });
    el.querySelector('#gcall-speaker').classList.toggle('is-off', GCall.speakerOff);
    el.querySelector('#gcall-speaker').textContent = GCall.speakerOff ? '🔇' : '🔊';
  };
  el.querySelector('#gcall-cam').onclick = () => gcToggleCamera();
  return el;
}

function gcClock() {
  const m = Math.floor(GCall.seconds / 60), s = GCall.seconds % 60;
  return m + ':' + String(s).padStart(2, '0');
}

function gcPaint() {
  const el = gcOverlay();
  const grid = el.querySelector('#gcall-grid');
  el.querySelector('#gcall-name').textContent = groupName(GCall.group) || 'Group call';
  el.querySelector('#gcall-state').textContent = GCall.connected.size
    ? GCall.connected.size + ' connected · ' + gcClock()
    : 'Connecting… · ' + gcClock();
  const rows = GCall.members.map((id) => {
    const p = S.profiles.get(id) || { id };
    const mine = id === S.me.id;
    /* your own tile is never "waiting": you are in the call by definition, and
       a video call shows your own camera back to you, mirrored */
    const on = mine ? GCall.live : GCall.connected.has(id);
    const stream = mine ? (GCall.kind === 'video' && GCall.camOn ? GCall.local : null) : GCall.streams.get(id);
    /* a peer whose camera is off has an audio-only stream: show their face, not
       a black rectangle */
    const hasVideo = !!(stream && stream.getVideoTracks && stream.getVideoTracks().length);
    const tile = GCall.kind === 'video' && hasVideo
      ? '<video class="gcall-video" autoplay playsinline muted data-gcall-video="' + esc(id) + '"></video>'
      : '<span class="gcall-av">' + (p.avatar_url ? '<img src="' + esc(p.avatar_url) + '" alt="">' : esc(p.avatar_emoji || '🙂')) + '</span>';
    return '<div class="gcall-tile' + (on ? ' is-on' : '') + '">' + tile
      + '<span class="gcall-who">' + esc(mine ? 'You' : nameOf(p)) + (on ? '' : ' · waiting') + '</span></div>';
  }).join('');
  grid.innerHTML = rows || '<p class="gcall-empty">Nobody else is in the call yet.</p>';
  /* a stream can arrive before its tile exists, so every tile gets its stream */
  /* Every peer's sound plays through its own hidden audio element. The video
     tile is muted on purpose: the same stream in both would play it twice. An
     audio call used to have no element at all, which made it silent. */
  GCall.streams.forEach((stream, id) => {
    let au = GCall.audios.get(id);
    if (!au) {
      au = document.createElement('audio');
      au.autoplay = true;
      au.setAttribute('playsinline', '');
      el.appendChild(au);
      GCall.audios.set(id, au);
    }
    if (au.srcObject !== stream) { au.srcObject = stream; au.play().catch(() => {}); }
    au.muted = GCall.speakerOff;
    const v = grid.querySelector('[data-gcall-video="' + id + '"]');
    if (v && v.srcObject !== stream) { v.srcObject = stream; v.play().catch(() => {}); }
  });
  const mineVideo = grid.querySelector('[data-gcall-video="' + S.me.id + '"]');
  if (mineVideo && GCall.local && mineVideo.srcObject !== GCall.local) {
    mineVideo.srcObject = GCall.local;
    mineVideo.muted = true;
    mineVideo.play().catch(() => {});
  }
  el.querySelector('#gcall-cam').classList.toggle('is-off', !GCall.camOn);
}

function gcShow(joining) {
  const el = gcOverlay();
  el.hidden = false;
  el.querySelector('#gcall-incoming').hidden = true;
  el.querySelector('#gcall-bar').hidden = !joining;
  GCall.live = true;
  GCall.seconds = 0;
  clearInterval(GCall.timer);
  GCall.timer = setInterval(() => { GCall.seconds += 1; gcPaint(); }, 1000);
  gcPaint();
}

async function gcLocal(kind) {
  if (GCall.local && GCall.local.getTracks().some((t) => t.readyState === 'live')) return GCall.local;
  try {
    GCall.local = await navigator.mediaDevices.getUserMedia({
      audio: true,
      video: kind === 'video' ? { facingMode: 'user' } : false
    });
  } catch (err) {
    toast('Microphone' + (kind === 'video' ? ' or camera' : '') + ' blocked. Allow access and try again.');
    return null;
  }
  GCall.audio = GCall.local.getAudioTracks()[0] || null;
  GCall.video = GCall.local.getVideoTracks()[0] || null;
  GCall.camOn = !!GCall.video;
  return GCall.local;
}

function gcSend(event, payload) {
  const ch = GCall.ch;
  if (!ch) return Promise.resolve();
  const fire = () => ch.send({ type: 'broadcast', event: event, payload: payload });
  if (GCall.chReady) return fire();
  return new Promise((resolve) => {
    const started = Date.now();
    const iv = setInterval(() => {
      if (GCall.chReady || Date.now() - started > 8000) { clearInterval(iv); fire().then(resolve, resolve); }
    }, 60);
  });
}

function gcJoinChannel(callId) {
  if (GCall.ch) { try { db.removeChannel(GCall.ch); } catch {} }
  const ch = db.channel('hush-call-group-' + callId, { config: { broadcast: { self: false } } });
  ch.on('broadcast', { event: 'hello' }, ({ payload }) => {
    const from = payload && payload.from;
    if (!from || from === S.me.id) return;
    if (!GCall.members.includes(from)) GCall.members.push(from);
    /* The lower id offers, so both sides never offer at once. The catch: a
       hello said before someone joined is never heard by them, so if the later
       joiner is the lower id nobody would offer. Answering a hello from a
       higher id with one addressed back to it closes that hole. */
    if (S.me.id < from) gcOffer(from);
    else if (!GCall.offerSent.has(from)) gcSend('hello', { from: S.me.id, to: from, kind: GCall.kind });
    gcPaint();
  });
  ch.on('broadcast', { event: 'offer' }, ({ payload }) => {
    if (!payload || payload.to !== S.me.id || !payload.sdp) return;
    gcAnswer(payload.from, payload.sdp);
  });
  ch.on('broadcast', { event: 'answer' }, ({ payload }) => {
    if (!payload || payload.to !== S.me.id || !payload.sdp) return;
    const pc = GCall.pcs.get(payload.from);
    if (!pc) return;
    pc.setRemoteDescription({ type: 'answer', sdp: payload.sdp })
      .then(() => gcFlush(payload.from))
      .catch((e) => console.log('hush group: answer failed', e && e.message));
  });
  ch.on('broadcast', { event: 'candidate' }, ({ payload }) => {
    if (!payload || payload.to !== S.me.id) return;
    const cand = { candidate: payload.candidate, sdpMid: payload.mid, sdpMLineIndex: payload.index };
    const pc = GCall.pcs.get(payload.from);
    if (pc && pc.remoteDescription) pc.addIceCandidate(cand).catch(() => {});
    else {
      if (!GCall.pending.has(payload.from)) GCall.pending.set(payload.from, []);
      GCall.pending.get(payload.from).push(cand);
    }
  });
  ch.on('broadcast', { event: 'bye' }, ({ payload }) => {
    const from = payload && payload.from;
    if (from && from !== S.me.id) gcDrop(from);
  });
  GCall.ch = ch;
  GCall.chReady = false;
  ch.subscribe((status, err) => {
    if (status === 'SUBSCRIBED') { GCall.chReady = true; gcSend('hello', { from: S.me.id, kind: GCall.kind }); return; }
    if (status === 'CHANNEL_ERROR' || status === 'TIMED_OUT') {
      console.log('hush group call channel', status, err && err.message);
      const el = gcOverlay();
      el.querySelector('#gcall-state').textContent = 'Could not reach the call server';
    }
  });
}

async function gcPeer(peer) {
  if (GCall.pcs.has(peer)) return GCall.pcs.get(peer);
  const pc = new RTCPeerConnection({ iceServers: await iceServers() });
  GCall.pcs.set(peer, pc);
  if (GCall.local) GCall.local.getTracks().forEach((t) => pc.addTrack(t, GCall.local));
  pc.onicecandidate = (e) => {
    if (!e.candidate) return;
    gcSend('candidate', {
      from: S.me.id, to: peer,
      candidate: e.candidate.candidate,
      mid: e.candidate.sdpMid || '',
      index: e.candidate.sdpMLineIndex == null ? 0 : e.candidate.sdpMLineIndex
    });
  };
  pc.ontrack = (e) => {
    const stream = (e.streams && e.streams[0]) || new MediaStream([e.track]);
    GCall.streams.set(peer, stream);
    /* someone turned their camera on: this call is a video call now */
    if (e.track && e.track.kind === 'video') GCall.kind = 'video';
    gcPaint();
  };
  pc.onconnectionstatechange = () => {
    if (pc.connectionState === 'connected') { GCall.connected.add(peer); gcPaint(); }
    else if (pc.connectionState === 'failed' || pc.connectionState === 'closed') {
      GCall.connected.delete(peer); gcPaint();
    }
  };
  return pc;
}

function gcFlush(peer) {
  const pc = GCall.pcs.get(peer);
  const queued = GCall.pending.get(peer) || [];
  if (!pc) return;
  queued.forEach((c) => pc.addIceCandidate(c).catch(() => {}));
  GCall.pending.set(peer, []);
}

async function gcOffer(peer) {
  if (GCall.offerSent.has(peer)) return;
  GCall.offerSent.add(peer);
  const pc = await gcPeer(peer);
  try {
    const offer = await pc.createOffer();
    await pc.setLocalDescription(offer);
    gcSend('offer', { from: S.me.id, to: peer, sdp: offer.sdp });
  } catch (e) { console.log('hush group: offer failed', e && e.message); }
}

async function gcAnswer(peer, sdp) {
  const pc = await gcPeer(peer);
  try {
    await pc.setRemoteDescription({ type: 'offer', sdp: sdp });
    gcFlush(peer);
    const answer = await pc.createAnswer();
    await pc.setLocalDescription(answer);
    gcSend('answer', { from: S.me.id, to: peer, sdp: answer.sdp });
  } catch (e) { console.log('hush group: answer failed', e && e.message); }
}

function gcDrop(peer) {
  const pc = GCall.pcs.get(peer);
  if (pc) { try { pc.close(); } catch {} }
  GCall.pcs.delete(peer);
  GCall.pending.delete(peer);
  GCall.streams.delete(peer);
  GCall.connected.delete(peer);
  gcPaint();
}

async function gcToggleCamera() {
  if (!GCall.video) {
    /* an audio call can turn its camera on: the track joins every existing
       connection and each pair renegotiates, which the answer path already
       handles on the other side */
    const s = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'user' } }).catch(() => null);
    if (!s) { toast('Camera blocked. Allow access and try again.'); return; }
    GCall.video = s.getVideoTracks()[0];
    GCall.camOn = true;
    GCall.kind = 'video';
    if (!GCall.local) GCall.local = new MediaStream();
    GCall.local.addTrack(GCall.video);
    GCall.pcs.forEach((pc, peer) => { pc.addTrack(GCall.video, GCall.local); gcNegotiate(peer); });
  } else {
    GCall.camOn = !GCall.camOn;
    GCall.video.enabled = GCall.camOn;
  }
  gcPaint();
}

/* An offer outside the initial handshake: adding a camera mid-call. The guard
   that keeps two sides from offering at once must not apply here. */
async function gcNegotiate(peer) {
  const pc = GCall.pcs.get(peer);
  if (!pc) return;
  try {
    const offer = await pc.createOffer();
    await pc.setLocalDescription(offer);
    gcSend('offer', { from: S.me.id, to: peer, sdp: offer.sdp });
  } catch (e) { console.log('hush group: renegotiate failed', e && e.message); }
}

/* ---- starting, joining, leaving ---- */

async function startGroupCall(kind) {
  const gid = S.activeGroup;
  const g = groupById(gid);
  if (!g || !S.me || GCall.live) return;
  const local = await gcLocal(kind);
  if (!local) return;
  const { data, error } = await db.from('group_calls')
    .insert({ group_id: gid, started_by: S.me.id, kind: kind, status: 'ringing' })
    .select().single();
  if (error || !data) { toast('Could not start the group call.'); console.warn('hush: group call', error); return; }
  const others = membersOf(gid).filter((id) => id !== S.me.id);
  if (others.length) {
    const rows = others.map((id) => ({ call_id: data.id, user_id: id, status: 'invited' }));
    const ins = await db.from('group_call_members').insert(rows);
    if (ins.error) console.warn('hush: group call invites', ins.error);
  }
  await db.from('group_call_members').upsert({ call_id: data.id, user_id: S.me.id, status: 'joined' });
  GCall.id = data.id; GCall.group = g; GCall.kind = kind;
  GCall.members = membersOf(gid);
  GCall.connected.clear(); GCall.pcs.clear(); GCall.pending.clear(); GCall.streams.clear();
  gcShow(true);
  gcJoinChannel(data.id);
}

async function joinGroupCall(call) {
  if (!S.me || GCall.live) return;
  GCall.id = call.id; GCall.kind = call.kind || 'audio';
  GCall.group = groupById(call.group_id);
  GCall.members = membersOf(call.group_id);
  const local = await gcLocal(GCall.kind);
  if (!local) { await db.from('group_call_members').update({ status: 'declined' }).eq('call_id', call.id).eq('user_id', S.me.id); return; }
  await db.from('group_call_members').update({ status: 'joined' }).eq('call_id', call.id).eq('user_id', S.me.id);
  GCall.connected.clear(); GCall.pcs.clear(); GCall.pending.clear(); GCall.streams.clear();
  gcShow(true);
  gcJoinChannel(call.id);
}

async function leaveGroupCall(notify) {
  if (!GCall.id) { const el = gcOverlay(); el.hidden = true; return; }
  if (notify) gcSend('bye', { from: S.me.id });
  const id = GCall.id;
  GCall.pcs.forEach((pc) => { try { pc.close(); } catch {} });
  if (GCall.local) GCall.local.getTracks().forEach((t) => { try { t.stop(); } catch {} });
  if (GCall.ch) { try { db.removeChannel(GCall.ch); } catch {} }
  clearInterval(GCall.timer); GCall.timer = null;
  const el = gcOverlay(); el.hidden = true;
  el.querySelector('#gcall-grid').innerHTML = '';
  GCall.audios.forEach((au) => { au.srcObject = null; au.remove(); });
  GCall.audios.clear();
  Object.assign(GCall, {
    id: null, group: null, ch: null, chReady: false, local: null, audio: null, video: null,
    muted: false, camOn: false, speakerOff: false, live: false, seconds: 0, members: [], offerSent: new Set()
  });
  GCall.pcs.clear(); GCall.pending.clear(); GCall.streams.clear(); GCall.connected.clear();
  await db.from('group_call_members').update({ status: 'left' }).eq('call_id', id).eq('user_id', S.me.id);
  await db.from('group_calls').update({ status: 'ended', ended_at: new Date().toISOString() }).eq('id', id);
}

/* ---- being invited ---- */

function showGroupIncoming(call) {
  if (GCall.live || GCall.declined.has(call.id)) return;
  const el = gcOverlay();
  const g = groupById(call.group_id);
  const from = S.profiles.get(call.started_by);
  el.hidden = false;
  el.querySelector('#gcall-name').textContent = groupName(g) || 'Group call';
  el.querySelector('#gcall-state').textContent = (from ? nameOf(from) : 'Someone') + ' started a ' + (call.kind === 'video' ? 'video' : 'voice') + ' call';
  el.querySelector('#gcall-grid').innerHTML = '';
  el.querySelector('#gcall-bar').hidden = true;
  el.querySelector('#gcall-incoming').hidden = false;
  el.querySelector('#gcall-join').onclick = () => { joinGroupCall(call); };
  el.querySelector('#gcall-decline').onclick = async () => {
    GCall.declined.add(call.id);
    el.hidden = true;
    el.querySelector('#gcall-incoming').hidden = true;
    await db.from('group_call_members').update({ status: 'declined' }).eq('call_id', call.id).eq('user_id', S.me.id);
  };
}

/* A ringing group call the page may have missed while it was closed or asleep:
   the member row says invited, and the call row says ringing. */
async function loadRingingGroupCalls() {
  if (!S.me || GCall.live) return;
  const { data: rows } = await db.from('group_call_members')
    .select('call_id').eq('user_id', S.me.id).eq('status', 'invited');
  const ids = (rows || []).map((r) => r.call_id);
  if (!ids.length) return;
  const { data: calls } = await db.from('group_calls').select('*').in('id', ids).eq('status', 'ringing');
  const fresh = (calls || []).filter((c) => !GCall.declined.has(c.id));
  if (fresh.length) showGroupIncoming(fresh[0]);
}

function watchGroupCalls() {
  if (S.groupCallWatch) return;
  S.groupCallWatch = db.channel('hush-group-calls')
    .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'group_call_members' }, (p) => {
      const row = p.new;
      if (!row || row.user_id !== S.me.id || row.status !== 'invited') return;
      db.from('group_calls').select('*').eq('id', row.call_id).eq('status', 'ringing').maybeSingle()
        .then(({ data }) => { if (data) showGroupIncoming(data); });
    })
    .on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'group_calls' }, (p) => {
      const row = p.new;
      if (!row || !GCall.live || GCall.id !== row.id) return;
      if (row.status === 'ended') leaveGroupCall(false);
    })
    .subscribe();
}

/* ---------------- group chats ---------------- */
function groupById(gid) { return S.groups.find((g) => g.id === gid) || null; }
function membersOf(gid) { return Array.from((S.groupMembers && S.groupMembers.get(gid)) || []); }
function groupMessagesOf(gid) { return S.groupMessages.filter((m) => m.group_id === gid); }
function lastGroupMessage(gid) { const t = groupMessagesOf(gid); return t.length ? t[t.length - 1] : null; }
function unreadGroupCount(gid) {
  const since = S.seen['g:' + gid] || 0;
  return S.groupMessages.filter((m) => m.group_id === gid && m.sender !== S.me.id && new Date(m.created_at).getTime() > since).length;
}
function markGroupSeen(gid) { S.seen['g:' + gid] = Date.now(); saveSeen(); }
function groupName(g) { return (g && g.name) || 'Group'; }
const GROUP_SVG = '<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="9" cy="8" r="3.2"/><path d="M3.5 19c0-3 2.5-5 5.5-5s5.5 2 5.5 5"/><path d="M16.5 6.2a3 3 0 0 1 0 5.6"/><path d="M17.5 14.4c1.9.6 3.2 2.3 3.2 4.6"/></svg>';
function groupAvatarHTML(g, cls) {
  return '<span class="av group-av ' + (cls || 'av-52') + '">' + GROUP_SVG + '</span>';
}

async function loadGroups() {
  if (!S.me) return;
  const gs = await db.from('groups').select('*').order('created_at', { ascending: true });
  const mem = await db.from('group_members').select('*');
  S.groupMembers = new Map();
  (mem.data || []).forEach((m) => {
    if (!S.groupMembers.has(m.group_id)) S.groupMembers.set(m.group_id, new Set());
    S.groupMembers.get(m.group_id).add(m.user_id);
  });
  /* only groups you are actually in: leaving one must remove it from your list */
  S.groups = gs.error ? [] : (gs.data || []).filter((g) => {
    const set = S.groupMembers.get(g.id);
    return !!(set && set.has(S.me.id));
  });
  const ids = new Set();
  (mem.data || []).forEach((m) => ids.add(m.user_id));
  const missing = [...ids].filter((id) => !S.profiles.has(id));
  if (missing.length) {
    const res = await db.from('profiles').select('*').in('id', missing);
    if (!res.error) (res.data || []).forEach((p) => S.profiles.set(p.id, p));
  }
  const msgs = await db.from('group_messages').select('*').order('created_at', { ascending: false }).limit(500);
  S.groupMessages = (msgs.data || []).slice().reverse();
}

function openNewGroupSheet() {
  let el = document.getElementById('group-sheet');
  if (!el) {
    el = document.createElement('div');
    el.id = 'group-sheet';
    el.className = 'overlay nick';
    el.hidden = true;
    el.innerHTML = '<div class="nick-card">'
      + '<p class="nick-title">New group</p>'
      + '<input id="group-name" type="text" maxlength="32" placeholder="Group name" autocomplete="off" />'
      + '<p class="field-hint">Everyone in the group can send messages and add people.</p>'
      + '<div class="group-picks" id="group-picks"></div>'
      + '<div class="nick-actions"><button class="btn btn-ghost btn-sm" id="group-cancel">Cancel</button>'
      + '<button class="btn btn-primary btn-sm" id="group-create">Create</button></div>'
      + '</div>';
    document.body.appendChild(el);
    el.addEventListener('click', (e) => { if (e.target === el) el.hidden = true; });
    el.querySelector('#group-cancel').onclick = () => { el.hidden = true; };
    el.querySelector('#group-create').onclick = createGroup;
  }
  const friends = friendRows().map((f) => S.profiles.get(otherId(f))).filter(Boolean)
    .sort((a, b) => nameOf(a).localeCompare(nameOf(b)));
  document.getElementById('group-picks').innerHTML = friends.length
    ? friends.map((p) => '<label class="pick-row"><input type="checkbox" value="' + esc(p.id) + '">'
        + avatarHTML(p, 'av-34') + '<span class="pick-name">' + esc(nameOf(p)) + '</span></label>').join('')
    : '<p class="field-hint">Add a friend first, then you can put people in a group.</p>';
  document.getElementById('group-name').value = '';
  el.hidden = false;
  setTimeout(() => { const n = document.getElementById('group-name'); if (n) n.focus(); }, 60);
}

async function createGroup() {
  if (!S.me) return;
  const name = (document.getElementById('group-name').value || '').trim().slice(0, 32);
  const picks = [...document.querySelectorAll('#group-picks input:checked')].map((i) => i.value);
  if (!name) { toast('Give the group a name.'); return; }
  if (!picks.length) { toast('Pick at least one person.'); return; }
  const id = (crypto.randomUUID ? crypto.randomUUID() : 'g' + Date.now());
  const ins = await db.from('groups').insert({ id, name, emoji: '\ud83d\udc65', created_by: S.me.id });
  if (ins.error) { console.warn('hush: group insert', ins.error); toast('Could not create the group.'); return; }
  const rows = [S.me.id].concat(picks).map((uid) => ({ group_id: id, user_id: uid }));
  const mem = await db.from('group_members').insert(rows);
  if (mem.error) { console.warn('hush: group members', mem.error); toast('Could not add everyone.'); return; }
  document.getElementById('group-sheet').hidden = true;
  await loadGroups();
  renderChats();
  openGroup(id);
  toast('Group created');
}

async function openGroup(gid) {
  if (!groupById(gid)) return;
  S.activeGroup = gid;
  S.activePeer = null;
  openFromRow();
  markGroupSeen(gid);
  clearReply();
  await loadChannels(gid);
  renderThread();
  $('#thread').hidden = false;
  pinBottomSoon();
  renderChats();
}

function renderGroupThread() {
  const g = groupById(S.activeGroup);
  if (!g) { closeThread(); return; }
  const members = membersOf(g.id);
  $('#thread-av').innerHTML = GROUP_SVG;
  $('#thread-av').style.setProperty('--accent', '#6f7cff');
  $('#thread-name').textContent = groupName(g);
  const chan = activeChannel();
  $('#thread-handle').textContent = (chan ? '#' + chan.name + ' \u00b7 ' : '')
    + members.length + (members.length === 1 ? ' member' : ' members');
  const calls = document.querySelector('.thread-calls:not(.thread-gcalls)');
  if (calls) calls.style.display = 'none';
  ensureGroupCallButtons();
  renderChannelStrip();
  const gcalls = document.querySelector('.thread-gcalls');
  if (gcalls) gcalls.style.display = 'inline-flex';
  const all = groupMessagesOf(g.id).slice().sort((a, b) => new Date(a.created_at) - new Date(b.created_at));
  const msgs = chan ? all.filter((m) => m.channel_id === chan.id) : all;
  const st = { lastDay: '', lastSender: '', lastTime: 0 };
  const out = [];
  msgs.forEach((m) => out.push(oneBubble(m, st, { who: true })));
  if (!msgs.length) {
    const d = fmtDay(new Date().toISOString());
    out.push('<li class="day-sep">' + esc(d) + '</li>');
    st.lastDay = d;
  }
  $('#bubble-list').innerHTML = out.join('');
  S.sep = st;
  applyChatTheme();
  pinBottom();
}

async function sendGroupMessage(body) {
  const gid = S.activeGroup;
  if (!gid || !S.me) return;
  const replyTo = S.replyTo;
  const temp = { id: 'tmp-' + Date.now(), group_id: gid, sender: S.me.id, body, created_at: new Date().toISOString(), reply_to: replyTo || null };
  S.groupMessages.push(temp);
  const node = appendMessage(temp);
  if (replyTo) clearReply();
  renderChats();
  const chan = activeChannel();
  const row = { group_id: gid, sender: S.me.id, body, reply_to: replyTo || null };
  if (chan) row.channel_id = chan.id;
  const { data, error } = await db.from('group_messages').insert(row).select().single();
  if (error) {
    console.warn('hush: group message', error);
    S.groupMessages = S.groupMessages.filter((m) => m.id !== temp.id);
    if (node) node.remove();
    toast(error.message && /read-only|not part of this group|other roles/i.test(error.message)
      ? error.message : 'Message did not send.');
    return;
  }
  S.groupMessages = S.groupMessages.filter((m) => m.id !== temp.id);
  if (!S.groupMessages.some((m) => m.id === data.id)) S.groupMessages.push(data);
  if (node) {
    const dup = document.querySelector('#bubble-list [data-mid="' + data.id + '"]');
    if (dup && dup !== node) node.remove(); else { node.dataset.mid = data.id; node.classList.remove('is-sending'); }
  }
  sendFeedback();
}

/* --- channels: a group's rooms, the Discord idea in Hush's shape --- */
const CH_PIN_SVG = '<svg viewBox="0 0 24 24" width="12" height="12" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true"><path d="M12 21s6-5.4 6-10a6 6 0 1 0-12 0c0 4.6 6 10 6 10z"/><circle cx="12" cy="11" r="2"/></svg>';
const CH_TICK_SVG = '<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.5" aria-hidden="true"><path d="M4 12.5l5.5 5.5L20 7"/></svg>';
const CH_LOCK_SVG = '<svg viewBox="0 0 24 24" width="12" height="12" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true"><rect x="5" y="10" width="14" height="10" rx="2"/><path d="M8 10V7a4 4 0 0 1 8 0v3"/></svg>';
function channelsOf(gid) { return S.groupChannels.get(gid) || []; }

function activeChannel() {
  if (!S.activeGroup) return null;
  return channelsOf(S.activeGroup).find((c) => c.id === S.activeChannelId) || null;
}

async function loadChannels(gid, prefer) {
  const { data, error } = await db.rpc('group_channels_for', { p_group: gid });
  if (error) { console.warn('hush: channels', error); S.groupChannels.set(gid, []); S.activeChannelId = null; return []; }
  const list = Array.isArray(data) ? data : [];
  S.groupChannels.set(gid, list);
  const saved = prefer || localStorage.getItem('hush.channel.' + gid);
  const open = list.find((c) => c.id === saved && !c.locked) || list.find((c) => !c.locked) || list[0] || null;
  S.activeChannelId = open ? open.id : null;
  if (open) {
    localStorage.setItem('hush.channel.' + gid, open.id);
    await loadPins(open.id);
  }
  return list;
}

async function loadPins(channelId) {
  const { data, error } = await db.rpc('channel_pins', { p_channel: channelId });
  if (error) { console.warn('hush: pins', error); return; }
  S.channelPins.set(channelId, Array.isArray(data) ? data : []);
}

function bumpChannelCount(gid, channelId) {
  const c = channelsOf(gid).find((x) => x.id === channelId);
  if (c) c.messages = (c.messages || 0) + 1;
  renderChannelStrip();
}

function renderChannelStrip() {
  const strip = $('#channel-strip');
  if (!strip) return;
  if (!S.activeGroup) { strip.hidden = true; strip.innerHTML = ''; return; }
  const list = channelsOf(S.activeGroup);
  if (!list.length) { strip.hidden = true; strip.innerHTML = ''; return; }
  strip.hidden = false;
  strip.innerHTML = list.map((c) => '<button type="button" class="ch-chip'
      + (c.id === S.activeChannelId ? ' is-on' : '') + (c.locked ? ' is-locked' : '')
      + '" data-ch="' + esc(c.id) + '">'
      + (c.locked ? '<span class="ch-hash" aria-hidden="true">' + CH_LOCK_SVG + '</span>' : '<span class="ch-hash" aria-hidden="true">#</span>')
      + '<span class="ch-name">' + esc(c.name) + '</span>'
      + (c.pins ? '<span class="ch-pins">' + c.pins + '</span>' : '')
      + '</button>').join('')
    + '<button type="button" class="ch-add" data-ch-new="1" aria-label="New channel">+</button>';
  const on = strip.querySelector('.ch-chip.is-on');
  if (on) strip.scrollLeft = Math.max(0, on.offsetLeft - 40);
}

async function switchChannel(id) {
  const gid = S.activeGroup;
  const ch = channelsOf(gid).find((c) => c.id === id);
  if (!ch || ch.id === S.activeChannelId) return;
  if (ch.locked) { toast('That channel is for other roles.'); return; }
  S.activeChannelId = id;
  localStorage.setItem('hush.channel.' + gid, id);
  await loadPins(id);
  renderChannelStrip();
  renderThread();
  applyComposerState();
  pinBottomSoon();
}

async function groupPinToggle(mid) {
  const msg = S.groupMessages.find((m) => m.id === mid);
  if (!msg) return;
  const on = !!msg.pinned;
  const { error } = await db.rpc('message_pin', { p_message: mid, p_pinned: !on });
  if (error) { console.warn('hush: pin', error); toast(error.message || 'Could not pin that.'); return; }
  msg.pinned = !on;
  if (msg.channel_id) {
    await loadPins(msg.channel_id);
    const ch = channelsOf(S.activeGroup).find((c) => c.id === msg.channel_id);
    if (ch) ch.pins = (S.channelPins.get(msg.channel_id) || []).length;
  }
  toast(on ? 'Unpinned' : 'Pinned to this channel');
  renderThread();
}

function openGroupPinsSheet() {
  const ch = activeChannel();
  const rows = ch ? (S.channelPins.get(ch.id) || []) : [];
  const el = document.createElement('div');
  el.className = 'sheet sheet-tall';
  el.innerHTML = '<div class="sheet-panel"><p class="sheet-cap">Pinned in #' + esc(ch ? ch.name : '') + '</p>'
    + (rows.length
      ? rows.map((m) => '<div class="ch-row"><button class="sheet-opt ch-pick" type="button" data-jump="' + esc(m.id) + '">'
        + '<span class="marked-body">' + esc((m.body || 'Attachment').replace(/\s+/g, ' ').slice(0, 90)) + '</span></button>'
        + '<button class="ch-mini" type="button" data-unpin="' + esc(m.id) + '">Unpin</button></div>').join('')
      : '<p class="ch-empty">Nothing pinned in this channel yet. Press and hold a message to pin it.</p>')
    + '<button class="sheet-opt sheet-cancel" type="button" data-ch-cancel="1">Done</button></div>';
  document.body.appendChild(el);
  el.addEventListener('click', async (ev) => {
    if (ev.target === el || ev.target.closest('[data-ch-cancel]')) { el.remove(); return; }
    const un = ev.target.closest('[data-unpin]');
    if (un) { const id = un.getAttribute('data-unpin'); el.remove(); await groupPinToggle(id); return; }
    const j = ev.target.closest('[data-jump]');
    if (j) { const id = j.getAttribute('data-jump'); el.remove(); jumpToMessage(id); }
  });
}

/* Who may use a channel. The server rule is "no rows means everyone"; once a
   channel names roles, only those roles get in. So this is a list of roles to
   tick, and nothing ticked means the channel is open to the whole group. */
async function openChannelLockSheet(channelId, name) {
  const [{ data: catalog }, { data: current }] = await Promise.all([
    db.rpc('roles_catalog'),
    db.rpc('channel_perms', { p_channel: channelId })
  ]);
  const rows = Array.isArray(catalog) ? catalog : [];
  const allowed = new Set((Array.isArray(current) ? current : []).filter((r) => r.can_read).map((r) => r.role));
  const el = document.createElement('div');
  el.className = 'sheet sheet-tall';
  const paint = () => {
    el.innerHTML = '<div class="sheet-panel"><p class="sheet-cap">Who can use #' + esc(name) + '</p>'
      + '<p class="ch-empty">' + (allowed.size
        ? 'Only these roles get in. Everyone else cannot read or post here.'
        : 'Nobody ticked: everyone in this group can read and post here.') + '</p>'
      + rows.map((r) => '<button class="sheet-opt ch-pick' + (allowed.has(r.key) ? ' is-on' : '') + '" type="button" data-role="' + esc(r.key) + '">'
        + '<span class="ch-name">' + esc(r.label) + '</span>'
        + (allowed.has(r.key) ? '<span class="ch-tick" aria-hidden="true">' + CH_TICK_SVG + '</span>' : '') + '</button>').join('')
      + '<button class="sheet-opt sheet-cancel" type="button" data-ch-cancel="1">Done</button></div>';
  };
  paint();
  document.body.appendChild(el);
  el.addEventListener('click', async (ev) => {
    if (ev.target === el || ev.target.closest('[data-ch-cancel]')) {
      el.remove();
      await reloadChannels();
      return;
    }
    const b = ev.target.closest('[data-role]');
    if (!b) return;
    const role = b.getAttribute('data-role');
    const on = !allowed.has(role);
    const res = on
      ? await db.rpc('channel_perm_set', { p_channel: channelId, p_role: role, p_can_read: true, p_can_post: true })
      : await db.rpc('channel_perm_clear', { p_channel: channelId, p_role: role });
    if (res.error) { console.warn('hush: lock', res.error); toast(res.error.message || 'Could not change that.'); return; }
    if (on) allowed.add(role); else allowed.delete(role);
    paint();
  });
}

function confirmSheet(title, note, onYes) {
  const el = document.createElement('div');
  el.className = 'sheet';
  el.innerHTML = '<div class="sheet-panel"><p class="sheet-cap">' + esc(title) + '</p>'
    + (note ? '<p class="sheet-note">' + esc(note) + '</p>' : '')
    + '<button class="sheet-opt sheet-danger" type="button" data-yes="1">Delete</button>'
    + '<button class="sheet-opt sheet-cancel" type="button" data-no="1">Cancel</button></div>';
  document.body.appendChild(el);
  el.addEventListener('click', (ev) => {
    if (ev.target.closest('[data-yes]')) { el.remove(); onYes(); return; }
    if (ev.target === el || ev.target.closest('[data-no]')) el.remove();
  });
}

function channelAsk(title, value, onOk) {
  const el = document.createElement('div');
  el.className = 'sheet';
  el.innerHTML = '<div class="sheet-panel"><p class="sheet-cap">' + esc(title) + '</p>'
    + '<input class="sheet-input" id="ch-input" maxlength="24" autocomplete="off" spellcheck="false" value="' + esc(value || '') + '">'
    + '<button class="sheet-opt" type="button" data-ch-ok="1">Save</button>'
    + '<button class="sheet-opt sheet-cancel" type="button" data-ch-cancel="1">Cancel</button></div>';
  document.body.appendChild(el);
  const input = el.querySelector('#ch-input');
  input.focus();
  const go = async () => {
    const v = input.value.trim();
    if (!v) { toast('Give the channel a name.'); return; }
    el.remove();
    await onOk(v);
  };
  el.addEventListener('click', (ev) => {
    if (ev.target === el || ev.target.closest('[data-ch-cancel]')) { el.remove(); return; }
    if (ev.target.closest('[data-ch-ok]')) go();
  });
  input.addEventListener('keydown', (ev) => { if (ev.key === 'Enter') { ev.preventDefault(); go(); } });
}

async function reloadChannels(prefer) {
  const gid = S.activeGroup;
  await loadChannels(gid, prefer);
  renderChannelStrip();
  if (!$('#thread').hidden) renderThread();
}

function openChannelSheet() {
  const gid = S.activeGroup;
  if (!gid) return;
  const list = channelsOf(gid);
  const el = document.createElement('div');
  el.className = 'sheet';
  el.innerHTML = '<div class="sheet-panel"><p class="sheet-cap">Channels</p>'
    + list.map((c) => '<div class="ch-row"><button class="sheet-opt ch-pick" type="button" data-ch-open="' + esc(c.id) + '">'
      + (c.locked ? CH_LOCK_SVG + ' ' : '# ') + esc(c.name) + '</button>'
      + '<button class="ch-mini" type="button" data-ch-rename="' + esc(c.id) + '">Rename</button>'
      + '<button class="ch-mini" type="button" data-ch-lock="' + esc(c.id) + '">Who</button>'
      + (list.length > 1 ? '<button class="ch-mini" type="button" data-ch-del="' + esc(c.id) + '">Delete</button>' : '')
      + '</div>').join('')
    + '<button class="sheet-opt" type="button" data-ch-new="1">+ New channel</button>'
    + '<button class="sheet-opt sheet-cancel" type="button" data-ch-cancel="1">Done</button></div>';
  document.body.appendChild(el);
  el.addEventListener('click', async (ev) => {
    if (ev.target === el || ev.target.closest('[data-ch-cancel]')) { el.remove(); return; }
    if (ev.target.closest('[data-ch-new]')) {
      el.remove();
      channelAsk('New channel', '', async (name) => {
        const { data, error } = await db.rpc('channel_create', { p_group: gid, p_name: name, p_kind: 'text' });
        if (error) { console.warn('hush: channel', error); toast(error.message || 'Could not create that channel.'); return; }
        await reloadChannels(data);
        toast('#' + name.toLowerCase().replace(/\s+/g, '-') + ' created');
      });
      return;
    }
    const open = ev.target.closest('[data-ch-open]');
    if (open) { const id = open.getAttribute('data-ch-open'); el.remove(); await switchChannel(id); return; }
    const lock = ev.target.closest('[data-ch-lock]');
    if (lock) {
      const id = lock.getAttribute('data-ch-lock');
      const c = list.find((x) => x.id === id);
      el.remove();
      openChannelLockSheet(id, c ? c.name : '');
      return;
    }
    const ren = ev.target.closest('[data-ch-rename]');
    if (ren) {
      const id = ren.getAttribute('data-ch-rename');
      const c = list.find((x) => x.id === id);
      el.remove();
      channelAsk('Rename channel', c ? c.name : '', async (name) => {
        const { error } = await db.rpc('channel_rename', { p_channel: id, p_name: name });
        if (error) { console.warn('hush: rename', error); toast(error.message || 'Could not rename that.'); return; }
        await reloadChannels(id);
        toast('Renamed');
      });
      return;
    }
    const del = ev.target.closest('[data-ch-del]');
    if (del) {
      const id = del.getAttribute('data-ch-del');
      const c = list.find((x) => x.id === id);
      el.remove();
      confirmSheet('Delete #' + (c ? c.name : '') + '?', 'Its messages move to the first channel. Nothing is lost.', async () => {
        const { error } = await db.rpc('channel_delete', { p_channel: id });
        if (error) { console.warn('hush: delete channel', error); toast(error.message || 'Could not delete that.'); return; }
        await reloadChannels();
        toast('Channel deleted');
      });
    }
  });
}

function openGroupInfo() {
  const g = groupById(S.activeGroup);
  if (!g) return;
  let el = document.getElementById('group-info');
  if (!el) {
    el = document.createElement('div');
    el.id = 'group-info';
    el.className = 'overlay nick';
    el.hidden = true;
    el.innerHTML = '<div class="nick-card">'
      + '<p class="nick-title" id="gi-name"></p>'
      + '<div class="gi-members" id="gi-members"></div>'
      + '<div class="gi-call"><button class="btn btn-primary btn-sm" id="gi-call-audio">Voice call</button>'
      + '<button class="btn btn-ghost btn-sm" id="gi-call-video">Video call</button></div>'
      + '<div class="nick-actions"><button class="btn btn-ghost btn-sm" id="gi-leave">Leave group</button>'
      + '<button class="btn btn-primary btn-sm" id="gi-close">Done</button></div>'
      + '</div>';
    document.body.appendChild(el);
    el.addEventListener('click', (e) => { if (e.target === el) el.hidden = true; });
    el.querySelector('#gi-close').onclick = () => { el.hidden = true; };
    el.querySelector('#gi-leave').onclick = leaveGroup;
    /* the header's two icons were the only way in and nobody found them, so the
       member list carries the same two buttons, spelled out */
    el.querySelector('#gi-call-audio').onclick = () => { el.hidden = true; startGroupCall('audio'); };
    el.querySelector('#gi-call-video').onclick = () => { el.hidden = true; startGroupCall('video'); };
    el.querySelector('#gi-members').addEventListener('click', (e) => {
      const b = e.target.closest('[data-gadd]');
      if (b) addToGroup(b.dataset.gadd);
    });
  }
  const ids = membersOf(g.id);
  const inGroup = new Set(ids);
  const members = ids.map((id) => S.profiles.get(id)).filter(Boolean);
  const addable = friendRows().map((f) => S.profiles.get(otherId(f))).filter((p) => p && !inGroup.has(p.id));
  document.getElementById('gi-name').textContent = groupName(g);
  document.getElementById('gi-members').innerHTML =
    members.map((p) => '<div class="gi-row">' + avatarHTML(p, 'av-34') + '<span>' + esc(nameOf(p)) + (p.id === S.me.id ? ' (you)' : '') + '</span></div>').join('')
    + (addable.length
      ? '<p class="field-hint" style="margin-top:12px">Add someone</p>'
        + addable.map((p) => '<button class="gi-row gi-add" data-gadd="' + esc(p.id) + '">' + avatarHTML(p, 'av-34')
            + '<span>' + esc(nameOf(p)) + '</span><b>Add</b></button>').join('')
      : '');
  el.hidden = false;
}

async function addToGroup(uid) {
  const gid = S.activeGroup;
  if (!gid || !uid) return;
  const { error } = await db.from('group_members').insert({ group_id: gid, user_id: uid });
  if (error) { console.warn('hush: group add', error); toast('Could not add them.'); return; }
  await loadGroups();
  renderChats();
  if (S.activeGroup) renderThread();
  openGroupInfo();
  toast('Added to the group');
}

async function leaveGroup() {
  const gid = S.activeGroup;
  if (!gid || !S.me) return;
  const { error } = await db.rpc('leave_group', { gid: gid });
  if (error) { toast('Could not leave the group.'); return; }
  const info = document.getElementById('group-info');
  if (info) info.hidden = true;
  await loadGroups();
  closeThread();
  renderChats();
  toast('Left the group');
}

function showGroupBanner(m) {
  const g = groupById(m.group_id);
  if (!g || !S.me) return;
  let el = document.getElementById('msg-banner');
  if (!el) return;
  const p = S.profiles.get(m.sender) || { id: m.sender, username: 'someone' };
  const preview = m.attachment_type === 'image' ? '\ud83d\udcf7 Photo'
    : m.attachment_type === 'video' ? '\ud83c\udfac Video'
    : m.attachment_type === 'audio' ? '\ud83c\udfa4 Voice note'
    : (m.body || '').replace(/\s+/g, ' ').slice(0, 70);
  el.dataset.from = '';
  el.dataset.group = g.id;
  el.innerHTML = groupAvatarHTML(g, 'av-34')
    + '<span class="mb-main"><b>' + esc(groupName(g)) + '</b><i>' + esc(nameOf(p) + ': ' + preview) + '</i></span>';
  el.hidden = false;
  clearTimeout(notifTimer);
  notifTimer = setTimeout(() => { if (el) el.hidden = true; }, 5000);
}

/* ---------------- videos: a full screen feed you swipe through ---------------- */
const SOUND_KEY = 'hush.feedSound';

function soundOn() {
  try { return localStorage.getItem(SOUND_KEY) !== 'off'; } catch { return true; }
}

function setSound(on) {
  try { localStorage.setItem(SOUND_KEY, on ? 'on' : 'off'); } catch {}
  applyFeedSound();
}

function applyFeedSound() {
  const on = soundOn();
  document.querySelectorAll('#video-feed video').forEach((v) => {
    v.muted = !on;
    const b = v.parentElement && v.parentElement.querySelector('[data-sound]');
    if (b) b.textContent = v.muted ? '\ud83d\udd07' : '\ud83d\udd0a';
  });
}

async function loadVideos() {
  if (!S.me) return;
  const { data, error } = await db.from('videos').select('*').order('created_at', { ascending: false }).limit(60);
  S.videos = error ? [] : (data || []);
  const ids = [...new Set(S.videos.map((v) => v.owner))].filter((id) => !S.profiles.has(id));
  if (ids.length) {
    const res = await db.from('profiles').select('*').in('id', ids);
    if (!res.error) (res.data || []).forEach((p) => S.profiles.set(p.id, p));
  }
  await loadVideoStats();
}

/* ---- likes, saves and shares ---- */
function vstat(id) {
  let s = S.videoStats.get(id);
  if (!s) { s = { likes: 0, saves: 0, shares: 0, liked: false, saved: false }; S.videoStats.set(id, s); }
  return s;
}

async function loadVideoStats() {
  const out = new Map();
  const ids = (S.videos || []).map((v) => v.id);
  ids.forEach((id) => out.set(id, { likes: 0, saves: 0, shares: 0, liked: false, saved: false }));
  S.videoStats = out;
  if (!ids.length || !S.me) return;
  const [lk, sv, sh] = await Promise.all([
    db.from('video_likes').select('video_id,user_id').in('video_id', ids),
    db.from('video_saves').select('video_id,user_id').in('video_id', ids),
    db.from('video_shares').select('video_id').in('video_id', ids)
  ]);
  (lk.data || []).forEach((r) => { const s = out.get(r.video_id); if (!s) return; s.likes++; if (r.user_id === S.me.id) s.liked = true; });
  (sv.data || []).forEach((r) => { const s = out.get(r.video_id); if (!s) return; s.saves++; if (r.user_id === S.me.id) s.saved = true; });
  (sh.data || []).forEach((r) => { const s = out.get(r.video_id); if (s) s.shares++; });
}

function railHTML(id) {
  const s = vstat(id);
  return '<div class="video-rail" data-rail="' + esc(id) + '">'
    + '<button class="rail-btn' + (s.liked ? ' is-on' : '') + '" data-like="' + esc(id) + '" aria-label="Like">'
    + '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 20s-7-4.6-7-9.4A4.1 4.1 0 0 1 12 7.6a4.1 4.1 0 0 1 7 3c0 4.8-7 9.4-7 9.4z"/></svg>'
    + '<span>' + (s.likes || '') + '</span></button>'
    + '<button class="rail-btn' + (s.saved ? ' is-on' : '') + '" data-save="' + esc(id) + '" aria-label="Save">'
    + '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M7 4h10v16l-5-3.6L7 20z"/></svg>'
    + '<span>' + (s.saves || '') + '</span></button>'
    + '<button class="rail-btn" data-share="' + esc(id) + '" aria-label="Share">'
    + '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 12l16-7-6 16-3-6-7-3z"/></svg>'
    + '<span>' + (s.shares || '') + '</span></button>'
    + '<button class="rail-btn" data-report="' + esc(id) + '" aria-label="Report">'
    + '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 3v18"/><path d="M6 4h11l-1.6 4L17 12H6z"/></svg>'
    + '<span></span></button>'
    + '</div>';
}

function paintRail(id) {
  const rail = document.querySelector('[data-rail="' + id + '"]');
  if (!rail) return;
  const s = vstat(id);
  const like = rail.querySelector('[data-like]');
  const save = rail.querySelector('[data-save]');
  const share = rail.querySelector('[data-share]');
  if (like) { like.classList.toggle('is-on', s.liked); like.querySelector('span').textContent = s.likes || ''; }
  if (save) { save.classList.toggle('is-on', s.saved); save.querySelector('span').textContent = s.saves || ''; }
  if (share) share.querySelector('span').textContent = s.shares || '';
}

async function reportVideo(id) {
  if (!S.me || !id) return;
  const { error } = await db.from('reports').insert({ reporter: S.me.id, video_id: id, reason: 'video' });
  if (error) {
    if (String(error.code) === '23505') toast('You already reported this one.');
    else toast('Could not send the report.');
    return;
  }
  toast('Reported. Thanks for flagging it.');
}

async function toggleVideoLike(id) {
  const s = vstat(id);
  const on = !s.liked;
  s.liked = on; s.likes = Math.max(0, s.likes + (on ? 1 : -1));
  paintRail(id);
  const q = on
    ? db.from('video_likes').insert({ video_id: id, user_id: S.me.id })
    : db.from('video_likes').delete().eq('video_id', id).eq('user_id', S.me.id);
  const { error } = await q;
  if (error) {
    console.warn('hush: like', error);
    s.liked = !on; s.likes = Math.max(0, s.likes + (on ? -1 : 1));
    paintRail(id);
    toast('Could not do that.');
    return;
  }
  if (on && navigator.vibrate) { try { navigator.vibrate(8); } catch {} }
}

async function toggleVideoSave(id) {
  const s = vstat(id);
  const on = !s.saved;
  s.saved = on; s.saves = Math.max(0, s.saves + (on ? 1 : -1));
  paintRail(id);
  const q = on
    ? db.from('video_saves').insert({ video_id: id, user_id: S.me.id })
    : db.from('video_saves').delete().eq('video_id', id).eq('user_id', S.me.id);
  const { error } = await q;
  if (error) {
    console.warn('hush: save', error);
    s.saved = !on; s.saves = Math.max(0, s.saves + (on ? -1 : 1));
    paintRail(id);
    toast('Could not do that.');
    return;
  }
  toast(on ? 'Saved' : 'Removed from saved');
}

/* ---- share a video into a chat ---- */
function openShare(videoId) {
  let el = document.getElementById('share-sheet');
  if (!el) {
    el = document.createElement('div');
    el.id = 'share-sheet';
    el.className = 'overlay thread settings-sheet';
    el.hidden = true;
    el.innerHTML = '<header class="thread-bar"><button class="icon-btn" id="share-close" aria-label="Close">'
      + '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M15 5l-7 7 7 7"/></svg></button>'
      + '<span class="sheet-title">Send to</span></header><div class="scroll" id="share-body"></div>';
    document.body.appendChild(el);
    el.querySelector('#share-close').onclick = () => { el.hidden = true; };
  }
  S.shareVideoId = videoId;
  const body = el.querySelector('#share-body');
  const friends = friendRows().map((f) => S.profiles.get(otherId(f))).filter(Boolean);
  body.innerHTML = friends.length
    ? '<ul class="rows">' + friends.map((p) => '<li class="row"><button class="row-main share-to" data-share-to="' + esc(p.id) + '">'
        + avatarHTML(p, 'av-46') + '<span class="row-text"><span class="row-name">' + nameWithBadge(p) + '</span>'
        + '<span class="row-sub">@' + esc(p.username || '') + '</span></span></button></li>').join('') + '</ul>'
    : '<p class="hint-block">Add a friend first and the video can go straight into a chat.</p>';
  body.querySelectorAll('[data-share-to]').forEach((b) => {
    b.onclick = () => shareVideoTo(videoId, b.getAttribute('data-share-to'));
  });
  el.hidden = false;
}

async function shareVideoTo(videoId, friendId) {
  const v = (S.videos || []).find((x) => x.id === videoId);
  if (!v || !S.me) return;
  const owner = S.profiles.get(v.owner);
  const { error } = await db.from('messages').insert({
    sender: S.me.id,
    recipient: friendId,
    body: v.caption || null,
    attachment_url: v.video_url,
    attachment_type: 'video',
    attachment_meta: { shared_video: videoId, from: owner ? owner.username : '' }
  });
  if (error) { console.warn('hush: share', error); toast('Could not share that.'); return; }
  await db.from('video_shares').insert({ video_id: videoId, user_id: S.me.id });
  const s = vstat(videoId); s.shares += 1; paintRail(videoId);
  const el = document.getElementById('share-sheet');
  if (el) el.hidden = true;
  const p = S.profiles.get(friendId);
  toast('Sent to ' + (p ? nameOf(p) : 'your friend'));
}

function pauseFeedVideos() {
  document.querySelectorAll('#video-feed video').forEach((v) => { try { v.pause(); } catch {} });
}

let feedObserver = null;
function renderVideos() {
  const feed = $('#video-feed');
  if (!feed) return;
  const rank = (v) => (v.featured ? 2 : 0) + (v.pinned ? 1 : 0);
  const list = [...(S.videos || [])].sort((a, b) => rank(b) - rank(a));
  const empty = $('#video-empty');
  if (empty) empty.hidden = list.length > 0;
  feed.innerHTML = list.map((v) => {
    const p = S.profiles.get(v.owner) || { id: v.owner, username: 'someone' };
    const aud = (v.audience && v.audience !== 'everyone' && S.me && v.owner === S.me.id)
      ? '<span class="video-aud">' + (v.audience === 'only_me' ? 'Only me' : 'Friends') + '</span>' : '';
    return '<div class="video-slide" data-vid="' + esc(v.id) + '">'
      + '<video src="' + esc(v.video_url) + '" playsinline webkit-playsinline loop' + (soundOn() ? '' : ' muted') + ' preload="metadata"'
      + (v.poster_url ? ' poster="' + esc(v.poster_url) + '"' : '') + '></video>'
      + aud
      + (v.featured ? '<span class="video-feat">FEATURED</span>' : '')
      + (v.pinned ? '<span class="video-pin">Pinned</span>' : '')
      + '<div class="video-meta"><b>@' + esc(p.username) + '</b>' + ownerBadge(p)
      + (v.caption ? '<span>' + esc(v.caption) + '</span>' : '') + '</div>'
      + railHTML(v.id)
      + '<button class="video-sound" data-sound="' + esc(v.id) + '" aria-label="Sound">\ud83d\udd07</button>'
      + '</div>';
  }).join('');
  wireFeed();
}

function unlockFeedSound() {
  if (!soundOn()) return;
  const v = document.querySelector('#video-feed video');
  if (!v) return;
  if (v.muted) { v.muted = false; applyFeedSound(); }
  /* if the browser still refuses sound, keep the picture running silently */
  v.play().catch(() => {
    v.muted = true;
    const btn = v.parentElement && v.parentElement.querySelector('[data-sound]');
    if (btn) btn.textContent = '\ud83d\udd07';
    v.play().catch(() => {});
  });
}

function wireFeed() {
  const feed = $('#video-feed');
  if (!feed) return;
  if (feedObserver) { feedObserver.disconnect(); feedObserver = null; }
  if (!('IntersectionObserver' in window)) return;
  feedObserver = new IntersectionObserver((entries) => {
    entries.forEach((e) => {
      const v = e.target.querySelector('video');
      if (!v) return;
      if (e.isIntersecting && e.intersectionRatio >= 0.6) {
        /* try with sound; if the browser blocks unmuted autoplay (iOS does until a
           gesture) fall back to silent playback so the video still runs */
        v.play().catch(() => {
          v.muted = true;
          const btn = v.parentElement && v.parentElement.querySelector('[data-sound]');
          if (btn) btn.textContent = '\ud83d\udd07';
          v.play().catch(() => {});
        });
      } else v.pause();
    });
  }, { root: feed, threshold: [0, 0.6, 1] });
  feed.querySelectorAll('.video-slide').forEach((sl) => feedObserver.observe(sl));
  feed.querySelectorAll('[data-sound]').forEach((b) => {
    b.onclick = (e) => {
      e.stopPropagation();
      const sl = b.closest('.video-slide');
      const v = sl && sl.querySelector('video');
      if (!v) return;
      v.muted = !v.muted;
      b.textContent = v.muted ? '\ud83d\udd07' : '\ud83d\udd0a';
      try { localStorage.setItem(SOUND_KEY, v.muted ? 'off' : 'on'); } catch {}
      if (!v.muted) v.play().catch(() => {});
    };
  });
  feed.querySelectorAll('[data-like]').forEach((b) => {
    b.onclick = (e) => { e.stopPropagation(); toggleVideoLike(b.getAttribute('data-like')); };
  });
  feed.querySelectorAll('[data-save]').forEach((b) => {
    b.onclick = (e) => { e.stopPropagation(); toggleVideoSave(b.getAttribute('data-save')); };
  });
  feed.querySelectorAll('[data-share]').forEach((b) => {
    b.onclick = (e) => { e.stopPropagation(); openShare(b.getAttribute('data-share')); };
  });
  feed.querySelectorAll('video').forEach((v) => {
    let lastTap = 0;
    v.onclick = () => {
      const now = Date.now();
      if (now - lastTap < 300) {
        /* double tap likes it, like every other video app */
        lastTap = 0;
        const sl = v.closest('.video-slide');
        if (sl) toggleVideoLike(sl.getAttribute('data-vid'));
        return;
      }
      lastTap = now;
      setTimeout(() => {
        if (lastTap !== now) return;
        if (v.muted && soundOn()) { unlockFeedSound(); return; }
        if (v.paused) v.play().catch(() => {}); else v.pause();
      }, 260);
    };
  });
  feed.onpointerdown = () => unlockFeedSound();
}

/* ---- posting: caption and who gets to see it ---- */
let postDraft = null;

function closePostSheet() {
  const el = document.getElementById('post-sheet');
  if (el) el.hidden = true;
  if (postDraft && postDraft.url) { try { URL.revokeObjectURL(postDraft.url); } catch {} }
  postDraft = null;
}

function openPostSheet(file) {
  if (!file || !S.me) return;
  if (!/^video\//.test(file.type)) { toast('Pick a video file.'); return; }
  const capMb = isOwner(S.me) ? 200 : 40;
  if (file.size > capMb * 1024 * 1024) { toast('That video is over ' + capMb + 'MB.'); return; }
  closePostSheet();
  postDraft = { file, caption: '', audience: 'everyone', url: URL.createObjectURL(file) };
  let el = document.getElementById('post-sheet');
  if (!el) {
    el = document.createElement('div');
    el.id = 'post-sheet';
    el.className = 'overlay thread post-sheet';
    document.body.appendChild(el);
  }
  el.innerHTML = '<header class="thread-bar">'
    + '<button class="icon-btn" id="post-cancel" aria-label="Cancel">'
    + '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 6l12 12M18 6L6 18"/></svg></button>'
    + '<span class="sheet-title">New post</span>'
    + '<button class="mini is-primary" id="post-go">Post</button></header>'
    + '<div class="scroll">'
    + '<div class="post-preview"><video src="' + postDraft.url + '" muted playsinline loop autoplay></video></div>'
    + '<textarea id="post-caption" maxlength="150" rows="2" placeholder="Write a caption\u2026"></textarea>'
    + '<p class="post-label">Who can see this</p>'
    + '<div class="post-aud-row" id="post-aud-row">'
    + '<button class="aud-chip is-on" data-aud="everyone">Everyone</button>'
    + '<button class="aud-chip" data-aud="friends">Friends</button>'
    + '<button class="aud-chip" data-aud="only_me">Only me</button>'
    + '</div>'
    + '<p class="hint-block">Everyone on Hush, just your friends, or nobody but you.</p>'
    + '</div>';
  el.hidden = false;
  el.querySelector('#post-cancel').onclick = closePostSheet;
  el.querySelectorAll('[data-aud]').forEach((b) => {
    b.onclick = () => {
      postDraft.audience = b.getAttribute('data-aud');
      el.querySelectorAll('[data-aud]').forEach((x) => x.classList.toggle('is-on', x === b));
    };
  });
  const cap = el.querySelector('#post-caption');
  cap.oninput = () => { postDraft.caption = cap.value.slice(0, 150); };
  el.querySelector('#post-go').onclick = () => submitPost(el);
}

async function submitPost(el) {
  if (!postDraft || !S.me) return;
  const go = el.querySelector('#post-go');
  const capEl = el.querySelector('#post-caption');
  const caption = (capEl ? capEl.value : postDraft.caption || '').trim().slice(0, 150);
  const audience = postDraft.audience || 'everyone';
  const file = postDraft.file;
  go.disabled = true; go.textContent = 'Posting';
  try {
    const blob = new Blob([await file.arrayBuffer()], { type: file.type || 'video/mp4' });
    const path = S.me.id + '/reel-' + Date.now() + '.' + extFor(blob.type || file.type);
    const url = await uploadMedia(path, blob);
    const { error } = await db.from('videos').insert({ owner: S.me.id, video_url: url, caption: caption || null, audience });
    if (error) { console.warn('hush: video post', error); toast('Could not post that.'); go.disabled = false; go.textContent = 'Post'; return; }
    closePostSheet();
    await loadVideos();
    await loadMyVideos();
    renderVideos();
    renderPostedVideos();
    toast(audience === 'everyone' ? 'Posted' : audience === 'friends' ? 'Posted for friends' : 'Posted, only you can see it');
  } catch (err) {
    console.warn('hush: video failed', err);
    toast('Could not post that.');
    go.disabled = false; go.textContent = 'Post';
  }
}

/* ---- your own posts, on the You tab ---- */
async function loadMyVideos() {
  if (!S.me) { S.myVideos = []; return; }
  const { data } = await db.from('videos').select('*').eq('owner', S.me.id).order('created_at', { ascending: false });
  S.myVideos = data || [];
}

function renderPostedVideos() {
  const grid = $('#posted-grid');
  if (!grid) return;
  const list = S.myVideos || [];
  const empty = $('#posted-empty');
  if (empty) empty.hidden = list.length > 0;
  grid.innerHTML = list.map((v) => '<div class="posted-tile" data-open-video="' + esc(v.id) + '">'
    + '<video src="' + esc(v.video_url) + '" muted playsinline preload="metadata"></video>'
    + (v.audience && v.audience !== 'everyone'
        ? '<span class="posted-aud">' + (v.audience === 'only_me' ? 'Only me' : 'Friends') + '</span>' : '')
    + '<button class="posted-x" data-del-video="' + esc(v.id) + '" aria-label="Remove video">\u2715</button>'
    + '</div>').join('')
    + '<button class="posted-tile posted-add" id="posted-tile-add" aria-label="Add a video"><span>+</span></button>';
  grid.onclick = (e) => {
    const del = e.target.closest('[data-del-video]');
    if (del) { e.stopPropagation(); deleteVideo(del.getAttribute('data-del-video')); return; }
    if (e.target.closest('#posted-tile-add')) { const i = $('#posted-input'); i.value = ''; i.click(); return; }
    const tile = e.target.closest('[data-open-video]');
    if (tile) openVideoViewer(tile.getAttribute('data-open-video'));
  };
}

function audChipHTML(value, current, label) {
  return '<button class="aud-chip' + (value === (current || 'everyone') ? ' is-on' : '') + '" data-vv-aud="' + value + '">' + label + '</button>';
}

async function setVideoAudience(id, aud) {
  if (!S.me) return;
  const { error } = await db.from('videos').update({ audience: aud }).eq('id', id).eq('owner', S.me.id);
  if (error) { console.warn('hush: audience', error); toast('Could not change that.'); return; }
  const mine = (S.myVideos || []).find((x) => x.id === id);
  if (mine) mine.audience = aud;
  const feedCopy = (S.videos || []).find((x) => x.id === id);
  if (feedCopy) feedCopy.audience = aud;
  renderPostedVideos();
  renderVideos();
  toast(aud === 'everyone' ? 'Everyone on Hush can see it now'
    : aud === 'friends' ? 'Only your friends can see it now' : 'Only you can see it now');
}

function openVideoViewer(id) {
  const v = (S.myVideos || []).find((x) => x.id === id) || (S.videos || []).find((x) => x.id === id);
  if (!v) return;
  let el = document.getElementById('video-viewer');
  if (!el) {
    el = document.createElement('div');
    el.id = 'video-viewer';
    el.className = 'overlay thread post-sheet';
    document.body.appendChild(el);
  }
  el.innerHTML = '<header class="thread-bar">'
    + '<button class="icon-btn" id="vv-close" aria-label="Close">'
    + '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M15 5l-7 7 7 7"/></svg></button>'
    + '<span class="sheet-title">Your post</span>'
    + (isOwner(S.me) ? '<button class="mini" id="vv-feat">' + (v.featured ? 'Unfeature' : 'Feature') + '</button>' : '')
    + (isOwner(S.me) ? '<button class="mini" id="vv-pin">' + (v.pinned ? 'Unpin' : 'Pin') + '</button>' : '')
    + '<button class="mini" id="vv-del">Remove</button></header>'
    + '<div class="scroll">'
    + '<div class="post-preview"><video src="' + esc(v.video_url) + '" playsinline controls autoplay loop></video></div>'
    + (v.caption ? '<p class="vv-cap">' + esc(v.caption) + '</p>' : '')
    + '<p class="post-label">Who can see this</p>'
    + '<div class="post-aud-row" id="vv-aud">'
    + audChipHTML('everyone', v.audience, 'Everyone')
    + audChipHTML('friends', v.audience, 'Friends')
    + audChipHTML('only_me', v.audience, 'Only me')
    + '</div>'
    + '<p class="hint-block">Change it any time. It takes effect straight away.</p>'
    + '</div>';
  el.hidden = false;
  el.querySelector('#vv-close').onclick = () => {
    const vid = el.querySelector('video'); if (vid) vid.pause();
    el.hidden = true;
  };
  el.querySelectorAll('[data-vv-aud]').forEach((b) => {
    b.onclick = async () => {
      const aud = b.getAttribute('data-vv-aud');
      el.querySelectorAll('[data-vv-aud]').forEach((x) => x.classList.toggle('is-on', x === b));
      await setVideoAudience(id, aud);
    };
  });
  const featBtn = el.querySelector('#vv-feat');
  if (featBtn) featBtn.onclick = () => { el.hidden = true; toggleFeatured(id); };
  const pinBtn = el.querySelector('#vv-pin');
  if (pinBtn) pinBtn.onclick = () => { el.hidden = true; toggleVideoPin(id); };
  el.querySelector('#vv-del').onclick = () => {
    const vid = el.querySelector('video'); if (vid) vid.pause();
    el.hidden = true;
    deleteVideo(id);
  };
}

async function toggleFeatured(id) {
  const v = (S.myVideos || []).find((x) => x.id === id) || (S.videos || []).find((x) => x.id === id);
  if (!v) return;
  const next = !v.featured;
  const { error } = await db.rpc('owner_set_featured', { vid: id, on_: next });
  if (error) { console.warn('hush: feature', error); toast('Could not feature that.'); return; }
  const a = (S.myVideos || []).find((x) => x.id === id); if (a) a.featured = next;
  const b = (S.videos || []).find((x) => x.id === id); if (b) b.featured = next;
  renderPostedVideos();
  renderVideos();
  toast(next ? 'Featured at the top of the feed' : 'No longer featured');
}

/* ---- owner shouts: announcement bar and full screen wave ---- */
async function loadShouts() {
  try {
    const { data } = await db.from('owner_shouts').select('*').eq('active', true).order('created_at', { ascending: false }).limit(10);
    const rows = data || [];
    S.notice = rows.find((r) => r.kind === 'notice') || null;
    const wave = rows.find((r) => r.kind === 'wave');
    renderNotice();
    if (wave) maybeWave(wave);
  } catch (err) { console.warn('hush: shouts', err); }
}

function renderNotice() {
  const bar = document.getElementById('notice-bar');
  if (!bar) return;
  if (!S.notice || !S.notice.body) { bar.hidden = true; bar.innerHTML = ''; return; }
  bar.hidden = false;
  bar.innerHTML = '<span class="notice-crown">\ud83d\udc51</span><span>' + esc(S.notice.body) + '</span>';
}

function maybeWave(w) {
  let last = 0;
  try { last = Number(localStorage.getItem('hush.lastWave') || 0); } catch {}
  const t = new Date(w.created_at).getTime();
  if (!t || t <= last) return;
  if (Date.now() - t > 180000) return;
  try { localStorage.setItem('hush.lastWave', String(t)); } catch {}
  showWave();
}

function showWave() {
  let el = document.getElementById('wave');
  if (!el) { el = document.createElement('div'); el.id = 'wave'; document.body.appendChild(el); }
  el.innerHTML = '<div class="wave-band"></div><div class="wave-text"><span>\ud83d\udc51</span>THE OWNER IS HERE</div>';
  el.hidden = false;
  el.classList.remove('is-on');
  void el.offsetWidth;
  el.classList.add('is-on');
  if (navigator.vibrate) { try { navigator.vibrate([14, 40, 14]); } catch {} }
  setTimeout(() => { el.hidden = true; el.classList.remove('is-on'); }, 4300);
}

async function sendShout(kind, body) {
  if (!isOwner(S.me)) return;
  const { error } = await db.from('owner_shouts').insert({ kind: kind, body: body || null });
  if (error) { console.warn('hush: shout', error); toast('Could not send that.'); return; }
  await loadShouts();
  if (kind === 'wave') showWave();
  toast(kind === 'wave' ? 'Wave sent' : 'Announcement posted');
}

async function clearNotice() {
  if (!isOwner(S.me) || !S.notice) { toast('Nothing to clear.'); return; }
  const { error } = await db.from('owner_shouts').update({ active: false }).eq('id', S.notice.id);
  if (error) { toast('Could not clear that.'); return; }
  S.notice = null;
  renderNotice();
  toast('Announcement cleared');
}

function openShoutSheet() {
  let el = document.getElementById('shout-sheet');
  if (!el) {
    el = document.createElement('div');
    el.id = 'shout-sheet';
    el.className = 'overlay thread post-sheet';
    document.body.appendChild(el);
  }
  el.innerHTML = '<header class="thread-bar"><button class="icon-btn" id="sh-cancel" aria-label="Cancel">'
    + '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 6l12 12M18 6L6 18"/></svg></button>'
    + '<span class="sheet-title">Announcement</span>'
    + '<button class="mini is-primary" id="sh-go">Post</button></header>'
    + '<div class="scroll"><p class="post-label">Shows at the top of everyone\u2019s Chats screen</p>'
    + '<textarea id="sh-body" maxlength="120" rows="2" placeholder="Say something\u2026"></textarea></div>';
  el.hidden = false;
  el.querySelector('#sh-cancel').onclick = () => { el.hidden = true; };
  el.querySelector('#sh-go').onclick = async () => {
    const t = (el.querySelector('#sh-body').value || '').trim();
    if (!t) { toast('Write something first.'); return; }
    el.hidden = true;
    await sendShout('notice', t.slice(0, 120));
  };
}

async function toggleVideoPin(id) {
  const v = (S.myVideos || []).find((x) => x.id === id) || (S.videos || []).find((x) => x.id === id);
  if (!v) return;
  const next = !v.pinned;
  const { error } = await db.from('videos').update({ pinned: next }).eq('id', id).eq('owner', S.me.id);
  if (error) { console.warn('hush: pin', error); toast('Could not pin that.'); return; }
  const a = (S.myVideos || []).find((x) => x.id === id); if (a) a.pinned = next;
  const b = (S.videos || []).find((x) => x.id === id); if (b) b.pinned = next;
  renderPostedVideos();
  renderVideos();
  const el = document.getElementById('video-viewer');
  if (el) el.hidden = true;
  toast(next ? 'Pinned to the top of the feed' : 'Unpinned');
}

/* owner panel: how his posts are doing */
function makeRecoveryCode() {
  const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  const a = new Uint8Array(12);
  crypto.getRandomValues(a);
  let raw = '';
  for (let i = 0; i < a.length; i++) raw += alphabet[a[i] % alphabet.length];
  return raw.slice(0, 4) + '-' + raw.slice(4, 8) + '-' + raw.slice(8, 12);
}

function sheetOverlay(id) {
  let el = document.getElementById(id);
  if (!el) {
    el = document.createElement('div');
    el.id = id;
    el.className = 'overlay thread settings-sheet';
    document.body.appendChild(el);
  }
  return el;
}

async function createRecoveryCode() {
  const code = makeRecoveryCode();
  const { error } = await db.rpc('set_recovery_code', { code });
  if (error) { toast('Could not save a recovery code.'); return; }
  const el = sheetOverlay('recovery-sheet');
  el.innerHTML = '<header class="thread-bar"><button class="icon-btn" id="rc-close" aria-label="Close">'
    + '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M15 5l-7 7 7 7"/></svg></button>'
    + '<span class="sheet-title">Recovery code</span></header>'
    + '<div class="scroll"><p class="hint-block">Write this down somewhere safe. If you forget your password, this code is the only way back into your account. It works once, and a new one replaces it.</p>'
    + '<p class="recovery-code">' + esc(code) + '</p>'
    + '<p class="hint-block">Anyone with this code can change your password, so keep it private.</p></div>';
  el.hidden = false;
  el.querySelector('#rc-close').onclick = () => { el.hidden = true; };
  const val = document.getElementById('set-recovery-val');
  if (val) val.textContent = 'Saved';
}

function openResetSheet(mode) {
  const el = sheetOverlay('reset-sheet');
  const owner = mode === 'owner';
  el.innerHTML = '<header class="thread-bar"><button class="icon-btn" id="rs-close" aria-label="Close">'
    + '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M15 5l-7 7 7 7"/></svg></button>'
    + '<span class="sheet-title">' + (owner ? 'Reset a password' : 'Forgot password') + '</span></header>'
    + '<div class="scroll"><p class="hint-block">' + (owner
      ? 'Set a new password for someone who cannot get in. Tell them the password you set.'
      : 'Enter your username, the recovery code you saved, and the new password you want.') + '</p>'
    + '<label class="field"><span class="field-label">Username</span><input id="rs-user" type="text" autocapitalize="none" autocorrect="off" spellcheck="false" placeholder="username" /></label>'
    + (owner ? '' : '<label class="field"><span class="field-label">Recovery code</span><input id="rs-code" type="text" autocapitalize="characters" autocorrect="off" spellcheck="false" placeholder="XXXX-XXXX-XXXX" /></label>')
    + '<label class="field"><span class="field-label">New password</span><input id="rs-pass" type="password" placeholder="at least 8 characters" /></label>'
    + '<p class="auth-error" id="rs-error" role="alert" hidden></p>'
    + '<button class="btn btn-primary btn-block" id="rs-go">Set the new password</button></div>';
  el.hidden = false;
  el.querySelector('#rs-close').onclick = () => { el.hidden = true; };
  el.querySelector('#rs-go').onclick = async () => {
    const btn = el.querySelector('#rs-go');
    const errEl = el.querySelector('#rs-error');
    errEl.hidden = true;
    const username = (el.querySelector('#rs-user').value || '').trim();
    const pass = el.querySelector('#rs-pass').value || '';
    const code = owner ? '' : (el.querySelector('#rs-code').value || '').trim();
    if (!username || pass.length < 8) { errEl.textContent = 'Username and a password of at least 8 characters.'; errEl.hidden = false; return; }
    btn.disabled = true;
    btn.textContent = 'Working...';
    try {
      const { data: { session } } = await db.auth.getSession();
      const headers = { 'content-type': 'application/json', apikey: SUPABASE_KEY };
      headers.Authorization = 'Bearer ' + (owner && session ? session.access_token : SUPABASE_KEY);
      const res = await fetch(SUPABASE_URL + '/functions/v1/reset-password', {
        method: 'POST',
        headers,
        body: JSON.stringify({ username, code, new_password: pass, owner_reset: owner })
      });
      const out = await res.json().catch(() => ({}));
      if (!res.ok || !out.ok) {
        errEl.textContent = out.error || 'Could not change the password.';
        errEl.hidden = false;
        btn.disabled = false;
        btn.textContent = 'Set the new password';
        return;
      }
      el.hidden = true;
      toast(owner ? 'Password set for @' + out.username : 'Password changed. You can sign in now.');
    } catch (e) {
      errEl.textContent = 'Could not reach the server.';
      errEl.hidden = false;
      btn.disabled = false;
      btn.textContent = 'Set the new password';
    }
  };
}

async function openOwnerPanel() {
  let el = document.getElementById('owner-panel');
  if (!el) {
    el = document.createElement('div');
    el.id = 'owner-panel';
    el.className = 'overlay thread settings-sheet';
    document.body.appendChild(el);
  }
  el.innerHTML = '<header class="thread-bar"><button class="icon-btn" id="op-close" aria-label="Close">'
    + '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M15 5l-7 7 7 7"/></svg></button>'
    + '<span class="sheet-title">Owner panel</span></header><div class="scroll" id="op-body"><p class="hint-block">Counting\u2026</p></div>';
  el.hidden = false;
  el.querySelector('#op-close').onclick = () => { el.hidden = true; };
  await loadMyVideos();
  const mine = S.myVideos || [];
  const body = el.querySelector('#op-body');
  if (!mine.length) {
    body.innerHTML = '<p class="hint-block">No posts yet. Post a clip and the numbers show up here.</p>';
    return;
  }
  const ids = mine.map((v) => v.id);
  const [lk, sv, sh] = await Promise.all([
    db.from('video_likes').select('video_id').in('video_id', ids),
    db.from('video_saves').select('video_id').in('video_id', ids),
    db.from('video_shares').select('video_id').in('video_id', ids)
  ]);
  const count = (rows, id) => (rows || []).filter((r) => r.video_id === id).length;
  body.innerHTML = '<div class="op-totals">'
    + '<div class="op-stat"><b>' + (lk.data || []).length + '</b><span>likes</span></div>'
    + '<div class="op-stat"><b>' + (sv.data || []).length + '</b><span>saves</span></div>'
    + '<div class="op-stat"><b>' + (sh.data || []).length + '</b><span>shares</span></div>'
    + '</div>'
    + '<ul class="rows">' + mine.map((v) => '<li class="row op-row">'
      + '<span class="op-thumb"><video src="' + esc(v.video_url) + '" muted playsinline preload="metadata"></video></span>'
      + '<span class="row-main"><span class="row-name">' + esc((v.caption || 'No caption').slice(0, 40)) + '</span>'
      + '<span class="row-sub">' + (v.audience === 'only_me' ? 'Only me' : v.audience === 'friends' ? 'Friends' : 'Everyone')
      + (v.pinned ? ' \u00b7 pinned' : '') + '</span></span>'
      + '<span class="op-nums">' + count(lk.data, v.id) + ' likes \u00b7 ' + count(sv.data, v.id) + ' saved \u00b7 ' + count(sh.data, v.id) + ' sent</span>'
      + '</li>').join('') + '</ul>';
}

async function deleteVideo(id) {
  const v = (S.myVideos || []).find((x) => x.id === id);
  if (!v || !S.me) return;
  const { error } = await db.from('videos').delete().eq('id', id).eq('owner', S.me.id);
  if (error) { console.warn('hush: delete video', error); toast('Could not remove that.'); return; }
  /* free the file in storage too, best effort */
  try {
    const marker = '/object/media/';
    const at = v.video_url.indexOf(marker);
    if (at > -1) {
      const path = v.video_url.slice(at + marker.length).split('?')[0];
      const { data: { session } } = await db.auth.getSession();
      if (session) {
        await fetch(SUPABASE_URL + '/storage/v1/object/media/' + path, {
          method: 'DELETE',
          headers: { authorization: 'Bearer ' + session.access_token, apikey: SUPABASE_KEY }
        });
      }
    }
  } catch {}
  S.myVideos = (S.myVideos || []).filter((x) => x.id !== id);
  S.videos = (S.videos || []).filter((x) => x.id !== id);
  renderPostedVideos();
  renderVideos();
  toast('Removed');
}

/* the thread should look like it grew out of the row that was tapped */
function openFromRow() {
  const el = document.getElementById('thread');
  if (!el) return;
  const y = S.openFromY || (window.innerHeight * 0.5);
  el.style.transformOrigin = '50% ' + Math.round(y) + 'px';
}

/* ---------------- events ---------------- */
function wire() {
  $$('.seg-btn').forEach((b) => b.addEventListener('click', () => setAuthMode(b.dataset.mode)));
  document.addEventListener('pointerdown', () => ensureAudio(), { once: true });
  document.addEventListener('click', (e) => {
    const b = e.target.closest('[data-set-status]');
    if (b) { e.preventDefault(); setStatus(b.getAttribute('data-set-status')); }
  });
  $('#auth-form').addEventListener('submit', onAuthSubmit);
  const aApple = $('#auth-apple');
  if (aApple) aApple.addEventListener('click', () => oauthStart('apple'));
  const aGoogle = $('#auth-google');
  if (aGoogle) aGoogle.addEventListener('click', () => oauthStart('google'));
  const aEmail = $('#auth-email');
  if (aEmail) aEmail.addEventListener('click', openEmailForm);
  loadAuthProviders();
  const aForgot = $('#auth-forgot');
  if (aForgot) aForgot.addEventListener('click', () => openResetSheet('code'));
  const aBack = $('#auth-back');
  if (aBack) aBack.addEventListener('click', closeEmailForm);
  $('#auth-username').addEventListener('input', (e) => { e.target.value = e.target.value.toLowerCase().replace(/\s/g, ''); });

  $$('.tab').forEach((t) => t.addEventListener('click', () => { setTab(t.dataset.tab); iconSwap(t); }));
  $('#me-avatar').addEventListener('click', () => setTab('profile'));
  const ngb = $('#new-group-btn');
  if (ngb) ngb.addEventListener('click', openNewGroupSheet);
  const gear = $('#settings-btn');
  if (gear) gear.addEventListener('click', openSettings);
  const vpost = $('#video-post');
  if (vpost) vpost.addEventListener('click', () => { const i = $('#video-input'); i.value = ''; i.click(); });
  const padd = $('#posted-add');
  if (padd) padd.addEventListener('click', () => { const i = $('#posted-input'); i.value = ''; i.click(); });
  const pin = $('#posted-input');
  if (pin) pin.addEventListener('change', () => { const f = pin.files && pin.files[0]; if (f) openPostSheet(f); });
  const vin = $('#video-input');
  if (vin) vin.addEventListener('change', (e) => {
    const f = e.target.files && e.target.files[0];
    if (f) openPostSheet(f);
    /* clear after the read starts: clearing first can invalidate the picked file */
    setTimeout(() => { e.target.value = ''; }, 0);
  });
  const pushBtn = $('#push-enable');
  if (pushBtn) pushBtn.addEventListener('click', () => enablePush());
  const pushX = $('#push-dismiss');
  if (pushX) pushX.addEventListener('click', () => { try { localStorage.setItem('hush.pushOff', '1'); } catch {} hidePushBanner(); });
  const soBtn = $('#signout-btn');
  if (soBtn) soBtn.addEventListener('click', signOut);
  $('#edit-profile-btn').addEventListener('click', openEditor);
  const invBtn = $('#invite-btn');
  if (invBtn) invBtn.addEventListener('click', shareInvite);

  document.addEventListener('pointerdown', () => ensureAudio(), { once: true });
  document.addEventListener('click', (e) => {
    const t = e.target.closest('[data-open-thread],[data-open-group],[data-add],[data-accept],[data-decline],[data-cancel],[data-remove],[data-goto],[data-emoji],[data-swatch],[data-ring],[data-banner],[data-block],[data-unblock],[data-nickname],[data-chatbg],[data-theme-pick],[data-report],[data-search-open],[data-story-mine],[data-story-open]');
    if (!t) return;
    if (t.dataset.storyMine) { if (S.me) openStoryFor(S.me.id); return; }
    if (t.dataset.storyOpen) { openStoryFor(t.dataset.storyOpen); return; }
    if (t.dataset.openThread) {
      $('#peek').hidden = true;
      const r = t.getBoundingClientRect();
      S.openFromY = r.top + r.height / 2;
      openThread(t.dataset.openThread);
    } else if (t.dataset.openGroup) {
      $('#peek').hidden = true;
      const gr = t.getBoundingClientRect();
      S.openFromY = gr.top + gr.height / 2;
      openGroup(t.dataset.openGroup);
    } else if (t.dataset.add) addFriend(t.dataset.add);
    else if (t.dataset.accept) acceptRequest(t.dataset.accept);
    else if (t.dataset.decline) removeFriendship(t.dataset.decline, 'Request declined');
    else if (t.dataset.remove) removeFriend(t.dataset.remove, t);
    else if (t.dataset.block) blockUser(t.dataset.block);
    else if (t.dataset.nickname) { $('#peek').hidden = true; openNicknameSheet(t.dataset.nickname); }
    else if (t.dataset.chatbg) { $('#peek').hidden = true; S.activePeer = t.dataset.chatbg; openBgSheet(); }
    else if (t.dataset.themePick) setAppTheme(t.dataset.themePick);
    else if (t.dataset.unblock) unblockUser(t.dataset.unblock);
    else if (t.dataset.report) reportVideo(t.dataset.report);
    else if (t.dataset.searchOpen) { closeSearch(); openThread(t.dataset.searchOpen); }
    else if (t.dataset.cancel) removeFriendship(t.dataset.cancel, 'Request cancelled');
    else if (t.dataset.goto) setTab(t.dataset.goto);
    else if (t.dataset.ring) { S.draft.ring = t.dataset.ring; renderEditorPicks(); renderEditorPreview(); }
    else if (t.dataset.banner) { S.draft.banner_style = t.dataset.banner; renderEditorPicks(); renderEditorPreview(); }
    else if (t.dataset.emoji) {
      S.draft.avatar_emoji = t.dataset.emoji;
      S.draft.avatar_url = '';
      renderEditorPicks(); renderEditorPreview();
    } else if (t.dataset.swatch) {
      S.draft.accent = t.dataset.swatch;
      $('#accent-input').value = t.dataset.swatch;
      renderEditorPicks(); renderEditorPreview();
    }
  });

  /* tap quotes a message, double tap hearts it, press and hold picks an emoji */
  let rxTap = { mid: null, at: 0, timer: null };
  let rxPress = null;
  const strip = $('#channel-strip');
  if (strip) {
    strip.addEventListener('click', (ev) => {
      if (ev.target.closest('[data-ch-new]')) { openChannelSheet(); return; }
      const b = ev.target.closest('[data-ch]');
      if (!b) return;
      switchChannel(b.getAttribute('data-ch'));
    });
  }
  $('#bubble-list').addEventListener('contextmenu', (e) => {
    if (e.target.closest('.bubble')) e.preventDefault();
  });
  $('#bubble-list').addEventListener('pointerdown', (e) => {
    if (e.target.closest('.rx-chip')) return;
    const b = e.target.closest('.bubble');
    if (!b || !b.dataset.mid) return;
    clearTimeout(rxPress);
    rxPress = setTimeout(() => { rxPress = null; openReactionPicker(b, b.dataset.mid); }, 480);
  });
  ['pointerup', 'pointercancel', 'pointermove'].forEach((ev) => {
    $('#bubble-list').addEventListener(ev, () => { if (rxPress) { clearTimeout(rxPress); rxPress = null; } });
  });
  $('#bubble-list').addEventListener('click', (e) => {
    const chip = e.target.closest('.rx-chip');
    if (chip) {
      const strip = chip.closest('[data-rx]');
      if (strip) toggleReaction(strip.getAttribute('data-rx'), chip.getAttribute('data-rx-emoji'));
      return;
    }
    if (rxSuppressClick) { rxSuppressClick = false; return; }
    const b = e.target.closest('.bubble');
    if (!b || !b.dataset.mid) return;
    const mid = b.dataset.mid;
    const now = Date.now();
    if (rxTap.mid === mid && now - rxTap.at < 300) {
      clearTimeout(rxTap.timer);
      rxTap = { mid: null, at: 0, timer: null };
      toggleReaction(mid, RX_EMOJI[0]);
      return;
    }
    rxTap = { mid, at: now, timer: setTimeout(() => setReplyTo(mid), 280) };
  });
  $('#reply-cancel').addEventListener('click', clearReply);
  $('#thread-back').addEventListener('click', closeThread);
  $('#thread-peer').addEventListener('click', () => { if (S.activeGroup) openGroupInfo(); else if (S.activePeer) openPeek(S.activePeer); });
  $('#peek-close').addEventListener('click', () => { $('#peek').hidden = true; });

  $('#send-btn').addEventListener('click', (e) => { e.preventDefault(); sendMessage(); });
  $('#composer-input').addEventListener('input', (e) => { autosize(e.target); pingTyping(); });

  $('#friend-search').addEventListener('input', onSearchInput);
  const sBtn = $('#search-btn');
  if (sBtn) sBtn.addEventListener('click', openSearch);
  const sClose = $('#search-close');
  if (sClose) sClose.addEventListener('click', closeSearch);
  const sInput = $('#search-input');
  if (sInput) sInput.addEventListener('input', (e) => runMessageSearch(e.target.value));

  $('#attach-btn').addEventListener('click', openSheet);
  $('#opt-cancel').addEventListener('click', closeSheet);
  $('#opt-media').addEventListener('click', pickMedia);
  $('#opt-file').addEventListener('click', pickDoc);
  $('#opt-voice').addEventListener('click', startRecording);
  $('#rec-stop').addEventListener('click', () => stopRecording(true));
  $('#rec-cancel').addEventListener('click', () => stopRecording(false));
  $('#sheet').addEventListener('click', (e) => { if (e.target.id === 'sheet') closeSheet(); });
  $('#media-input').addEventListener('change', (e) => {
    const f = e.target.files && e.target.files[0];
    e.target.value = '';
    if (f) onMediaPicked(f);
  });
  $('#doc-input').addEventListener('change', (e) => {
    const f = e.target.files && e.target.files[0];
    e.target.value = '';
    if (f) onDocPicked(f);
  });

  $('#editor-cancel').addEventListener('click', () => { $('#editor').hidden = true; });
  $('#editor-save').addEventListener('click', saveEditor);
  $('#editor-save-2').addEventListener('click', saveEditor);
  $('#banner-pick').addEventListener('click', () => pickFile('banner'));
  $('#avatar-pick').addEventListener('click', () => pickFile('avatar'));
  $('#banner-clear').addEventListener('click', () => { S.draft.banner_url = ''; renderEditorPreview(); toast('Banner removed'); });
  $('#avatar-clear').addEventListener('click', () => { S.draft.avatar_url = ''; renderEditorPicks(); renderEditorPreview(); });
  $('#accent-input').addEventListener('input', (e) => {
    S.draft.accent = e.target.value;
    renderEditorPicks(); renderEditorPreview();
  });
  ['display', 'username', 'bio', 'pronouns', 'link'].forEach((k) => {
    const map = { display: 'display_name', username: 'username', bio: 'bio', pronouns: 'pronouns', link: 'link' };
    $('#edit-' + k).addEventListener('input', (e) => {
      S.draft[map[k]] = k === 'username' ? normalizeUsername(e.target.value) : e.target.value;
      if (k === 'username') e.target.value = S.draft.username;
      if (k === 'bio') $('#bio-count').textContent = String(e.target.value.length);
      renderEditorPreview();
    });
  });
  $('#file-input').addEventListener('change', (e) => { const f = e.target.files && e.target.files[0]; if (f) handleFile(f); });

  document.addEventListener('visibilitychange', () => {
    if (!document.hidden && S.me) {
      loadFriendships().then(() => { renderFriends(); renderChats(); }).catch(() => {});
    }
  });
}

/* keep the app from zooming under a double tap or a pinch */
function lockZoom() {
  document.addEventListener('gesturestart', (e) => e.preventDefault(), { passive: false });
  document.addEventListener('gesturechange', (e) => e.preventDefault(), { passive: false });
  document.addEventListener('gestureend', (e) => e.preventDefault(), { passive: false });
  let lastTouch = 0;
  document.addEventListener('touchend', (e) => {
    const now = Date.now();
    if (now - lastTouch <= 320) e.preventDefault();
    lastTouch = now;
  }, { passive: false });
}

/* ---------------- boot ---------------- */
/* Google and Apple sign-in come back with the session in the URL hash */
/* Supabase hands the session back in the URL fragment. Two rules here:
   a provider error must be shown, not swallowed, and a session that belongs to
   a different user must never replace the one that was already signed in -
   that is how an account looks like it broke. */
async function consumeOAuthHash() {
  const h = location.hash || '';
  if (!h || h.length < 2) return;
  const p = new URLSearchParams(h.replace(/^#/, ''));
  const describe = p.get('error_description') || p.get('error') || '';

  /* what the user was signed in as before this round trip, if anything */
  let before = null;
  try { before = JSON.parse(localStorage.getItem('hush.oauthBefore') || 'null'); } catch {}
  const linking = !!localStorage.getItem('hush.linking');

  if (describe) {
    try { localStorage.removeItem('hush.linking'); localStorage.removeItem('hush.oauthBefore'); } catch {}
    try { localStorage.setItem('hush.oauthError', describe.replace(/\+/g, ' ')); } catch {}
    try { history.replaceState(null, '', location.pathname + location.search); } catch {}
    return;
  }

  const access_token = p.get('access_token');
  const refresh_token = p.get('refresh_token') || '';
  if (!access_token) return;

  try {
    const res = await db.auth.setSession({ access_token, refresh_token });
    const now = res && res.data && res.data.user ? res.data.user.id : null;
    if (linking && before && now && now !== before.id) {
      /* the Google account belongs to somebody else: put the old session back */
      if (before.access_token && before.refresh_token) {
        try { await db.auth.setSession({ access_token: before.access_token, refresh_token: before.refresh_token }); } catch {}
      }
      try { localStorage.setItem('hush.oauthError', 'That Google account is already tied to a different Hush account.'); } catch {}
    }
  } catch (err) {
    console.warn('hush: oauth session', err);
    try { localStorage.setItem('hush.oauthError', 'Google sent you back without a session. Try again.'); } catch {}
  }
  try { localStorage.removeItem('hush.linking'); localStorage.removeItem('hush.oauthBefore'); } catch {}
  try { history.replaceState(null, '', location.pathname + location.search); } catch {}
}

/* An invite link is ?invite=<username>. The visitor lands straight in a chat
   that already works instead of waiting for the other side to accept. */
async function consumeInvite() {
  let name = '';
  try { name = localStorage.getItem('hushInvite') || ''; } catch {}
  if (!name || !S.me) return;
  try { localStorage.removeItem('hushInvite'); } catch {}
  const { data, error } = await db.rpc('accept_invite', { inviter_username: name });
  if (error) { console.warn('hush: invite', error); return; }
  if (!data || data.error) { toast('That invite link has expired.'); return; }
  if (data.self) { toast('That is your own link.'); return; }
  await refreshAll();
  if (data.peer) {
    openThread(data.peer);
    toast('You are connected with @' + data.username);
  }
}

async function shareInvite() {
  if (!S.me) return;
  const link = location.origin + '/hush/?invite=' + encodeURIComponent(S.me.username);
  if (navigator.share) {
    try { await navigator.share({ title: 'Hush', text: 'Message me on Hush', url: link }); return; } catch (e) { if (e && e.name === 'AbortError') return; }
  }
  try { await navigator.clipboard.writeText(link); toast('Invite link copied'); }
  catch (e) { toast(link); }
}

async function afterAuth() {
  fitShell();
  hydrateFromCache();
  /* paint first: nothing in the first render may wait on a request */
  showApp();
  setTab('chats');
  renderAll();
  try {
    await loadMe();
    if (!S.me) throw new Error('your profile did not load');
    renderAll();
    await loadIdentities();
    await loadShouts();
  } catch (e) {
    if (!isNetworkError(e)) throw e;
    setOffline(true, outbox().length);
  }
  try {
    await loadPresence();
    beatPresence();
  } catch (e) {
    if (!isNetworkError(e)) throw e;
  }
  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.register('/hush/sw.js', { scope: '/hush/' }).catch(() => {});
  }
  refreshPushBanner();
  watchProfiles();
  watchGroupCalls();
  loadRingingGroupCalls().catch(() => {});
  if (!window.__hushPresenceTimer) {
    window.__hushPresenceTimer = setInterval(() => { if (!document.hidden) { beatPresence(); loadPresence(); } }, 45000);
    /* a ringing group call should surface even if the socket dropped the
       insert, so the member rows are checked on a slow timer too */
    window.__hushGroupCallTimer = setInterval(() => { if (!document.hidden) loadRingingGroupCalls().catch(() => {}); }, 5000);
    document.addEventListener('visibilitychange', () => {
      if (document.hidden) { beatPresence(); return; }
      /* coming back to the tab is the moment a change made on another
         device should already be here */
      refreshProfiles([...S.profiles.keys()]).then(() => renderAll()).catch(() => {});
    });
    window.addEventListener('pagehide', () => { beatPresence(); });
  }
  if (!window.__hushShoutTimer) {
    window.__hushShoutTimer = setInterval(() => { if (!document.hidden) loadShouts(); }, 20000);
  }
  try {
    await refreshAll();
    await loadPresence();
  } catch (e) {
    if (!isNetworkError(e)) throw e;
    /* the cache is already on screen; this is the offline case */
    setOffline(true, outbox().length);
  }
  try {
    const fresh = localStorage.getItem('hush.freshGoogle');
    if (fresh) {
      localStorage.removeItem('hush.freshGoogle');
      toast('Signed in with Google as ' + fresh + '. If you already had a Hush account, sign out, sign in with your username, then use Connect Google.');
    }
  } catch {}
  if (S.activePeer) renderThread();
  setOffline(!navigator.onLine, outbox().length);
  flushOutbox().catch(() => {});
  subscribe();
  consumeInvite().catch(() => {});
}

function waitForSession(ms) {
  return new Promise((resolve) => {
    let done = false;
    const finish = (s) => { if (!done) { done = true; try { sub.data.subscription.unsubscribe(); } catch {} resolve(s || null); } };
    const sub = db.auth.onAuthStateChange((event, session) => {
      if (session) finish(session);
    });
    const started = Date.now();
    const iv = setInterval(async () => {
      const { data } = await db.auth.getSession();
      if (data.session) { clearInterval(iv); finish(data.session); }
      else if (Date.now() - started > ms) { clearInterval(iv); finish(null); }
    }, 250);
    setTimeout(() => { clearInterval(iv); finish(null); }, ms + 500);
  });
}

async function init() {
  try {
    const inv = String(new URLSearchParams(location.search).get('invite') || '').toLowerCase().replace(/[^a-z0-9._]/g, '');
    if (inv) localStorage.setItem('hushInvite', inv);
  } catch {}
  wire();
  lockZoom();
  setAuthMode('in');
  const cameBack = /[?&]from=oauth/.test(location.search) || (location.hash || '').length > 1;
  try {
    await consumeOAuthHash();
    let { data: { session } } = await db.auth.getSession();
    if (!session && cameBack) {
      /* the client finishes reading the URL on its own schedule: wait for it
         rather than deciding "no session" too early */
      session = await waitForSession(5000);
    }
    if (session) {
      await afterAuth();
    } else {
      showAuth();
      let oauthError = '';
      try { oauthError = localStorage.getItem('hush.oauthError') || ''; } catch {}
      if (oauthError) {
        try { localStorage.removeItem('hush.oauthError'); } catch {}
        authError(oauthError);
      } else if (cameBack) {
        authError('Google did not sign you in. Try again, or use your username.');
      }
    }
  } catch (err) {
    /* a boot that fails silently looks exactly like being signed out, which
       hides real faults: say what happened */
    console.error('hush: boot failed', err);
    showAuth();
    authError('Signed in, but the app could not finish loading: ' + ((err && err.message) || 'unknown error'));
  } finally {
    const boot = $('#boot');
    boot.classList.add('is-gone');
    setTimeout(() => { boot.hidden = true; }, 400);
  }
}


/* ================= message actions: edit, delete, forward, pin, star =================
   Everything below works on the messages already loaded in S.messages, so it also
   works with the offline copy: the writes go to Supabase when there is a network
   and fail loudly when there is not. */

function msgVisible(m) {
  if (!m) return false;
  if (m.expires_at && new Date(m.expires_at).getTime() <= Date.now()) return false;
  return true;
}

function msgById(id) {
  return S.messages.find((m) => m.id === id) || S.groupMessages.find((m) => m.id === id) || null;
}

/* --- marks: pinned and starred messages, per account --- */
async function loadMarks() {
  if (!S.me) return;
  const { data, error } = await db.from('message_marks').select('message_id,kind').eq('user_id', S.me.id);
  if (error) { console.warn('hush: marks', error); return; }
  const map = new Map();
  (data || []).forEach((r) => {
    const set = map.get(r.message_id) || new Set();
    set.add(r.kind);
    map.set(r.message_id, set);
  });
  S.marks = map;
}
function markHas(mid, kind) { const s = S.marks.get(mid); return !!(s && s.has(kind)); }

async function toggleMark(mid, kind) {
  if (!S.me || !mid || String(mid).startsWith('tmp-')) return;
  const on = markHas(mid, kind);
  const set = new Set(S.marks.get(mid) || []);
  if (on) set.delete(kind); else set.add(kind);
  if (set.size) S.marks.set(mid, set); else S.marks.delete(mid);
  if (S.activePeer && !S.activeGroup) renderThread();
  const res = on
    ? await db.from('message_marks').delete().eq('message_id', mid).eq('user_id', S.me.id).eq('kind', kind)
    : await db.from('message_marks').upsert({ message_id: mid, user_id: S.me.id, kind }, { onConflict: 'message_id,user_id,kind' });
  if (res.error) {
    console.warn('hush: mark', res.error);
    const back = new Set(S.marks.get(mid) || []);
    if (on) back.add(kind); else back.delete(kind);
    if (back.size) S.marks.set(mid, back); else S.marks.delete(mid);
    toast('Could not save that.');
    if (S.activePeer && !S.activeGroup) renderThread();
    return;
  }
  toast(kind === 'pin' ? (on ? 'Unpinned' : 'Pinned') : (on ? 'Removed from starred' : 'Starred'));
  if (S.activePeer && !S.activeGroup) renderThread();
}

/* --- chat preferences: mute, archive, disappearing messages --- */
async function loadPrefs() {
  if (!S.me) return;
  const { data, error } = await db.from('chat_prefs').select('*').eq('user_id', S.me.id);
  if (error) { console.warn('hush: prefs', error); return; }
  const map = new Map();
  (data || []).forEach((r) => map.set(r.peer, r));
  S.prefs = map;
}
function prefFor(peer) { return S.prefs.get(peer) || {}; }
function isMuted(peer) {
  const u = prefFor(peer).muted_until;
  return !!u && new Date(u).getTime() > Date.now();
}
function isArchived(peer) { return !!prefFor(peer).archived_at; }
function disappearSeconds(peer) { return Number(prefFor(peer).disappear_seconds || 0) || 0; }

async function setPref(peer, patch) {
  if (!S.me || !peer) return false;
  const cur = Object.assign({}, prefFor(peer));
  const next = Object.assign({}, cur, patch);
  /* paint the change at once, put it back if the write is refused */
  S.prefs.set(peer, next);
  renderChats();
  if (S.activePeer === peer && !S.activeGroup) paintThreadExtras();
  const res = await db.from('chat_prefs').upsert(Object.assign({}, next, { user_id: S.me.id, peer }), { onConflict: 'user_id,peer' });
  if (res.error) {
    const upd = await db.from('chat_prefs').update(patch).eq('user_id', S.me.id).eq('peer', peer);
    if (upd.error) {
      console.warn('hush: pref', upd.error);
      S.prefs.set(peer, cur);
      renderChats();
      if (S.activePeer === peer && !S.activeGroup) paintThreadExtras();
      toast('Could not save that.');
      return false;
    }
  }
  return true;
}

/* --- stickers the user made from their own photos --- */
async function loadStickers() {
  if (!S.me) return;
  const { data, error } = await db.from('stickers').select('*').eq('owner', S.me.id);
  if (error) { console.warn('hush: stickers', error); return; }
  S.stickers = data || [];
}

/* --- streaks: days in a row where both people wrote, read from the view --- */
function streakWith(peerId) {
  if (!S.me || !peerId) return 0;
  return (S.streaks && S.streaks[peerId]) || 0;
}

/* Grey flame means the streak is alive but today is not counted yet: nobody has
   written back on both sides today. It only disappears when a whole day is skipped. */
function streakChip(peerId) {
  const n = streakWith(peerId);
  if (n < 2) return '';
  const counted = !!(S.streaksToday && S.streaksToday[peerId]);
  return '<span class="streak-chip' + (counted ? '' : ' is-stale') + '" title="'
    + (counted ? n + ' days in a row, today counted' : n + ' days in a row, today not counted yet')
    + '">\ud83d\udd25 ' + n + '</span>';
}

function disappearLabel(s) {
  if (s >= 604800) return '7 days';
  if (s >= 86400) return '24 hours';
  if (s >= 3600) return '1 hour';
  return Math.round(s / 60) + ' min';
}

function paintThreadExtras() {
  const peer = S.activePeer;
  const bar = $('#pinned-bar');
  if (bar) {
    const gchan = S.activeGroup ? activeChannel() : null;
    const pinned = S.activeGroup
      ? (gchan ? (S.channelPins.get(gchan.id) || []) : [])
      : (peer ? threadWith(peer).filter((m) => markHas(m.id, 'pin')) : []);
    const top = S.activeGroup ? pinned[0] : pinned.slice(-1)[0];
    if (top) {
      bar.hidden = false;
      const pinText = top.deleted_at ? 'Message deleted'
        : (top.body || 'Attachment').replace(/\s+/g, ' ').slice(0, 80);
      bar.innerHTML = '<span class="pin-ico" aria-hidden="true">' + CH_PIN_SVG + '</span><span class="pin-text">'
        + esc(pinText) + '</span><span class="pin-count">' + pinned.length + '</span>';
    } else { bar.hidden = true; bar.innerHTML = ''; }
  }
  const streak = $('#thread-streak');
  if (streak) {
    const n = peer && !S.activeGroup ? streakWith(peer) : 0;
    const counted = peer && S.streaksToday ? !!S.streaksToday[peer] : false;
    streak.hidden = n < 2;
    streak.textContent = n >= 2 ? '\ud83d\udd25 ' + n : '';
    streak.classList.toggle('is-stale', n >= 2 && !counted);
  }
  const dis = $('#thread-disappear');
  if (dis) {
    const s = peer && !S.activeGroup ? disappearSeconds(peer) : 0;
    dis.hidden = !s;
    dis.textContent = s ? '\u23f1 ' + disappearLabel(s) : '';
  }
}

/* --- edit --- */
function editBar() {
  let bar = document.getElementById('edit-bar');
  if (bar) return bar;
  bar = document.createElement('div');
  bar.id = 'edit-bar';
  bar.className = 'edit-bar';
  bar.hidden = true;
  bar.innerHTML = '<span class="edit-label">Editing message</span><button type="button" class="edit-x" id="edit-cancel" aria-label="Cancel edit">&times;</button>';
  const composer = $('#composer');
  if (composer && composer.parentNode) composer.parentNode.insertBefore(bar, composer);
  const x = bar.querySelector('#edit-cancel');
  if (x) x.addEventListener('click', cancelEdit);
  return bar;
}
function startEdit(mid) {
  const m = msgById(mid);
  if (!m || m.sender !== S.me.id || !m.body) return;
  S.editing = { mid };
  const input = $('#composer-input');
  if (!input) return;
  input.value = m.body;
  autosize(input);
  editBar().hidden = false;
  input.focus();
}
function cancelEdit() {
  S.editing = null;
  const bar = document.getElementById('edit-bar');
  if (bar) bar.hidden = true;
  const input = $('#composer-input');
  if (input) { input.value = ''; autosize(input); }
}
async function saveEdit(body) {
  const mid = S.editing && S.editing.mid;
  cancelEdit();
  if (!mid) return;
  if (!body) { toast('A message cannot be empty.'); return; }
  const now = new Date().toISOString();
  const m = msgById(mid);
  if (m) { m.body = body; m.edited_at = now; }
  if (S.activePeer && !S.activeGroup) renderThread();
  renderChats();
  const res = await db.from('messages').update({ body, edited_at: now }).eq('id', mid).eq('sender', S.me.id);
  if (res.error) { console.warn('hush: edit', res.error); toast('Could not edit that message.'); return; }
}

/* --- delete --- */
async function deleteMessage(mid) {
  const m = msgById(mid);
  if (!m || m.sender !== S.me.id) return;
  const now = new Date().toISOString();
  m.deleted_at = now;
  m.body = null;
  m.attachment_url = null;
  if (S.activePeer && !S.activeGroup) renderThread();
  renderChats();
  const res = await db.from('messages').update({ deleted_at: now, body: null }).eq('id', mid).eq('sender', S.me.id);
  if (res.error) { console.warn('hush: delete', res.error); toast('Could not delete that message.'); }
}

function confirmDelete(mid) {
  const el = document.createElement('div');
  el.className = 'sheet';
  el.innerHTML = '<div class="sheet-panel"><p class="sheet-cap">Delete this message?</p>'
    + '<p class="sheet-note">It goes away for both of you.</p>'
    + '<button class="sheet-opt sheet-danger" type="button" data-del-yes="1">Delete</button>'
    + '<button class="sheet-opt sheet-cancel" type="button" data-del-no="1">Cancel</button></div>';
  document.body.appendChild(el);
  el.addEventListener('click', (ev) => {
    if (ev.target.closest('[data-del-yes]')) { el.remove(); deleteMessage(mid); return; }
    if (ev.target === el || ev.target.closest('[data-del-no]')) el.remove();
  });
}

/* --- forward --- */
function openForwardSheet(mid) {
  const m = msgById(mid);
  if (!m) return;
  const friends = friendRows().map((f) => S.profiles.get(otherId(f))).filter(Boolean);
  const el = document.createElement('div');
  el.className = 'sheet sheet-tall';
  el.innerHTML = '<div class="sheet-panel"><p class="sheet-cap">Forward to</p>'
    + (friends.length
      ? friends.map((p) => '<button class="sheet-opt sheet-friend" type="button" data-fwd-to="' + esc(p.id) + '">' + esc(nameOf(p)) + '</button>').join('')
      : '<p class="empty">No friends yet.</p>')
    + '<button class="sheet-opt sheet-cancel" type="button" data-fwd-cancel="1">Cancel</button></div>';
  document.body.appendChild(el);
  el.addEventListener('click', (ev) => {
    if (ev.target === el || ev.target.closest('[data-fwd-cancel]')) { el.remove(); return; }
    const b = ev.target.closest('[data-fwd-to]');
    if (!b) return;
    const to = b.getAttribute('data-fwd-to');
    el.remove();
    forwardMessage(m, to);
  });
}
async function forwardMessage(m, to) {
  const row = { sender: S.me.id, recipient: to, body: m.body || null, forwarded_from: m.sender };
  if (m.attachment_url) {
    row.attachment_url = m.attachment_url;
    row.attachment_type = m.attachment_type;
    row.attachment_meta = m.attachment_meta || null;
  }
  const res = await db.from('messages').insert(row).select().single();
  if (res.error) { console.warn('hush: forward', res.error); toast('Could not forward that.'); return; }
  if (S.messages.every((x) => x.id !== res.data.id)) S.messages.push(res.data);
  toast('Forwarded');
  renderChats();
  if (S.activePeer === to && !S.activeGroup && !$('#thread').hidden) renderThread();
}

function runMessageAction(kind, mid) {
  if (kind === 'edit') { startEdit(mid); return; }
  if (kind === 'delete') { confirmDelete(mid); return; }
  if (kind === 'forward') { openForwardSheet(mid); return; }
  if (kind === 'pin') { if (S.activeGroup) { groupPinToggle(mid); return; } toggleMark(mid, 'pin'); return; }
  if (kind === 'star') { toggleMark(mid, 'star'); return; }
}

/* --- the chat menu in the thread bar --- */
function openThreadMenu() {
  /* a group has no peer id: the chat that is open is whichever of the two is set */
  const inGroup = !!S.activeGroup;
  const peer = S.activeGroup || S.activePeer;
  if (!peer) return;
  const muted = isMuted(peer);
  const archived = isArchived(peer);
  const items = [];
  if (!inGroup) items.push(['chat-search', 'Search in this chat']);
  if (!inGroup) items.push(['starred', 'Starred messages']);
  items.push(['pinned', 'Pinned messages']);
  if (inGroup) items.push(['channels', 'Channels']);
  if (!inGroup) items.push(['disappear', 'Disappearing messages']);
  items.push(['mute', muted ? 'Unmute notifications' : 'Mute for 8 hours']);
  items.push(['archive', archived ? 'Unarchive chat' : 'Archive chat']);
  const el = document.createElement('div');
  el.className = 'sheet';
  const who = inGroup ? groupName(S.groups.find((g) => g.id === peer) || {}) : nameOf(S.profiles.get(peer) || {});
  el.innerHTML = '<div class="sheet-panel"><p class="sheet-cap">' + esc(who) + '</p>'
    + items.map(([k, l]) => '<button class="sheet-opt" type="button" data-tm="' + k + '">' + esc(l) + '</button>').join('')
    + '<button class="sheet-opt sheet-cancel" type="button" data-tm-cancel="1">Cancel</button></div>';
  document.body.appendChild(el);
  el.addEventListener('click', (ev) => {
    if (ev.target === el || ev.target.closest('[data-tm-cancel]')) { el.remove(); return; }
    const b = ev.target.closest('[data-tm]');
    if (!b) return;
    const k = b.getAttribute('data-tm');
    el.remove();
    if (k === 'chat-search') { openChatSearch(peer); return; }
    if (k === 'starred') { openMarkedSheet(peer, 'star', 'Starred messages'); return; }
    if (k === 'pinned') { if (inGroup) openGroupPinsSheet(); else openMarkedSheet(peer, 'pin', 'Pinned messages'); return; }
    if (k === 'channels') { openChannelSheet(); return; }
    if (k === 'disappear') { openDisappearSheet(peer); return; }
    if (k === 'mute') {
      const next = muted ? null : new Date(Date.now() + 8 * 3600 * 1000).toISOString();
      setPref(peer, { muted_until: next }).then((ok) => { if (ok) toast(next ? 'Muted for 8 hours' : 'Notifications back on'); });
      return;
    }
    if (k === 'archive') {
      const next = archived ? null : new Date().toISOString();
      setPref(peer, { archived_at: next }).then((ok) => {
        if (!ok) return;
        toast(next ? 'Archived' : 'Unarchived');
        if (next) $('#thread').hidden = true;
      });
    }
  });
}

function jumpToMessage(mid) {
  const node = document.querySelector('#bubble-list [data-mid="' + mid + '"]');
  if (!node) return;
  node.scrollIntoView({ block: 'center', behavior: 'smooth' });
  node.classList.add('is-flash');
  setTimeout(() => node.classList.remove('is-flash'), 1300);
}

function openMarkedSheet(peer, kind, title) {
  const rows = threadWith(peer).filter((m) => markHas(m.id, kind));
  const el = document.createElement('div');
  el.className = 'sheet sheet-tall';
  el.innerHTML = '<div class="sheet-panel"><p class="sheet-cap">' + esc(title) + '</p>'
    + (rows.length
      ? rows.slice().reverse().map((m) => '<button class="sheet-opt marked-row" type="button" data-jump="' + esc(m.id) + '">'
        + '<span class="marked-body">' + esc((m.body || 'Attachment').replace(/\s+/g, ' ').slice(0, 90)) + '</span>'
        + '<span class="marked-when">' + esc(fmtClock(m.created_at)) + '</span></button>').join('')
      : '<p class="empty">Nothing here yet.</p>')
    + '<button class="sheet-opt sheet-cancel" type="button" data-mark-cancel="1">Close</button></div>';
  document.body.appendChild(el);
  el.addEventListener('click', (ev) => {
    const j = ev.target.closest('[data-jump]');
    if (j) { el.remove(); jumpToMessage(j.getAttribute('data-jump')); return; }
    if (ev.target === el || ev.target.closest('[data-mark-cancel]')) el.remove();
  });
}

function openDisappearSheet(peer) {
  const opts = [[0, 'Off'], [3600, '1 hour'], [86400, '24 hours'], [604800, '7 days']];
  const cur = disappearSeconds(peer);
  const el = document.createElement('div');
  el.className = 'sheet';
  el.innerHTML = '<div class="sheet-panel"><p class="sheet-cap">Disappearing messages</p>'
    + '<p class="sheet-note">New messages in this chat go away after the time you pick, for both of you.</p>'
    + opts.map(([s, l]) => '<button class="sheet-opt' + (s === cur ? ' is-on' : '') + '" type="button" data-dis="' + s + '">' + l + '</button>').join('')
    + '<button class="sheet-opt sheet-cancel" type="button" data-dis-cancel="1">Cancel</button></div>';
  document.body.appendChild(el);
  el.addEventListener('click', (ev) => {
    if (ev.target === el || ev.target.closest('[data-dis-cancel]')) { el.remove(); return; }
    const b = ev.target.closest('[data-dis]');
    if (!b) return;
    const s = Number(b.getAttribute('data-dis')) || 0;
    el.remove();
    setPref(peer, { disappear_seconds: s }).then(() => toast(s ? 'New messages will disappear after ' + disappearLabel(s) : 'Disappearing messages off'));
  });
}

function openChatSearch(peer) {
  const el = document.createElement('div');
  el.className = 'sheet sheet-tall';
  el.innerHTML = '<div class="sheet-panel"><p class="sheet-cap">Search this chat</p>'
    + '<input class="search-input" id="chat-search-input" type="search" placeholder="Search in this chat" autocomplete="off">'
    + '<div id="chat-search-results" class="chat-search-results"></div>'
    + '<button class="sheet-opt sheet-cancel" type="button" data-cs-cancel="1">Close</button></div>';
  document.body.appendChild(el);
  const inp = el.querySelector('#chat-search-input');
  const box = el.querySelector('#chat-search-results');
  const run = () => {
    const q = (inp.value || '').trim().toLowerCase();
    if (!q) { box.innerHTML = '<p class="empty">Type a word to find it here.</p>'; return; }
    const hits = threadWith(peer).filter((m) => !m.deleted_at && (m.body || '').toLowerCase().includes(q)).slice(-40).reverse();
    box.innerHTML = hits.length
      ? hits.map((m) => '<button class="search-hit" type="button" data-jump="' + esc(m.id) + '">'
        + '<span class="search-hit-who">' + esc(m.sender === S.me.id ? 'You' : nameOf(S.profiles.get(peer) || {})) + ' \u00b7 ' + esc(fmtClock(m.created_at)) + '</span>'
        + '<span class="search-hit-body">' + esc((m.body || '').slice(0, 90)) + '</span></button>').join('')
      : '<p class="empty">Nothing matches that.</p>';
  };
  inp.addEventListener('input', run);
  run();
  setTimeout(() => inp.focus(), 80);
  el.addEventListener('click', (ev) => {
    const j = ev.target.closest('[data-jump]');
    if (j) { el.remove(); jumpToMessage(j.getAttribute('data-jump')); return; }
    if (ev.target === el || ev.target.closest('[data-cs-cancel]')) el.remove();
  });
}

/* --- message effects: the animation rides on the bubble and travels with it --- */
/* ids whose bubble has already been drawn on this device, so the entrance
   animation plays once per message and not on every re-render */
const drawnBubbles = new Set();

const EFFECTS = [['slam', 'Slam'], ['loud', 'Loud'], ['gentle', 'Gentle'], ['confetti', 'Confetti'], ['invisible', 'Invisible']];

/* Invisible ink: the bubble arrives blurred and clears when it is tapped. The
   listener is delegated once, so a re-render never loses it. */
document.addEventListener('click', (ev) => {
  const bubble = ev.target.closest && ev.target.closest('.bubble.fx-invisible');
  if (bubble) bubble.classList.toggle('is-revealed');
}, true);
function openEffectSheet() {
  const el = document.createElement('div');
  el.className = 'sheet';
  el.innerHTML = '<div class="sheet-panel"><p class="sheet-cap">Send with an effect</p>'
    + EFFECTS.map(([k, l]) => '<button class="sheet-opt' + (S.effect === k ? ' is-on' : '') + '" type="button" data-fx="' + k + '">' + l + '</button>').join('')
    + '<button class="sheet-opt' + (S.effect ? '' : ' is-on') + '" type="button" data-fx="">None</button>'
    + '<button class="sheet-opt sheet-cancel" type="button" data-fx-cancel="1">Cancel</button></div>';
  document.body.appendChild(el);
  el.addEventListener('click', (ev) => {
    if (ev.target === el || ev.target.closest('[data-fx-cancel]')) { el.remove(); return; }
    const b = ev.target.closest('[data-fx]');
    if (!b) return;
    S.effect = b.getAttribute('data-fx') || null;
    el.remove();
    paintEffectBtn();
    toast(S.effect ? 'The next message goes out with ' + S.effect : 'Effect off');
  });
}
function paintEffectBtn() {
  const b = $('#send-btn');
  if (b) b.classList.toggle('has-fx', !!S.effect);
}

/* --- stickers --- */
function openStickerSheet() {
  const el = document.createElement('div');
  el.className = 'sheet sheet-tall';
  el.innerHTML = '<div class="sheet-panel"><p class="sheet-cap">Stickers</p>'
    + '<div class="sticker-grid">'
    + (S.stickers.length
      ? S.stickers.map((s) => '<button class="sticker-cell" type="button" data-sticker="' + esc(s.url) + '"><img src="' + esc(s.url) + '" alt=""></button>').join('')
      : '<p class="empty">No stickers yet. Make one from a photo.</p>')
    + '</div>'
    + '<button class="sheet-opt" type="button" data-sticker-new="1">Make a sticker from a photo</button>'
    + '<button class="sheet-opt sheet-cancel" type="button" data-sticker-cancel="1">Close</button></div>';
  document.body.appendChild(el);
  el.addEventListener('click', (ev) => {
    if (ev.target === el || ev.target.closest('[data-sticker-cancel]')) { el.remove(); return; }
    if (ev.target.closest('[data-sticker-new]')) { el.remove(); pickStickerPhoto(); return; }
    const b = ev.target.closest('[data-sticker]');
    if (b) { el.remove(); sendSticker(b.getAttribute('data-sticker')); }
  });
}
function pickStickerPhoto() {
  const inp = document.createElement('input');
  inp.type = 'file';
  inp.accept = 'image/*';
  inp.addEventListener('change', () => { const f = inp.files && inp.files[0]; if (f) makeSticker(f); });
  inp.click();
}
function cropToSquare(file) {
  return new Promise((resolve, reject) => {
    const img = new Image();
    img.onload = () => {
      try {
        const side = Math.min(img.width, img.height);
        const size = Math.min(512, side);
        const cv = document.createElement('canvas');
        cv.width = size; cv.height = size;
        cv.getContext('2d').drawImage(img, (img.width - side) / 2, (img.height - side) / 2, side, side, 0, 0, size, size);
        cv.toBlob((b) => (b ? resolve(b) : reject(new Error('no blob'))), 'image/png');
      } catch (e) { reject(e); }
    };
    img.onerror = () => reject(new Error('bad image'));
    img.src = URL.createObjectURL(file);
  });
}
async function makeSticker(file) {
  toast('Making your sticker\u2026');
  try {
    const blob = await cropToSquare(file);
    const path = S.me.id + '/sticker-' + Date.now() + '.png';
    const url = await uploadMedia(path, blob);
    const res = await db.from('stickers').insert({ owner: S.me.id, url }).select().single();
    if (res.error) { console.warn('hush: sticker', res.error); toast('Could not save that sticker.'); return; }
    S.stickers.unshift(res.data);
    toast('Sticker saved');
    openStickerSheet();
  } catch (err) {
    console.warn('hush: sticker failed', err);
    toast('Could not make that sticker.');
  }
}
async function sendSticker(url) {
  if (!url || !S.me) return;
  if (S.activeGroup) {
    const res = await db.from('group_messages').insert({ group_id: S.activeGroup, sender: S.me.id, body: null, attachment_url: url, attachment_type: 'image', attachment_meta: { sticker: true } }).select().single();
    if (res.error) { toast('Could not send that sticker.'); return; }
    if (!S.groupMessages.some((m) => m.id === res.data.id)) S.groupMessages.push(res.data);
    renderThread(); renderChats(); sendFeedback();
    return;
  }
  if (!S.activePeer) return;
  const dis = disappearSeconds(S.activePeer);
  const row = { sender: S.me.id, recipient: S.activePeer, body: null, attachment_url: url, attachment_type: 'image', attachment_meta: { sticker: true } };
  if (dis) row.expires_at = new Date(Date.now() + dis * 1000).toISOString();
  const res = await db.from('messages').insert(row).select().single();
  if (res.error) { console.warn('hush: sticker send', res.error); toast('Could not send that sticker.'); return; }
  if (S.messages.every((x) => x.id !== res.data.id)) S.messages.push(res.data);
  renderThread(); renderChats(); sendFeedback();
}

/* --- mood on the profile --- */
const MOODS = ['\ud83d\ude0c Chill', '\ud83d\udd25 Locked in', '\ud83d\ude34 Low energy', '\ud83c\udfa7 In my head', '\u2728 Good day', '\ud83d\udcac Talkative'];
function openMoodSheet() {
  const cur = (S.me && S.me.mood) || '';
  const el = document.createElement('div');
  el.className = 'sheet';
  el.innerHTML = '<div class="sheet-panel"><p class="sheet-cap">Your mood</p>'
    + MOODS.map((m) => '<button class="sheet-opt' + (m === cur ? ' is-on' : '') + '" type="button" data-mood="' + esc(m) + '">' + esc(m) + '</button>').join('')
    + '<button class="sheet-opt" type="button" data-mood="">Clear</button>'
    + '<button class="sheet-opt sheet-cancel" type="button" data-mood-cancel="1">Cancel</button></div>';
  document.body.appendChild(el);
  el.addEventListener('click', (ev) => {
    if (ev.target === el || ev.target.closest('[data-mood-cancel]')) { el.remove(); return; }
    const b = ev.target.closest('[data-mood]');
    if (!b) return;
    el.remove();
    setMood(b.getAttribute('data-mood') || '');
  });
}
async function setMood(mood) {
  if (!S.me) return;
  const res = await db.from('profiles').update({ mood: mood || null }).eq('id', S.me.id);
  if (res.error) { console.warn('hush: mood', res.error); toast('Could not save your mood.'); return; }
  S.me.mood = mood || null;
  renderProfile();
  toast(mood ? 'Mood set' : 'Mood cleared');
}

/* --- wiring: one delegated handler keeps this out of the main wire() --- */
document.addEventListener('click', (ev) => {
  const t = ev.target.closest('[data-thread-menu],[data-mood-open],[data-pinned-open],[data-opt-sticker],[data-archived-toggle],[data-calls-open]');
  if (!t) return;
  ev.preventDefault();
  if (t.hasAttribute('data-thread-menu')) { openThreadMenu(); return; }
  if (t.hasAttribute('data-mood-open')) { openMoodSheet(); return; }
  if (t.hasAttribute('data-pinned-open')) {
    if (S.activeGroup) openGroupPinsSheet();
    else if (S.activePeer) openMarkedSheet(S.activePeer, 'pin', 'Pinned messages');
    return;
  }
  if (t.hasAttribute('data-opt-sticker')) { closeSheet(); openStickerSheet(); return; }
  if (t.hasAttribute('data-archived-toggle')) { S.showArchived = !S.showArchived; renderChats(); return; }
  if (t.hasAttribute('data-calls-open')) { callsSheet(); }
});

/* The chat menu is bound to its own button as well as to the delegated handler
   above. Two paths on purpose: if anything ever swallows the click before it
   reaches the document, the button still opens its menu. */
(function () {
  const btn = document.getElementById('thread-menu');
  if (btn) {
    btn.addEventListener('click', (ev) => {
      ev.preventDefault();
      ev.stopPropagation();
      openThreadMenu();
    });
  }
  const pin = document.getElementById('pinned-bar');
  if (pin) {
    pin.addEventListener('click', (ev) => {
      ev.preventDefault();
      ev.stopPropagation();
      if (S.activeGroup) openGroupPinsSheet();
      else if (S.activePeer) openMarkedSheet(S.activePeer, 'pin', 'Pinned messages');
    });
  }
})();

/* press and hold the send button to pick an effect */
(function () {
  const b = document.getElementById('send-btn');
  if (!b) return;
  let timer = null;
  b.addEventListener('pointerdown', () => {
    clearTimeout(timer);
    timer = setTimeout(() => { timer = null; openEffectSheet(); }, 480);
  });
  ['pointerup', 'pointercancel', 'pointerleave'].forEach((e) => b.addEventListener(e, () => { if (timer) { clearTimeout(timer); timer = null; } }));
})();

/* a disappearing message goes away while the chat is open */
let liveThreadCount = -1;
setInterval(() => {
  if (!S.activePeer || S.activeGroup) return;
  if ($('#thread').hidden) return;
  const n = threadWith(S.activePeer).length;
  if (liveThreadCount !== -1 && n !== liveThreadCount) renderThread();
  liveThreadCount = n;
}, 15000);

/* The bar is a claim about the network, so it has to be re-tested rather than
   left as whatever last failed. One failed request during boot used to leave it
   up for the rest of the session with nothing in the console to explain it, and
   nothing but an 'online' event would ever clear it. */
async function recheckOnline() {
  const bar = document.getElementById('offline-bar');
  if (!bar || bar.hidden) return;
  if (!navigator.onLine) return;
  let ok = false;
  try {
    const r = await fetch(SUPABASE_URL + '/rest/v1/', {
      method: 'HEAD', cache: 'no-store',
      headers: { apikey: SUPABASE_KEY, Authorization: 'Bearer ' + SUPABASE_KEY }
    });
    ok = r.status > 0 && r.status < 500;
  } catch (e) { ok = false; }
  if (!ok) return;
  try { if (outbox().length) await flushOutbox(); } catch (e) {}
  if (!outbox().length) setOffline(false, 0);
}

window.addEventListener('online', function () {
  setOffline(false, 0);
  flushOutbox().catch(() => {});
});
/* and a slow check while the bar is up, so a signal that came back without an
   online event, or a request that failed on its own, does not stick */
window.__hushOnlineTimer = setInterval(function () {
  if (!document.hidden) recheckOnline().catch(() => {});
}, 20000);
document.addEventListener('visibilitychange', function () {
  if (!document.hidden) recheckOnline().catch(() => {});
});
window.addEventListener('offline', function () {
  setOffline(true, outbox().length);
});

fitShell();
init();


/* ---------------- stories: 24 hours, then gone ---------------- */

const STORY_AUDIENCES = [['everyone', 'Everyone'], ['friends', 'Friends'], ['only_me', 'Only me']];

function storyAudienceLabel(a) {
  return a === 'only_me' ? 'Only me' : a === 'friends' ? 'Friends' : 'Everyone';
}

async function loadStories() {
  if (!S.me) return;
  const { data, error } = await db.from('stories')
    .select('*')
    .gt('expires_at', new Date().toISOString())
    .order('created_at', { ascending: true });
  if (error) { console.warn('hush: stories', error); return; }
  S.stories = data || [];
  S.storyViews = new Map();
  const seen = new Set();

  const mineIds = S.stories.filter((s) => s.owner === S.me.id).map((s) => s.id);
  if (mineIds.length) {
    /* the owner may read every view row for their own stories: that is the
       viewer list */
    const { data: rows } = await db.from('story_views').select('story_id,viewer,seen_at').in('story_id', mineIds);
    (rows || []).forEach((v) => {
      const list = S.storyViews.get(v.story_id) || [];
      list.push(v);
      S.storyViews.set(v.story_id, list);
      if (v.viewer === S.me.id) seen.add(v.story_id);
    });
  }
  const otherIds = S.stories.filter((s) => s.owner !== S.me.id).map((s) => s.id);
  if (otherIds.length) {
    const { data: mine } = await db.from('story_views').select('story_id').in('story_id', otherIds).eq('viewer', S.me.id);
    (mine || []).forEach((v) => seen.add(v.story_id));
  }
  S.storySeen = seen;

  /* the row shows people, so make sure every story owner has a profile loaded
     even when they are not a friend whose profile we already fetched */
  const missing = [...new Set(S.stories.map((s) => s.owner))].filter((id) => !S.profiles.get(id));
  if (missing.length) {
    const { data: people } = await db.from('profiles').select('*').in('id', missing);
    (people || []).forEach((p) => S.profiles.set(p.id, p));
  }
  renderStories();
  if (S.storyOpen) paintStoryViewer();
}

function storiesByOwner() {
  const map = new Map();
  (S.stories || []).forEach((s) => {
    if (!map.has(s.owner)) map.set(s.owner, []);
    map.get(s.owner).push(s);
  });
  return map;
}

function renderStories() {
  const row = document.getElementById('stories-row');
  if (!row || !S.me) return;
  const byOwner = storiesByOwner();
  const mine = byOwner.get(S.me.id) || [];
  const others = [...byOwner.keys()].filter((id) => id !== S.me.id);
  const parts = [];

  const myUnseen = mine.some((s) => !S.storySeen.has(s.id));
  parts.push(`<button class="story-bub${mine.length ? (myUnseen ? ' is-unseen' : ' is-seen') : ' is-add'}" data-story-mine="1" aria-label="Your story">
      <span class="story-ring">${avatarHTML(S.me, 'av-56', false)}${mine.length ? '' : '<span class="story-plus">+</span>'}</span>
      <span class="story-name">Your story</span>
    </button>`);

  others.forEach((ownerId) => {
    const p = S.profiles.get(ownerId) || { id: ownerId, username: 'unknown' };
    const list = byOwner.get(ownerId) || [];
    const unseen = list.some((s) => !S.storySeen.has(s.id));
    parts.push(`<button class="story-bub ${unseen ? 'is-unseen' : 'is-seen'}" data-story-open="${esc(ownerId)}" aria-label="${esc(nameOf(p))}'s story">
        <span class="story-ring">${avatarHTML(p, 'av-56', false)}</span>
        <span class="story-name">${esc(nameOf(p))}</span>
      </button>`);
  });

  row.innerHTML = parts.join('');
  row.hidden = !S.me;
}

function openStoryFor(ownerId) {
  const list = storiesByOwner().get(ownerId) || [];
  if (!list.length) { pickStoryMedia(); return; }
  const firstUnseen = list.findIndex((s) => !S.storySeen.has(s.id));
  S.storyOpen = { ownerId, index: firstUnseen < 0 ? 0 : firstUnseen };
  paintStoryViewer();
}

function closeStoryViewer() {
  S.storyOpen = null;
  const el = document.getElementById('story-viewer');
  if (el) el.remove();
}

function storyStep(delta) {
  if (!S.storyOpen) return;
  const list = storiesByOwner().get(S.storyOpen.ownerId) || [];
  const next = S.storyOpen.index + delta;
  if (next < 0) return;
  if (next >= list.length) { closeStoryViewer(); return; }
  S.storyOpen.index = next;
  paintStoryViewer();
}

async function markStorySeen(story) {
  if (!S.me || story.owner === S.me.id || S.storySeen.has(story.id)) return;
  S.storySeen.add(story.id);
  const { error } = await db.from('story_views').insert({ story_id: story.id, viewer: S.me.id });
  if (error) { console.warn('hush: story view', error); return; }
  renderStories();
}

function paintStoryViewer() {
  const open = S.storyOpen;
  if (!open || !S.me) return;
  const list = storiesByOwner().get(open.ownerId) || [];
  const story = list[open.index];
  if (!story) { closeStoryViewer(); return; }
  const owner = S.profiles.get(story.owner) || S.me;
  const mine = story.owner === S.me.id;

  let el = document.getElementById('story-viewer');
  if (!el) {
    el = document.createElement('div');
    el.id = 'story-viewer';
    el.className = 'story-viewer';
    document.body.appendChild(el);
  }

  const bars = list.map((s, i) => `<span class="story-bar${i < open.index ? ' is-done' : ''}"><i style="width:${i === open.index ? '100' : '0'}%"></i></span>`).join('');
  const media = story.kind === 'video'
    ? `<video class="story-media" src="${esc(story.media_url)}" autoplay playsinline muted loop></video>`
    : `<img class="story-media" src="${esc(story.media_url)}" alt="">`;

  const viewers = mine ? (S.storyViews.get(story.id) || []) : [];
  const viewerList = mine
    ? `<div class="story-viewers"><p class="story-viewers-title">Seen by ${viewers.length}</p>${viewers.length ? viewers.map((v) => {
        const p = S.profiles.get(v.viewer) || { id: v.viewer, username: 'someone' };
        return `<div class="story-viewer-row"><span>${esc(nameOf(p))}</span><b>${esc(fmtListTime(v.seen_at))}</b></div>`;
      }).join('') : '<p class="hint-block">No one yet.</p>'}</div>`
    : '';

  el.innerHTML = `
    <div class="story-top">
      <div class="story-bars">${bars}</div>
      <div class="story-head">
        <span class="story-who">${avatarHTML(owner, 'av-36', false)}<b>${esc(mine ? 'Your story' : nameOf(owner))}</b></span>
        <span class="story-actions">
          <span class="story-aud">${esc(storyAudienceLabel(story.audience))}</span>
          ${mine ? '<button class="icon-btn" id="story-delete" aria-label="Delete story"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 7h16M9 7V5h6v2M6 7l1 13h10l1-13"/></svg></button>' : ''}
          <button class="icon-btn" id="story-close" aria-label="Close"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 6l12 12M18 6L6 18"/></svg></button>
        </span>
      </div>
    </div>
    <div class="story-stage">
      <button class="story-hit is-left" id="story-prev" aria-label="Previous"></button>
      ${media}
      <button class="story-hit is-right" id="story-next" aria-label="Next"></button>
      ${story.caption ? `<p class="story-caption">${esc(story.caption)}</p>` : ''}
    </div>
    ${viewerList}`;

  el.querySelector('#story-close').onclick = closeStoryViewer;
  el.querySelector('#story-next').onclick = () => storyStep(1);
  el.querySelector('#story-prev').onclick = () => storyStep(-1);
  const del = el.querySelector('#story-delete');
  if (del) del.onclick = () => deleteStory(story);
  markStorySeen(story);
}

async function deleteStory(story) {
  if (!S.me || story.owner !== S.me.id) return;
  /* remove the media too, so a deleted story does not leave its photo behind */
  try {
    const marker = '/storage/v1/object/public/media/';
    const at = (story.media_url || '').indexOf(marker);
    if (at >= 0) {
      const path = story.media_url.slice(at + marker.length);
      await db.storage.from('media').remove([path]);
    }
  } catch (err) { console.warn('hush: story media delete', err); }
  const { error } = await db.from('stories').delete().eq('id', story.id);
  if (error) { toast('Could not delete that story.'); return; }
  S.stories = S.stories.filter((s) => s.id !== story.id);
  toast('Story deleted');
  const list = storiesByOwner().get(S.me.id) || [];
  if (!list.length) closeStoryViewer(); else storyStep(0);
  renderStories();
}

function pickStoryMedia() {
  const input = document.createElement('input');
  input.type = 'file';
  input.accept = 'image/*,video/*';
  input.onchange = () => {
    const file = input.files && input.files[0];
    if (file) openStoryPost(file);
  };
  input.click();
}

function openStoryPost(file) {
  const el = document.createElement('div');
  el.className = 'sheet';
  el.id = 'story-post-sheet';
  const isVideo = (file.type || '').startsWith('video');
  el.innerHTML = `<div class="sheet-panel">
      <p class="sheet-cap">New story</p>
      <p class="hint-block">It disappears after 24 hours.</p>
      <div class="story-aud-pick">${STORY_AUDIENCES.map(([k, l]) =>
        `<button class="status-chip${k === 'friends' ? ' is-on' : ''}" type="button" data-story-aud="${k}">${l}</button>`).join('')}</div>
      <button class="btn btn-primary btn-block" id="story-post-go" type="button">Post story</button>
      <button class="sheet-opt sheet-cancel" id="story-post-cancel" type="button">Cancel</button>
    </div>`;
  document.body.appendChild(el);
  let audience = 'friends';
  el.addEventListener('click', (ev) => {
    if (ev.target === el || ev.target.closest('#story-post-cancel')) { el.remove(); return; }
    const aud = ev.target.closest('[data-story-aud]');
    if (aud) {
      audience = aud.getAttribute('data-story-aud');
      el.querySelectorAll('[data-story-aud]').forEach((b) => b.classList.toggle('is-on', b === aud));
      return;
    }
    if (ev.target.closest('#story-post-go')) {
      el.remove();
      publishStory(file, audience, isVideo);
    }
  });
}

async function publishStory(file, audience, isVideo) {
  if (!S.me) return;
  toast('Posting your story…');
  try {
    const ext = isVideo ? 'mp4' : (file.type === 'image/png' ? 'png' : 'jpg');
    const path = S.me.id + '/story-' + Date.now() + '.' + ext;
    const url = await uploadMedia(path, file);
    const { error } = await db.from('stories').insert({
      owner: S.me.id,
      kind: isVideo ? 'video' : 'image',
      media_url: url,
      audience
    });
    if (error) { toast('Could not post that story.'); console.warn('hush: story post', error); return; }
    await loadStories();
    toast(audience === 'only_me' ? 'Posted, only you can see it' : audience === 'friends' ? 'Posted for friends' : 'Posted');
  } catch (err) {
    console.warn('hush: story failed', err);
    toast('Could not post that story.');
  }
}

/* ---------------- what the owner panel controls, read by every client ----------------
   Announcements, maintenance and the feature switches live in the database. This
   block reads them, shows what is live, and refuses nothing itself: the server is
   what actually enforces a switch. It is deliberately additive and defensive, so a
   failure here never stops the app from working. */
(function ownerState() {
  window.__hushDb = db;
  const seen = new Set(JSON.parse(localStorage.getItem('hush.noticesSeen') || '[]'));

  function bannerEl() {
    let el = document.getElementById('owner-banner');
    if (!el) {
      el = document.createElement('div');
      el.id = 'owner-banner';
      el.style.cssText = 'position:fixed;left:0;right:0;top:env(safe-area-inset-top);z-index:70;padding:8px 12px;'
        + 'display:flex;flex-direction:column;gap:6px;pointer-events:none;font:13.5px/1.35 -apple-system,BlinkMacSystemFont,sans-serif';
      document.body.appendChild(el);
    }
    return el;
  }

  function drawBanner(list) {
    const el = bannerEl();
    el.innerHTML = '';
    list.forEach((a) => {
      const id = 'ann-' + a.id;
      if (localStorage.getItem(id)) return;
      const row = document.createElement('div');
      row.style.cssText = 'pointer-events:auto;display:flex;gap:10px;align-items:flex-start;padding:10px 12px;border-radius:14px;'
        + 'background:rgba(255,184,107,.14);border:1px solid rgba(255,184,107,.45);color:#ffe6c7;backdrop-filter:blur(12px)';
      const txt = document.createElement('div');
      txt.textContent = a.body;
      txt.style.cssText = 'flex:1;min-width:0';
      const x = document.createElement('button');
      x.textContent = '×';
      x.style.cssText = 'background:none;border:0;color:inherit;font-size:18px;line-height:1;padding:0 2px';
      x.onclick = () => { localStorage.setItem(id, '1'); row.remove(); };
      row.appendChild(txt); row.appendChild(x);
      el.appendChild(row);
    });
  }

  function maintenance(on, message) {
    let el = document.getElementById('owner-maint');
    if (!on) { if (el) el.remove(); return; }
    if (!el) {
      el = document.createElement('div');
      el.id = 'owner-maint';
      el.style.cssText = 'position:fixed;inset:0;z-index:9998;display:grid;place-items:center;padding:28px;text-align:center;'
        + 'background:#07070a;color:#f3f3f7;font:15px/1.5 -apple-system,BlinkMacSystemFont,sans-serif';
      document.body.appendChild(el);
    }
    el.innerHTML = '<div><div style="font-size:34px;margin-bottom:12px">🛠</div><div style="font-size:18px;font-weight:700;margin-bottom:6px">Hush is paused</div>'
      + '<div style="color:#8b8b93">' + (message || 'Back in a few minutes.') + '</div></div>';
  }

  function switches(flags) {
    const row = document.getElementById('stories-row');
    if (row) row.style.display = flags.stories === false ? 'none' : '';
  }

  async function tick() {
    try {
      if (typeof db === 'undefined') return;
      const { data, error } = await db.rpc('app_public_state');
      if (error || !data) return;
      drawBanner(data.announcements || []);
      const web = (data.platforms || {}).web || {};
      maintenance(!!web.maintenance, web.message);
      switches(data.flags || {});
      if (!S.me) return;
      const { data: mine } = await db.rpc('my_notices');
      if (Array.isArray(mine) && mine.length) {
        const fresh = mine.filter((n) => !seen.has(n.id));
        fresh.forEach((n) => { if (typeof window.toast === 'function') window.toast(n.body); seen.add(n.id); });
        localStorage.setItem('hush.noticesSeen', JSON.stringify([...seen].slice(-200)));
        if (fresh.length) db.rpc('notices_seen', { p_ids: fresh.map((n) => n.id) }).then(() => {});
      }
    } catch (e) { /* never let this break the app */ }
  }

  function report(where, err) {
    try {
      if (typeof db === 'undefined') return;
      db.rpc('log_error', {
        p_where: where,
        p_message: String((err && (err.message || err.reason)) || err || 'unknown').slice(0, 400),
        p_detail: String((err && err.stack) || '').slice(0, 3000),
        p_platform: 'web'
      }).then(() => {});
    } catch (e) {}
  }

  window.addEventListener('error', (e) => report('window.onerror ' + (location.pathname || ''), e.error || e.message));
  window.addEventListener('unhandledrejection', (e) => report('unhandledrejection ' + (location.pathname || ''), e.reason));

  setTimeout(tick, 2500);
  setInterval(tick, 60000);
  /* role badges are one call for everyone, so they load once the app is up and
     refresh on the same minute cadence as the rest of this block */
  setTimeout(() => { try { loadRoleBadges(); } catch (e) {} }, 1800);
  setInterval(() => { try { loadRoleBadges(); } catch (e) {} }, 60000);
})();
