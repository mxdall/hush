/* Hush owner panel.
   Two locks, both real: the account has to be the owner, and the server has to
   hand out an elevated session after checking the passphrase. This page never
   trusts its own state: every action goes through a server function that
   re-checks the session, and the session id lives in sessionStorage so closing
   the tab drops it. */

const SUPABASE_URL = 'https://qgdicbumwnqahjxunlma.supabase.co';
const SUPABASE_KEY = 'sb_publishable_NG2WJjrm8GZln2cGJtO0dA_Ik0KyUwx';
const db = window.supabase.createClient(SUPABASE_URL, SUPABASE_KEY, {
  auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: false }
});

const $ = (s) => document.querySelector(s);
const esc = (v) => String(v ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const SESSION_KEY = 'hush.owner.session';
const IDLE_MS = 10 * 60 * 1000;

let session = sessionStorage.getItem(SESSION_KEY) || null;
let tab = 'numbers';
let idleTimer = null;
let people = [];
let search = '';

function say(el, text, kind) {
  const node = $(el);
  if (!node) return;
  node.textContent = text || '';
  node.className = 'op-msg' + (kind ? ' is-' + kind : '');
}

function touchIdle() {
  clearTimeout(idleTimer);
  idleTimer = setTimeout(() => { lock('Locked after 10 minutes of no activity.'); }, IDLE_MS);
}

async function call(fn, args) {
  const { data, error } = await db.rpc(fn, args || {});
  if (error) throw new Error(error.message || 'the server refused that');
  return data;
}

async function lock(reason) {
  if (session) { try { await call('owner_lock', { p_session: session }); } catch (e) { /* already gone */ } }
  session = null;
  sessionStorage.removeItem(SESSION_KEY);
  $('#op-panel').hidden = true;
  $('#op-gate').hidden = false;
  $('#op-lock').hidden = true;
  $('#op-who').textContent = 'locked';
  say('#op-gate-msg', reason || '', reason ? 'bad' : '');
  $('#op-pass').value = '';
}

/* A passphrase copied on a phone can arrive with a wrapping newline, a stray
   space or the quotes a share sheet adds. None of those are part of the secret,
   so strip them before it goes to the server. */
function cleanPass(v) {
  return String(v || '').replace(/^[\s"'`\u2018\u2019\u201c\u201d]+/, '').replace(/[\s"'`\u2018\u2019\u201c\u201d]+$/, '').replace(/\s+/g, '');
}

async function unlock() {
  const pass = cleanPass($('#op-pass').value);
  if (!pass) { say('#op-gate-msg', 'Type the passphrase.', 'bad'); return; }
  say('#op-gate-msg', 'Checking…');
  try {
    const out = await call('owner_elevate', { p_pass: pass, p_device: 'web' });
    session = out.session;
    sessionStorage.setItem(SESSION_KEY, session);
    $('#op-pass').value = '';
    say('#op-gate-msg', '');
    await openPanel();
  } catch (e) {
    say('#op-gate-msg', e.message, 'bad');
  }
}

async function openPanel() {
  $('#op-gate').hidden = true;
  $('#op-panel').hidden = false;
  $('#op-lock').hidden = false;
  const { data: { user } } = await db.auth.getUser();
  $('#op-who').textContent = 'unlocked · ' + (user ? user.email : 'owner');
  touchIdle();
  render();
}

async function render() {
  const body = $('#op-body');
  body.innerHTML = '<div class="op-card">Loading…</div>';
  try {
    if (tab === 'numbers') body.innerHTML = await numbersTab();
    if (tab === 'people') body.innerHTML = await peopleTab();
    if (tab === 'broadcast') body.innerHTML = broadcastTab();
    if (tab === 'switches') body.innerHTML = await switchesTab();
    if (tab === 'platforms') body.innerHTML = await platformsTab();
    if (tab === 'audit') body.innerHTML = await auditTab();
  } catch (e) {
    body.innerHTML = '<div class="op-card"><div class="op-msg is-bad">' + esc(e.message) + '</div></div>';
    if (/session|open the panel|expired|locked/i.test(e.message)) await lock(e.message);
  }
}

const NUM_LABELS = [
  ['users', 'accounts'], ['online', 'online now'], ['new_7d', 'joined this week'],
  ['messages', 'messages all time'], ['messages_24h', 'messages today'],
  ['calls_24h', 'calls today'], ['group_calls_24h', 'group calls today'],
  ['groups', 'groups'], ['stories_live', 'stories live'], ['videos', 'videos'],
  ['friendships', 'friendships'], ['reports', 'reports'], ['banned', 'suspended'],
  ['testers', 'testers'], ['owners', 'owners']
];

async function numbersTab() {
  const s = await call('owner_stats', { p_session: session });
  return '<div class="op-card"><div class="op-grid">' +
    NUM_LABELS.map(([k, label]) => '<div class="op-num"><b>' + (s[k] ?? 0) + '</b><span>' + label + '</span></div>').join('') +
    '</div></div>' +
    '<div class="op-card"><p class="op-label">Danger zone</p>' +
    '<div class="op-row"><div><div class="who">Delete a message by id</div><div class="meta">Needs a passphrase entered in the last 5 minutes</div></div>' +
    '<button class="op-btn is-danger" id="op-del-msg">Delete</button></div></div>';
}

async function peopleTab() {
  people = await call('owner_users', { p_session: session, p_query: search || null, p_limit: 40 });
  return '<div class="op-card">' +
    '<input class="op-input" id="op-search" placeholder="Search username or name" value="' + esc(search) + '" />' +
    '<div style="margin-top:12px">' + (people.length ? people.map((p) => `
      <div class="op-row">
        <div>
          <div class="who">${esc(p.display_name || p.username)} ${p.banned ? '<span class="op-msg is-bad" style="display:inline">suspended</span>' : ''}</div>
          <div class="meta">@${esc(p.username)} · ${esc(p.role)} · ${p.sent} sent · joined ${esc((p.created_at || '').slice(0, 10))}</div>
        </div>
        <div style="display:flex; gap:6px; flex-wrap:wrap; justify-content:flex-end">
          <button class="op-btn" data-role="tester" data-id="${p.id}">Tester</button>
          <button class="op-btn" data-role="member" data-id="${p.id}">Member</button>
          <button class="op-btn ${p.banned ? '' : 'is-danger'}" data-ban="${p.banned ? '0' : '1'}" data-id="${p.id}">${p.banned ? 'Unsuspend' : 'Suspend'}</button>
        </div>
      </div>`).join('') : '<div class="op-sub">Nobody matched that.</div>') + '</div></div>';
}

function broadcastTab() {
  return `<div class="op-card">
      <p class="op-label">Announcement</p>
      <textarea class="op-text" id="op-shout" placeholder="What everyone should see at the top of Hush"></textarea>
      <div style="display:flex; gap:10px; margin-top:12px">
        <button class="op-btn is-go" id="op-shout-send" style="flex:1">Post it</button>
        <button class="op-btn" id="op-shout-clear">Clear all</button>
      </div>
      <div class="op-msg" id="op-shout-msg"></div>
    </div>`;
}

async function switchesTab() {
  const flags = await call('owner_flags', { p_session: session });
  const known = ['video_upload', 'stories', 'group_calls', 'voice_memos', 'stickers', 'effects', 'signups_open'];
  const all = known.map((k) => flags.find((f) => f.key === k) || { key: k, enabled: false, note: null });
  return '<div class="op-card"><p class="op-label">Feature switches</p>' +
    all.map((f) => `<div class="op-row"><div><div class="who">${esc(f.key)}</div><div class="meta">${f.enabled ? 'on' : 'off'}</div></div>
      <button class="op-btn ${f.enabled ? 'is-danger' : 'is-go'}" data-flag="${esc(f.key)}" data-on="${f.enabled ? '0' : '1'}">${f.enabled ? 'Turn off' : 'Turn on'}</button></div>`).join('') +
    '</div>';
}

async function platformsTab() {
  const rows = await call('owner_app_config', { p_session: session });
  const get = (p) => rows.find((r) => r.platform === p) || { platform: p, min_version: '', latest_version: '', maintenance: false, message: '' };
  return ['ios', 'android', 'web'].map((p) => {
    const c = get(p);
    return `<div class="op-card">
      <p class="op-label">${p}</p>
      <div style="display:grid; grid-template-columns:1fr 1fr; gap:10px">
        <input class="op-input" id="op-min-${p}" placeholder="minimum version" value="${esc(c.min_version || '')}" />
        <input class="op-input" id="op-latest-${p}" placeholder="latest version" value="${esc(c.latest_version || '')}" />
      </div>
      <input class="op-input" id="op-msg-${p}" style="margin-top:10px" placeholder="message shown in the app" value="${esc(c.message || '')}" />
      <div class="op-row"><div><div class="who">Maintenance mode</div><div class="meta">${c.maintenance ? 'on' : 'off'}</div></div>
        <button class="op-btn is-go" data-appcfg="${p}">Save</button></div>
      <div class="op-row"><div class="who">Maintenance</div>
        <button class="op-btn ${c.maintenance ? 'is-danger' : ''}" data-maint="${p}" data-on="${c.maintenance ? '0' : '1'}">${c.maintenance ? 'Turn off' : 'Turn on'}</button></div>
    </div>`;
  }).join('');
}

async function auditTab() {
  const rows = await call('owner_audit_list', { p_session: session, p_limit: 60 });
  return '<div class="op-card op-audit">' + (rows.length ? rows.map((r) => `
    <div class="op-row"><div>
      <div class="who">${esc(r.action)}${r.target ? ' · ' + esc(String(r.target).slice(0, 8)) : ''}</div>
      <div class="meta">${esc(r.actor_name || 'owner')} · <span class="at">${esc(new Date(r.at).toLocaleString())}</span></div>
    </div></div>`).join('') : '<div class="op-sub">Nothing yet.</div>') + '</div>';
}

document.addEventListener('click', async (e) => {
  const t = e.target;
  if (t.id === 'op-open') { await unlock(); return; }
  if (t.id === 'op-lock') { await lock('Locked.'); return; }
  if (t.dataset && t.dataset.tab) {
    tab = t.dataset.tab;
    document.querySelectorAll('.op-tab').forEach((b) => b.classList.toggle('is-on', b === t));
    touchIdle(); await render(); return;
  }
  touchIdle();
  try {
    if (t.dataset && t.dataset.role) {
      await call('owner_set_role', { p_session: session, p_user: t.dataset.id, p_role: t.dataset.role });
      await render(); return;
    }
    if (t.dataset && t.dataset.ban) {
      await call('owner_set_ban', { p_session: session, p_user: t.dataset.id, p_banned: t.dataset.ban === '1' });
      await render(); return;
    }
    if (t.id === 'op-shout-send') {
      const body = $('#op-shout').value.trim();
      if (!body) { say('#op-shout-msg', 'Write something first.', 'bad'); return; }
      await call('owner_shout', { p_session: session, p_body: body, p_kind: 'info' });
      $('#op-shout').value = '';
      say('#op-shout-msg', 'Posted. Every app will show it.', 'good'); return;
    }
    if (t.id === 'op-shout-clear') {
      const state = await call('app_public_state');
      for (const a of (state.announcements || [])) await call('owner_shout_off', { p_session: session, p_id: a.id });
      say('#op-shout-msg', 'Cleared.', 'good'); return;
    }
    if (t.dataset && t.dataset.flag) {
      await call('owner_set_flag', { p_session: session, p_key: t.dataset.flag, p_enabled: t.dataset.on === '1' });
      await render(); return;
    }
    if (t.dataset && t.dataset.appcfg) {
      const p = t.dataset.appcfg;
      await call('owner_set_app_config', {
        p_session: session, p_platform: p,
        p_min: $('#op-min-' + p).value.trim() || null,
        p_latest: $('#op-latest-' + p).value.trim() || null,
        p_maintenance: false,
        p_message: $('#op-msg-' + p).value.trim() || null
      });
      await render(); return;
    }
    if (t.dataset && t.dataset.maint) {
      const p = t.dataset.maint;
      const rows = await call('owner_app_config', { p_session: session });
      const c = rows.find((r) => r.platform === p) || {};
      await call('owner_set_app_config', {
        p_session: session, p_platform: p,
        p_min: c.min_version || null, p_latest: c.latest_version || null,
        p_maintenance: t.dataset.on === '1', p_message: c.message || null
      });
      await render(); return;
    }
    if (t.id === 'op-del-msg') {
      const id = prompt('Message id to delete');
      if (!id) return;
      await call('owner_delete_message', { p_session: session, p_message: id.trim() });
      alert('Deleted.'); return;
    }
  } catch (err) {
    if (/session|panel|expired|locked|passphrase again/i.test(err.message)) { await lock(err.message); return; }
    alert(err.message);
  }
});

document.addEventListener('input', (e) => {
  if (e.target.id === 'op-search') {
    clearTimeout(window.__opSearch);
    window.__opSearch = setTimeout(async () => { search = e.target.value.trim(); await render(); $('#op-search')?.focus(); }, 350);
  }
});

document.addEventListener('keydown', (e) => {
  if (e.key === 'Enter' && e.target.id === 'op-pass') unlock();
  touchIdle();
});

(async function start() {
  const { data: { session: auth } } = await db.auth.getSession();
  if (!auth) { say('#op-gate-msg', 'Sign in to Hush first, in the app, then come back.', 'bad'); return; }
  const { data: me } = await db.from('profiles').select('role, username').eq('id', auth.user.id).maybeSingle();
  if (!me || me.role !== 'owner') {
    say('#op-gate-msg', 'This panel is for the owner account only.', 'bad');
    $('#op-pass').disabled = true;
    $('#op-open').disabled = true;
    return;
  }
  if (session) {
    try { await call('owner_session_state', { p_session: session }); await openPanel(); return; }
    catch (e) { session = null; sessionStorage.removeItem(SESSION_KEY); }
  }
  $('#op-pass').focus();
})();
