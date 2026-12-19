/* Hush owner panel.
   Two locks, both real: the account has to be the owner, and the server has to
   hand out an elevated session after checking the passphrase. Nothing here
   trusts its own state: every action goes through a server function that
   re-checks the session, and the session id lives in sessionStorage so closing
   the tab drops it. */

const SUPABASE_URL = 'https://qgdicbumwnqahjxunlma.supabase.co';
const SUPABASE_KEY = 'sb_publishable_NG2WJjrm8GZln2cGJtO0dA_Ik0KyUwx';
const db = window.supabase.createClient(SUPABASE_URL, SUPABASE_KEY, {
  auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: false }
});

const $ = (s, r = document) => r.querySelector(s);
const $$ = (s, r = document) => Array.from(r.querySelectorAll(s));
const esc = (v) => String(v ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const BUILD = 'build 2026-12-16 00:21 · panel v5';
const SESSION_KEY = 'hush.owner.session';
const IDLE_MS = 10 * 60 * 1000;

const S = {
  session: sessionStorage.getItem(SESSION_KEY) || null,
  tab: 'numbers',
  people: [],
  search: '',
  roles: null,
  shout: '',
  notify: '',
  word: '',
  msgq: '',
  flash: null,
  person: null,
  pickRole: null,
  test: ''
};
let idleTimer = null;

/* ---------------------------------------------------------------- helpers */

function stamp() {
  const a = $('#op-build'); if (a) a.textContent = BUILD;
  const b = $('#op-build2'); if (b) b.textContent = BUILD.replace('build ', '');
}

function whoLine(html, bad) {
  const el = $('#op-gate-who');
  if (!el) return;
  el.innerHTML = html;
  el.classList.toggle('is-bad', !!bad);
}

function say(id, text, kind) {
  const node = $(id);
  if (!node) return;
  node.textContent = text || '';
  node.className = 'op-msg' + (kind ? ' is-' + kind : '');
}

function flash(text, kind) { S.flash = { text, kind: kind || 'good' }; }

function touchIdle() {
  clearTimeout(idleTimer);
  idleTimer = setTimeout(() => { lock('Locked after 10 minutes of no activity.'); }, IDLE_MS);
}

async function call(fn, args) {
  const { data, error } = await db.rpc(fn, args || {});
  if (error) throw new Error(error.message || 'the server refused that');
  return data;
}

function num(v) { return Number(v || 0).toLocaleString('en-US'); }
function bytes(n) {
  n = Number(n || 0);
  if (n > 1e9) return (n / 1e9).toFixed(1) + ' GB';
  if (n > 1e6) return (n / 1e6).toFixed(1) + ' MB';
  if (n > 1e3) return (n / 1e3).toFixed(0) + ' KB';
  return n + ' B';
}
function when(v) {
  if (!v) return '—';
  const d = new Date(v);
  const mins = Math.round((Date.now() - d.getTime()) / 60000);
  if (mins < 1) return 'just now';
  if (mins < 60) return mins + 'm ago';
  if (mins < 1440) return Math.round(mins / 60) + 'h ago';
  return d.toLocaleDateString();
}

/* ---------------------------------------------------------------- locks */

async function lock(reason) {
  if (S.session) { try { await call('owner_lock', { p_session: S.session }); } catch (e) { /* already gone */ } }
  S.session = null;
  sessionStorage.removeItem(SESSION_KEY);
  $('#op-shell').hidden = true;
  $('#op-gate').hidden = false;
  $('#op-sheet').innerHTML = '';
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
  say('#op-gate-msg', 'Checking the passphrase…');
  try {
    const out = await call('owner_elevate', { p_pass: pass, p_device: 'web' });
    S.session = out.session;
    sessionStorage.setItem(SESSION_KEY, S.session);
    $('#op-pass').value = '';
    say('#op-gate-msg', '');
    await openPanel();
  } catch (e) {
    const msg = String((e && e.message) || e || 'unknown error');
    if (/Failed to fetch|NetworkError|load failed/i.test(msg)) {
      say('#op-gate-msg', 'Could not reach the server (' + msg + '). Check the connection and press Unlock again.', 'bad');
    } else {
      say('#op-gate-msg', msg, 'bad');
    }
  }
}

async function openPanel() {
  $('#op-gate').hidden = true;
  $('#op-shell').hidden = false;
  const { data: { user } } = await db.auth.getUser();
  $('#op-who').textContent = 'unlocked · ' + (user ? user.email : 'owner');
  stamp();
  touchIdle();
  await render();
}

/* ---------------------------------------------------------------- render */

async function render() {
  const body = $('#op-body');
  if (!body) return;
  body.innerHTML = '<div class="op-loading">Loading…</div>';
  let html = '';
  try {
    if (S.tab === 'numbers') html = await tabNumbers();
    else if (S.tab === 'people') html = await tabPeople();
    else if (S.tab === 'roles') html = await tabRoles();
    else if (S.tab === 'moderation') html = await tabModeration();
    else if (S.tab === 'content') html = await tabContent();
    else if (S.tab === 'growth') html = await tabGrowth();
    else if (S.tab === 'safety') html = await tabSafety();
    else if (S.tab === 'platforms') html = await tabPlatforms();
    else if (S.tab === 'console') html = await tabConsole();
    else if (S.tab === 'fun') html = funTab();
    else if (S.tab === 'system') html = await tabSystem();
    else html = await tabAudit();
  } catch (e) {
    if (isSessionError(e)) { await lock(e.message); return; }
    html = '<div class="op-card is-danger"><div class="op-msg is-bad">' + esc(e.message) + '</div></div>';
  }
  const bar = S.flash
    ? '<div class="op-card is-flat"><div class="op-msg is-' + S.flash.kind + '" style="margin:0">' + esc(S.flash.text) + '</div></div>'
    : '';
  S.flash = null;
  body.innerHTML = bar + html;
  $$('.op-tab').forEach((b) => b.classList.toggle('is-on', b.dataset.tab === S.tab));
}

function isSessionError(e) {
  return /session|open the panel|expired|locked|revoked|passphrase/i.test(String(e && e.message || e));
}

/* ---------------------------------------------------------------- numbers */

async function tabNumbers() {
  const [s, g, h, st] = await Promise.all([
    call('owner_stats', { p_session: S.session }),
    call('owner_growth', { p_session: S.session }),
    call('owner_health', { p_session: S.session }),
    call('owner_storage', { p_session: S.session })
  ]);
  const signups = g.signups || [];
  const peak = Math.max(1, ...signups.map((d) => Number(d.n || 0)));
  const spark = signups.map((d) => '<i style="height:' + Math.max(3, Math.round((Number(d.n || 0) / peak) * 60)) + 'px" title="' + esc(String(d.day).slice(0, 10)) + ': ' + d.n + '"></i>').join('');

  return `
  <div class="op-kicker">Right now</div>
  <div class="op-card">
    <div class="op-hero">
      <div class="op-stat is-accent"><b>${num(s.online)}</b><span>online now</span></div>
      <div class="op-stat"><b>${num(s.messages_24h)}</b><span>messages today</span></div>
      <div class="op-stat"><b>${num(s.new_7d)}</b><span>joined this week</span></div>
      <div class="op-stat"><b>${num(s.reports)}</b><span>reports waiting</span></div>
    </div>
  </div>

  <div class="op-card">
    <div class="op-h"><h2>Everything</h2><div class="op-h-sub">${num(s.users)} accounts</div></div>
    <div class="op-hero">
      <div class="op-stat"><b>${num(s.messages)}</b><span>messages all time</span></div>
      <div class="op-stat"><b>${num(s.groups)}</b><span>groups</span></div>
      <div class="op-stat"><b>${num(s.calls_24h)}</b><span>calls today</span></div>
      <div class="op-stat"><b>${num(s.group_calls_24h)}</b><span>group calls today</span></div>
      <div class="op-stat"><b>${num(s.stories_live)}</b><span>stories live</span></div>
      <div class="op-stat"><b>${num(s.videos)}</b><span>clips</span></div>
      <div class="op-stat"><b>${num(s.friendships)}</b><span>friendships</span></div>
      <div class="op-stat"><b>${num(s.banned)}</b><span>suspended</span></div>
      <div class="op-stat"><b>${num(s.owners)}</b><span>owners</span></div>
      <div class="op-stat"><b>${num(s.testers)}</b><span>testers</span></div>
    </div>
  </div>

  <div class="op-card">
    <div class="op-h"><h2>Signups</h2><div class="op-h-sub">last 14 days</div></div>
    <div class="op-spark">${spark || '<i></i>'}</div>
    <div class="op-spark-x"><span>${signups.length ? esc(String(signups[0].day).slice(0, 10)) : ''}</span><span>today</span></div>
    <div class="op-kv"><span>active today</span><b>${num(g.active_24h)}</b></div>
    <div class="op-kv"><span>active this week</span><b>${num(g.active_7d)}</b></div>
    <div class="op-kv"><span>invite codes used</span><b>${num(g.invites_used)}</b></div>
  </div>

  <div class="op-kicker">Health</div>
  <div class="op-card">
    <div class="op-kv"><span>database</span><b>${bytes(h.db_bytes)}</b></div>
    <div class="op-kv"><span>uploads</span><b>${bytes(st.bytes)} · ${num(st.objects)} files</b></div>
    <div class="op-kv"><span>accounts in auth</span><b>${num(h.accounts)}</b></div>
    <div class="op-kv"><span>direct messages</span><b>${num(h.messages)}</b></div>
    <div class="op-kv"><span>group messages</span><b>${num(h.group_messages)}</b></div>
    <div class="op-kv"><span>last message</span><b>${when(h.newest_message)}</b></div>
    <div class="op-kv"><span>open owner sessions</span><b>${num(h.live_sessions)}</b></div>
    <div class="op-kv"><span>failed unlocks today</span><b>${num(h.failed_unlocks_24h)}</b></div>
    <div class="op-kv"><span>invite codes left</span><b>${num(h.invites_open)}</b></div>
    <div class="op-kv"><span>blocked words</span><b>${num(h.words)}</b></div>
  </div>`;
}

/* ---------------------------------------------------------------- people */

async function tabPeople() {
  S.people = await call('owner_users', { p_session: S.session, p_query: S.search || null, p_limit: 60 });
  const rows = S.people.map((p) => `
    <div class="op-row" data-act="person" data-user="${p.id}">
      <div class="op-grow">
        <div class="op-t">${esc(p.display_name || p.username || 'no name')} ${p.banned ? '<span class="op-chip is-off">suspended</span>' : ''}</div>
        <div class="op-s">@${esc(p.username || '—')} · ${esc(p.role || 'member')} · ${num(p.sent)} sent · joined ${esc(String(p.created_at || '').slice(0, 10))}</div>
      </div>
      <div class="op-acts"><button class="op-btn">Open</button></div>
    </div>`).join('');

  return `
  <div class="op-card">
    <div class="op-field">
      <label>Find a person</label>
      <input class="op-input" id="op-search" placeholder="Username or display name" value="${esc(S.search)}" />
    </div>
    <div class="op-note">Tap a person to change their roles, suspend them, notify them, reset their password or sign them out.</div>
    ${rows || '<div class="op-empty">Nobody matched that.</div>'}
  </div>`;
}

async function openPerson(userId) {
  const [d, ur, cat] = await Promise.all([
    call('owner_user_detail', { p_session: S.session, p_user: userId }),
    call('owner_user_roles', { p_session: S.session, p_user: userId }),
    S.roles ? Promise.resolve(S.roles) : call('owner_roles', { p_session: S.session })
  ]);
  S.roles = cat;
  const held = new Set(ur.roles || []);
  const caps = ur.caps || {};

  const heldChips = (ur.roles || []).length
    ? ur.roles.map((k) => {
      const r = cat.find((x) => x.key === k) || { label: k, emoji: '•' };
      return `<button class="op-chip is-on" data-act="revoke" data-user="${userId}" data-role="${esc(k)}">${esc(r.emoji || '')} ${esc(r.label)} ×</button>`;
    }).join('')
    : '<span class="op-note" style="margin:0">No roles yet. They get the defaults: send, post, call.</span>';


  const html = `
    <div class="op-sheet-bg" data-act="closesheet">
      <div class="op-sheet">
        <div class="op-sheet-h">
          <div class="op-grow">
            <h3>${esc(d.display_name || d.username || 'Person')}</h3>
            <div class="op-s">@${esc(d.username || '—')} · ${esc(d.role || 'member')} · joined ${esc(String(d.created_at || '').slice(0, 10))}${d.banned ? ' · SUSPENDED' : ''}</div>
          </div>
          <button class="op-btn" data-act="closebtn">Close</button>
        </div>

        <div class="op-chips" style="margin-bottom:14px">${heldChips}</div>

        <div class="op-card is-flat">
          <div class="op-kv"><span>messages sent</span><b>${num(d.sent)}</b></div>
          <div class="op-kv"><span>received</span><b>${num(d.received)}</b></div>
          <div class="op-kv"><span>friends</span><b>${num(d.friends)}</b></div>
          <div class="op-kv"><span>groups</span><b>${num(d.groups)}</b></div>
          <div class="op-kv"><span>stories</span><b>${num(d.stories)}</b></div>
          <div class="op-kv"><span>clips</span><b>${num(d.videos)}</b></div>
          <div class="op-kv"><span>reports against</span><b>${num(d.reports_against)}</b></div>
          <div class="op-kv"><span>last seen</span><b>${when(d.last_seen)}</b></div>
          ${d.ban_reason ? `<div class="op-kv"><span>ban reason</span><b>${esc(d.ban_reason)}</b></div>` : ''}
        </div>

        <div class="op-kicker">Give a role</div>
        <div class="op-card">
          <div class="op-field">
            <label>Find a role</label>
            <input class="op-input" id="op-role-search" placeholder="moderator, vip, beta, muted…" />
          </div>
          <div class="op-rolelist" id="op-role-list">
            ${cat.map((r) => `<button class="op-role ${held.has(r.key) ? 'is-held' : ''}" data-act="pickrole" data-role="${esc(r.key)}" data-label="${esc(r.label)}">
              <div class="op-emoji">${esc(r.emoji || '•')}</div>
              <div class="op-grow"><div class="op-t">${esc(r.label)}</div><div class="op-s">${esc(r.note || '')}</div></div>
            </button>`).join('')}
          </div>
          <div class="op-field" style="margin-top:10px">
            <label>For how many days (blank = permanent)</label>
            <input class="op-input" id="op-role-days" inputmode="numeric" placeholder="permanent" />
          </div>
          <button class="op-btn is-go op-btn-wide" id="op-grant" data-act="grant" data-user="${userId}">Give this role</button>
          <div class="op-msg" id="op-person-msg"></div>
        </div>

        <div class="op-kicker">Account</div>
        <div class="op-card">
          <div class="op-field"><label>Username</label><input class="op-input" id="op-edit-user" value="${esc(d.username || '')}" /></div>
          <div class="op-field"><label>Display name</label><input class="op-input" id="op-edit-display" value="${esc(d.display_name || '')}" /></div>
          <button class="op-btn op-btn-wide" data-act="saveprofile" data-user="${userId}">Save profile</button>
        </div>

        <div class="op-card">
          <div class="op-field"><label>Message to this person</label><textarea class="op-text" id="op-notify-body" placeholder="They see this inside Hush"></textarea></div>
          <button class="op-btn op-btn-wide" data-act="notify" data-user="${userId}">Send notice</button>
        </div>

        <div class="op-card ${d.banned ? '' : 'is-danger'}">
          <div class="op-field"><label>Reason (kept in the log)</label><input class="op-input" id="op-ban-reason" placeholder="Why" value="${esc(d.ban_reason || '')}" /></div>
          <div class="op-two">
            <button class="op-btn ${d.banned ? 'is-go' : 'is-danger'}" data-act="ban" data-user="${userId}" data-on="${d.banned ? '0' : '1'}">${d.banned ? 'Lift suspension' : 'Suspend'}</button>
            <button class="op-btn is-danger" data-act="signout" data-user="${userId}">Sign out everywhere</button>
          </div>
          <button class="op-btn op-btn-wide" style="margin-top:10px" data-act="resetpass" data-user="${userId}">Reset password</button>
          <div class="op-msg" id="op-danger-msg"></div>
        </div>

        <div class="op-kicker">Trust</div>
        <div class="op-card">
          <div class="op-field"><label>Warning reason</label><input class="op-input" id="op-warn-reason" placeholder="what they did" /></div>
          <div class="op-two">
            <button class="op-btn" data-act="warn" data-user="${userId}">Warn them</button>
            <button class="op-btn" data-act="verify" data-user="${userId}" data-on="${(ur.roles || []).includes('verified') ? '0' : '1'}">${(ur.roles || []).includes('verified') ? 'Unverify' : 'Verify'}</button>
          </div>
          <div class="op-two" style="margin-top:10px">
            <button class="op-btn" data-act="resetavatar" data-user="${userId}">Reset avatar</button>
            <button class="op-btn is-danger" data-act="revokeall" data-user="${userId}">Remove all roles</button>
          </div>
          <div id="op-strikes" style="margin-top:12px"></div>
        </div>

        <div class="op-kicker">Chat</div>
        <div class="op-card">
          <div class="op-field"><label>Chat with (username or id)</label><input class="op-input" id="op-chat-peer" placeholder="nour" /></div>
          <div class="op-two">
            <button class="op-btn" data-act="exportchat" data-user="${userId}">Export chat</button>
            <button class="op-btn is-danger" data-act="clearchat" data-user="${userId}">Clear chat</button>
          </div>
          <div class="op-two" style="margin-top:10px">
            <button class="op-btn" data-act="mute" data-user="${userId}">Mute 24h</button>
            <button class="op-btn is-danger" data-act="deleteuser" data-user="${userId}">Delete account</button>
          </div>
          <div class="op-msg" id="op-chat-msg"></div>
        </div>
      </div>
    </div>`;
  $('#op-sheet').innerHTML = html;
  S.person = userId;
  S.pickRole = null;
  loadStrikes(userId).catch(() => {});
}

/* ---------------------------------------------------------------- roles */

async function tabRoles() {
  const cat = await call('owner_roles', { p_session: S.session });
  S.roles = cat;
  const groups = ['Base', 'Team', 'Status', 'Beta', 'Limits', 'System'];
  const blocks = groups.map((g) => {
    const list = cat.filter((r) => r.grp === g);
    if (!list.length) return '';
    return `<div class="op-kicker">${esc(g)}</div><div class="op-card">` + list.map((r) => `
      <div class="op-role">
        <div class="op-emoji">${esc(r.emoji || '•')}</div>
        <div class="op-grow">
          <div class="op-t">${esc(r.label)} <span class="op-s">· ${num(r.holders)} ${r.holders === 1 ? 'person' : 'people'}</span></div>
          <div class="op-s">${esc(r.note || '')}</div>
          <div class="op-chips" style="margin-top:6px">${roleChips(r).map((c) => '<span class="op-chip">' + esc(c) + '</span>').join('')}</div>
        </div>
        <button class="op-btn" data-act="holders" data-role="${esc(r.key)}">Who</button>
      </div>`).join('') + '</div>';
  }).join('');

  return `<div class="op-card"><div class="op-note" style="margin:0">${cat.length} roles. Assign them from a person: open People, tap someone, pick a role. Temporary grants take a number of days.</div></div>` + blocks;
}

function roleChips(r) {
  const out = [];
  if (r.can_moderate) out.push('can moderate');
  if (r.can_invite) out.push('can invite');
  if (r.can_broadcast) out.push('can broadcast');
  if (r.deny_send) out.push('cannot send');
  if (r.deny_story) out.push('no stories');
  if (r.deny_video) out.push('no clips');
  if (r.deny_group_call) out.push('no group calls');
  if (r.hidden) out.push('hidden');
  if (r.staff) out.push('staff');
  if (!out.length) out.push('default rights');
  return out;
}

async function openHolders(role) {
  const rows = await call('owner_role_holders', { p_session: S.session, p_role: role });
  const r = (S.roles || []).find((x) => x.key === role) || { label: role, emoji: '•', note: '' };
  $('#op-sheet').innerHTML = `
    <div class="op-sheet-bg" data-act="closesheet">
      <div class="op-sheet" id="op-holders">
        <div class="op-sheet-h">
          <div class="op-grow"><h3>${esc(r.emoji || '')} ${esc(r.label)}</h3><div class="op-s">${esc(r.note || '')}</div></div>
          <button class="op-btn" data-act="closebtn">Close</button>
        </div>
        ${rows.length ? rows.map((p) => `
          <div class="op-row" data-act="person" data-user="${p.id}">
            <div class="op-grow"><div class="op-t">${esc(p.display_name || p.username)}</div><div class="op-s">@${esc(p.username)} · since ${esc(String(p.at || '').slice(0, 10))}${p.expires_at ? ' · until ' + esc(String(p.expires_at).slice(0, 10)) : ''}</div></div>
            <div class="op-acts"><button class="op-btn is-danger" data-act="revoke" data-user="${p.id}" data-role="${esc(role)}">Remove</button></div>
          </div>`).join('') : '<div class="op-empty">Nobody holds this role.</div>'}
      </div>
    </div>`;
}

/* ---------------------------------------------------------------- moderation */

async function tabModeration() {
  const [reports, words] = await Promise.all([
    call('owner_reports', { p_session: S.session, p_limit: 40 }),
    call('owner_words', { p_session: S.session })
  ]);

  const reportRows = reports.length ? reports.map((r) => `
    <div class="op-row">
      <div class="op-grow">
        <div class="op-t">${esc(r.reason || 'reported')} ${r.caption ? '· ' + esc(String(r.caption).slice(0, 40)) : ''}</div>
        <div class="op-s">reported by @${esc(r.reporter || '?')} · clip by @${esc(r.video_owner || '?')} · ${when(r.at)}</div>
      </div>
      <div class="op-acts">
        <button class="op-btn is-danger" data-act="report" data-id="${r.id}" data-do="removed">Remove clip</button>
        <button class="op-btn" data-act="report" data-id="${r.id}" data-do="dismissed">Dismiss</button>
      </div>
    </div>`).join('') : '<div class="op-empty">No reports waiting.</div>';

  const wordRows = words.length ? words.map((w) => `
    <div class="op-row">
      <div class="op-grow"><div class="op-t">${esc(w.word)}</div><div class="op-s">added ${when(w.added_at)}</div></div>
      <div class="op-acts"><button class="op-btn is-danger" data-act="wordrm" data-word="${esc(w.word)}">Remove</button></div>
    </div>`).join('') : '<div class="op-empty">No blocked words. Messages containing one are refused by the database.</div>';

  return `
  <div class="op-kicker">Reports</div>
  <div class="op-card">${reportRows}</div>

  <div class="op-kicker">Find a message</div>
  <div class="op-card">
    <div class="op-field"><label>Text contains</label><input class="op-input" id="op-msgq" placeholder="words in the message" value="${esc(S.msgq)}" /></div>
    <button class="op-btn op-btn-wide" data-act="msgsearch">Search</button>
    <div id="op-msgresults"></div>
  </div>

  <div class="op-kicker">Blocked words</div>
  <div class="op-card">
    <div class="op-field"><label>Add a word</label><input class="op-input" id="op-word" placeholder="word or phrase" value="${esc(S.word)}" /></div>
    <button class="op-btn is-go op-btn-wide" data-act="wordadd">Block it</button>
    <div style="margin-top:12px">${wordRows}</div>
    <div class="op-field" style="margin-top:12px"><label>Test a message against the rules</label><input class="op-input" id="op-wordtest" placeholder="type something" /></div>
    <button class="op-btn op-btn-wide" data-act="wordtest">Check it</button>
    <div class="op-msg" id="op-wordtest-msg"></div>
  </div>`;
}

async function runMessageSearch() {
  const q = $('#op-msgq') ? $('#op-msgq').value.trim() : '';
  S.msgq = q;
  const rows = await call('owner_find_messages', { p_session: S.session, p_query: q || null, p_limit: 30 });
  const box = $('#op-msgresults');
  if (!box) return;
  box.innerHTML = rows.length ? rows.map((m) => `
    <div class="op-row">
      <div class="op-grow">
        <div class="op-t">${esc(String(m.body || '').slice(0, 90))}</div>
        <div class="op-s">@${esc(m.sender || '?')} → ${esc(m.kind === 'group' ? 'group' : '@' + (m.target || '?'))} · ${when(m.at)}</div>
      </div>
      <div class="op-acts">
        <button class="op-btn" data-act="pinmsg" data-id="${m.id}" data-on="1">Pin</button>
        <button class="op-btn is-danger" data-act="delmsg" data-id="${m.id}">Delete</button>
      </div>
    </div>`).join('') : '<div class="op-empty">Nothing matched.</div>';
}

/* ---------------------------------------------------------------- content */

async function tabContent() {
  const [stories, videos, groups, shouts] = await Promise.all([
    call('owner_stories', { p_session: S.session, p_limit: 20 }),
    call('owner_videos', { p_session: S.session, p_limit: 20 }),
    call('owner_groups', { p_session: S.session, p_limit: 20 }),
    call('owner_shouts', { p_session: S.session, p_limit: 20 })
  ]);

  const storyRows = stories.length ? stories.map((s) => `
    <div class="op-row">
      <div class="op-grow">
        <div class="op-t">@${esc(s.username || '?')} · ${esc(s.kind || 'story')} ${s.caption ? '· ' + esc(String(s.caption).slice(0, 30)) : ''}</div>
        <div class="op-s">${num(s.views)} views · ${when(s.at)} · ${new Date(s.expires_at) > new Date() ? 'live' : 'expired'}</div>
      </div>
      <div class="op-acts"><button class="op-btn is-danger" data-act="storyrm" data-id="${s.id}">Delete</button></div>
    </div>`).join('') : '<div class="op-empty">No stories.</div>';

  const videoRows = videos.length ? videos.map((v) => `
    <div class="op-row">
      <div class="op-grow">
        <div class="op-t">@${esc(v.username || '?')} ${v.caption ? '· ' + esc(String(v.caption).slice(0, 34)) : ''}</div>
        <div class="op-s">${num(v.likes)} likes · ${num(v.reports)} reports · ${when(v.at)}${v.pinned ? ' · pinned' : ''}${v.featured ? ' · featured' : ''}</div>
      </div>
      <div class="op-acts">
        <button class="op-btn" data-act="vidset" data-id="${v.id}" data-k="pinned" data-on="${v.pinned ? '0' : '1'}">${v.pinned ? 'Unpin' : 'Pin'}</button>
        <button class="op-btn" data-act="vidset" data-id="${v.id}" data-k="featured" data-on="${v.featured ? '0' : '1'}">${v.featured ? 'Unfeature' : 'Feature'}</button>
        <button class="op-btn is-danger" data-act="vidrm" data-id="${v.id}">Delete</button>
      </div>
    </div>`).join('') : '<div class="op-empty">No clips.</div>';

  const groupRows = groups.length ? groups.map((g) => `
    <div class="op-row">
      <div class="op-grow">
        <div class="op-t">${esc(g.emoji || '')} ${esc(g.name || 'group')}${g.locked ? ' 🔒' : ''}${g.archived ? ' 🗄' : ''}</div>
        <div class="op-s">${num(g.members)} members · ${num(g.messages)} messages · by @${esc(g.created_by || '?')}</div>
      </div>
      <div class="op-acts">
        <button class="op-btn" data-act="group" data-id="${g.id}">Manage</button>
        <button class="op-btn is-danger" data-act="grouprm" data-id="${g.id}">Delete</button>
      </div>
    </div>`).join('') : '<div class="op-empty">No groups.</div>';

  const shoutRows = shouts.length ? shouts.map((s) => `
    <div class="op-row">
      <div class="op-grow">
        <div class="op-t">${esc(String(s.body || '').slice(0, 70))}</div>
        <div class="op-s">${esc(s.kind)} · ${when(s.at)} · ${s.active ? 'showing' : 'taken down'}</div>
      </div>
      <div class="op-acts">${s.active ? `<button class="op-btn is-danger" data-act="shoutoff" data-id="${s.id}">Take down</button>` : ''}</div>
    </div>`).join('') : '<div class="op-empty">Nothing announced yet.</div>';

  return `
  <div class="op-kicker">Announcement</div>
  <div class="op-card">
    <div class="op-note">Shows at the top of every signed-in client on iOS, the web and Android.</div>
    <div class="op-field"><label>What everyone should see</label><textarea class="op-text" id="op-shout-body" placeholder="Type the announcement">${esc(S.shout)}</textarea></div>
    <button class="op-btn is-go op-btn-wide" id="op-shout-send" data-act="shout" ${S.shout.trim() ? '' : 'disabled'}>Post to everyone</button>
    <div class="op-msg" id="op-shout-msg"></div>
    <div style="margin-top:12px">${shoutRows}</div>
  </div>

  <div class="op-kicker">Stories</div>
  <div class="op-card">${storyRows}</div>

  <div class="op-kicker">Clips</div>
  <div class="op-card">${videoRows}</div>

  <div class="op-kicker">Groups</div>
  <div class="op-card">${groupRows}</div>`;
}

/* ---------------------------------------------------------------- growth */

async function tabGrowth() {
  const [invites, g] = await Promise.all([
    call('owner_invites', { p_session: S.session }),
    call('owner_growth', { p_session: S.session })
  ]);
  const rows = invites.length ? invites.map((i) => `
    <div class="op-row">
      <div class="op-grow">
        <div class="op-t" style="font-family:ui-monospace,monospace">${esc(i.code)}</div>
        <div class="op-s">${i.uses}/${i.max_uses} used · ${i.revoked ? 'revoked' : i.expired ? 'expired' : 'live'} · made ${when(i.at)}</div>
      </div>
      <div class="op-acts">
        <button class="op-btn" data-act="copy" data-code="${esc(i.code)}">Copy</button>
        ${i.revoked ? '' : `<button class="op-btn is-danger" data-act="inviterm" data-code="${esc(i.code)}">Revoke</button>`}
      </div>
    </div>`).join('') : '<div class="op-empty">No invite codes yet.</div>';

  return `
  <div class="op-kicker">Invite codes</div>
  <div class="op-card">
    <div class="op-two">
      <div class="op-field"><label>Uses</label><input class="op-input" id="op-inv-uses" inputmode="numeric" value="1" /></div>
      <div class="op-field"><label>Days until it dies</label><input class="op-input" id="op-inv-days" inputmode="numeric" value="7" /></div>
    </div>
    <div class="op-two">
      <button class="op-btn is-go" data-act="invite">Make a code</button>
      <button class="op-btn is-danger" data-act="rotate">Rotate all</button>
    </div>
    <div class="op-msg" id="op-inv-msg"></div>
    <div style="margin-top:12px">${rows}</div>
  </div>

  <div class="op-kicker">Reach</div>
  <div class="op-card">
    <div class="op-kv"><span>active today</span><b>${num(g.active_24h)}</b></div>
    <div class="op-kv"><span>active this week</span><b>${num(g.active_7d)}</b></div>
    <div class="op-kv"><span>invites used</span><b>${num(g.invites_used)}</b></div>
    <div class="op-kv"><span>accounts with a badge</span><b>${num(g.badges)}</b></div>
  </div>`;
}

/* ---------------------------------------------------------------- safety */

async function tabSafety() {
  const [flags, fails] = await Promise.all([
    call('owner_flags', { p_session: S.session }),
    call('owner_failures', { p_session: S.session, p_limit: 20 })
  ]);
  const known = {
    video_upload: 'posting clips',
    stories: 'stories',
    group_calls: 'group calls',
    voice_memos: 'voice notes',
    stickers: 'stickers',
    effects: 'effects and filters',
    signups_open: 'new signups'
  };
  const keys = Object.keys(known);
  flags.forEach((f) => { if (!known[f.key]) { known[f.key] = f.note || 'switch'; keys.push(f.key); } });

  const flagRows = keys.map((k) => {
    const f = flags.find((x) => x.key === k) || { key: k, enabled: false };
    return `
      <div class="op-switch">
        <div class="op-grow">
          <div class="op-t">${esc(k)}</div>
          <div class="op-s">${esc(known[k])} · ${f.enabled ? 'on' : 'off'}</div>
        </div>
        <button class="sw ${f.enabled ? 'is-on' : ''}" data-act="flag" data-key="${esc(k)}" data-on="${f.enabled ? '0' : '1'}" aria-label="${esc(k)}"><i></i></button>
      </div>`;
  }).join('');

  const allOff = keys.length && keys.every((k) => (flags.find((x) => x.key === k) || {}).enabled === false);
  const failRows = fails.length ? fails.map((f) => `
    <div class="op-row">
      <div class="op-grow"><div class="op-t">${esc(f.action)}</div><div class="op-s">${esc(f.target || '')} ${esc(JSON.stringify(f.detail || {}))}</div></div>
      <div class="op-at op-s">${when(f.at)}</div>
    </div>`).join('') : '<div class="op-empty">Nothing to report.</div>';

  return `
  <div class="op-kicker">Switches</div>
  <div class="op-card">
    <div class="op-note">Each one is enforced by the database, not just hidden in the app: with a switch off, the server refuses the action.</div>
    ${flagRows}
  </div>

  <div class="op-kicker">Lockdown</div>
  <div class="op-card is-danger">
    <div class="op-switch" style="border:0">
      <div class="op-grow">
        <div class="op-t">Freeze everything</div>
        <div class="op-s">Stops signups, clips, stories, group calls, notes, stickers and effects, and puts all three platforms into maintenance. Use it when something is on fire.</div>
      </div>
      <button class="sw ${allOff ? 'is-on' : ''}" data-act="lockdown" data-on="${allOff ? '0' : '1'}"><i></i></button>
    </div>
    <div class="op-msg" id="op-lockdown-msg"></div>
  </div>

  <div class="op-kicker">Security log</div>
  <div class="op-card op-audit">${failRows}</div>

  <div class="op-kicker">Errors</div>
  <div class="op-card">
    <div class="op-note">Crashes the apps report here.</div>
    <div id="op-errors"><div class="op-loading">Loading…</div></div>
    <button class="op-btn is-danger op-btn-wide" style="margin-top:10px" data-act="clearerr">Clear the log</button>
  </div>`;
}

async function loadErrors() {
  const rows = await call('owner_errors', { p_session: S.session, p_limit: 30 });
  const box = $('#op-errors');
  if (!box) return;
  box.innerHTML = rows.length ? rows.map((e) => `
    <div class="op-row">
      <div class="op-grow">
        <div class="op-t">${esc(String(e.message || '').slice(0, 70))}</div>
        <div class="op-s">${esc(e.where_at || '')} · ${esc(e.platform || '')} · @${esc(e.username || 'anon')} · ${when(e.at)}</div>
      </div>
    </div>`).join('') : '<div class="op-empty">No crashes logged.</div>';
}

/* ---------------------------------------------------------------- platforms */

async function tabPlatforms() {
  const rows = await call('owner_app_config', { p_session: S.session });
  const get = (p) => rows.find((r) => r.platform === p) || { platform: p, min_version: '', latest_version: '', maintenance: false, message: '' };
  return ['ios', 'android', 'web'].map((p) => {
    const c = get(p);
    return `
    <div class="op-card">
      <div class="op-h"><h2>${p}</h2><div class="op-h-sub">${c.maintenance ? 'in maintenance' : 'live'}</div></div>
      <div class="op-two">
        <div class="op-field"><label>Minimum version</label><input class="op-input" id="op-min-${p}" value="${esc(c.min_version || '')}" placeholder="1.0" /></div>
        <div class="op-field"><label>Latest version</label><input class="op-input" id="op-latest-${p}" value="${esc(c.latest_version || '')}" placeholder="1.0" /></div>
      </div>
      <div class="op-field"><label>Message when held back</label><input class="op-input" id="op-msg-${p}" value="${esc(c.message || '')}" placeholder="Update Hush to keep going" /></div>
      <div class="op-switch">
        <div class="op-grow"><div class="op-t">Maintenance mode</div><div class="op-s">${c.maintenance ? 'on: the web app shows a maintenance screen' : 'off'}</div></div>
        <button class="sw ${c.maintenance ? 'is-on' : ''}" data-act="maint" data-platform="${p}" data-on="${c.maintenance ? '0' : '1'}"><i></i></button>
      </div>
      <button class="op-btn is-go op-btn-wide" style="margin-top:10px" data-act="savecfg" data-platform="${p}">Save versions and message</button>
      <div class="op-msg" id="op-cfg-msg-${p}"></div>
    </div>`;
  }).join('') + `
  <div class="op-card">
    <div class="op-h"><h2>Export</h2><div class="op-h-sub">json</div></div>
    <div class="op-note">Stats, switches, platform config, the whole role catalog, every grant, invite codes and the last 500 log lines.</div>
    <button class="op-btn op-btn-wide" data-act="export">Download the export</button>
  </div>`;
}

/* ---------------------------------------------------------------- system */

async function tabSystem() {
  const sch = await call('owner_scheduled', { p_session: S.session });
  const schRows = sch.length ? sch.map((x) => `
    <div class="op-row">
      <div class="op-grow"><div class="op-t">${esc(String(x.body || '').slice(0, 60))}</div><div class="op-s">${x.done ? 'sent' : 'due'} ${new Date(x.at).toLocaleString()}</div></div>
      <div class="op-acts">${x.done ? '' : `<button class="op-btn is-danger" data-act="cancelsch" data-id="${x.id}">Cancel</button>`}</div>
    </div>`).join('') : '<div class="op-empty">Nothing scheduled.</div>';

  return `
  <div class="op-kicker">Reach everyone</div>
  <div class="op-card">
    <div class="op-note">A notice for every account, inside the app. Not a lock-screen push.</div>
    <div class="op-field"><label>Message</label><textarea class="op-text" id="op-bc-body" placeholder="What everyone should read"></textarea></div>
    <button class="op-btn is-go op-btn-wide" data-act="broadcastall">Send to every account</button>
    <div class="op-msg" id="op-bc-msg"></div>
  </div>

  <div class="op-kicker">Schedule an announcement</div>
  <div class="op-card">
    <div class="op-field"><label>When</label><input class="op-input" id="op-sch-at" type="datetime-local" /></div>
    <div class="op-field"><label>What it says</label><textarea class="op-text" id="op-sch-body" placeholder="Banner text"></textarea></div>
    <button class="op-btn is-go op-btn-wide" data-act="schedule">Schedule it</button>
    <div class="op-msg" id="op-sch-msg"></div>
    <div style="margin-top:12px">${schRows}</div>
  </div>

  <div class="op-kicker">Invite codes</div>
  <div class="op-card">
    <div class="op-note">Revokes every live code and makes three fresh ones, 30 days each.</div>
    <button class="op-btn is-danger op-btn-wide" data-act="rotate">Rotate the codes</button>
  </div>

  <div class="op-kicker">Config</div>
  <div class="op-card">
    <div class="op-note">Clears maintenance mode and its message on ios, android and web.</div>
    <button class="op-btn op-btn-wide" data-act="resetconfig">Reset app config</button>
  </div>

  <div id="op-system"></div>`;
}

/* ---------------------------------------------------------------- audit */

async function tabAudit() {
  const rows = await call('owner_audit_list', { p_session: S.session, p_limit: 80 });
  return `<div class="op-card op-audit">` + (rows.length ? rows.map((r) => `
    <div class="op-row">
      <div class="op-grow">
        <div class="op-t">${esc(r.action)}${r.target ? ' · ' + esc(String(r.target).slice(0, 10)) : ''}</div>
        <div class="op-s">${esc(r.actor_name || 'owner')}${r.detail ? ' · ' + esc(JSON.stringify(r.detail).slice(0, 80)) : ''}</div>
      </div>
      <div class="op-at op-s">${when(r.at)}</div>
    </div>`).join('') : '<div class="op-empty">Nothing logged yet.</div>') + '</div>';
}


async function resolvePeer(userId, fieldId) {
  const raw = ($(fieldId || '#op-chat-peer').value || '').trim().replace(/^@/, '');
  if (!raw) return null;
  if (/^[0-9a-f]{8}-[0-9a-f]{4}-/i.test(raw)) return raw;
  const { data } = await db.from('profiles').select('id').eq('username', raw.toLowerCase()).maybeSingle();
  return data ? data.id : null;
}

function downloadJson(obj, name) {
  const blob = new Blob([JSON.stringify(obj, null, 2)], { type: 'application/json' });
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = name;
  a.click();
}

async function loadStrikes(userId) {
  const box = $('#op-strikes');
  if (!box) return;
  const rows = await call('owner_strikes', { p_session: S.session, p_user: userId });
  box.innerHTML = (rows.length ? rows.map((r) => `<div class="op-kv"><span>${esc(r.reason || 'warning')}</span><b>${when(r.at)}</b></div>`).join('')
    : '<div class="op-empty">No warnings on record.</div>')
    + (rows.length ? `<button class="op-btn is-danger op-btn-wide" style="margin-top:8px" data-act="clearstrikes" data-user="${userId}">Clear the record</button>` : '');
}

async function openGroup(id) {
  const rows = await call('owner_groups', { p_session: S.session, p_limit: 100 });
  const g = rows.find((x) => x.id === id) || {};
  $('#op-sheet').innerHTML = `
    <div class="op-sheet-bg" data-act="closesheet">
      <div class="op-sheet">
        <div class="op-sheet-h">
          <div class="op-grow"><h3>${esc(g.emoji || '')} ${esc(g.name || 'Group')}</h3>
          <div class="op-s">${num(g.members)} members · ${num(g.messages)} messages · by @${esc(g.created_by || '?')}</div></div>
          <button class="op-btn" data-act="closebtn">Close</button>
        </div>
        <div class="op-card">
          <div class="op-two">
            <div class="op-field"><label>Name</label><input class="op-input" id="op-g-name" value="${esc(g.name || '')}" /></div>
            <div class="op-field"><label>Emoji</label><input class="op-input" id="op-g-emoji" value="${esc(g.emoji || '')}" /></div>
          </div>
          <button class="op-btn is-go op-btn-wide" data-act="grouprename" data-id="${id}">Rename</button>
        </div>
        <div class="op-card">
          <div class="op-switch">
            <div class="op-grow"><div class="op-t">Locked</div><div class="op-s">Nobody can post while locked</div></div>
            <button class="sw ${g.locked ? 'is-on' : ''}" data-act="grouplock" data-id="${id}" data-on="${g.locked ? '0' : '1'}"><i></i></button>
          </div>
          <div class="op-switch">
            <div class="op-grow"><div class="op-t">Archived</div><div class="op-s">Marked as finished</div></div>
            <button class="sw ${g.archived ? 'is-on' : ''}" data-act="grouparm" data-id="${id}" data-on="${g.archived ? '0' : '1'}"><i></i></button>
          </div>
        </div>
        <div class="op-card">
          <div class="op-field"><label>Member (username or id)</label><input class="op-input" id="op-g-user" placeholder="nour" /></div>
          <div class="op-two">
            <button class="op-btn" data-act="grouptransfer" data-id="${id}">Hand over</button>
            <button class="op-btn is-danger" data-act="groupkick" data-id="${id}">Remove</button>
          </div>
          <div class="op-msg" id="op-group-msg"></div>
        </div>
      </div>
    </div>`;
}

async function loadSystem() {
  const box = $('#op-system');
  if (!box) return;
  box.innerHTML = '<div class="op-loading">Reading the database…</div>';
  try {
    const [db1, slow, top, lurk, dup] = await Promise.all([
      call('owner_db_stats', { p_session: S.session }),
      call('owner_slow_queries', { p_session: S.session }),
      call('owner_top_users', { p_session: S.session, p_limit: 10 }),
      call('owner_lurkers', { p_session: S.session, p_limit: 10 }),
      call('owner_dup_handles', { p_session: S.session })
    ]);
    box.innerHTML = `
      <div class="op-kicker">Tables</div>
      <div class="op-card">${db1.map((t) => `<div class="op-kv"><span>${esc(t.table)}</span><b>${num(t.rows)} rows · ${bytes(t.bytes)}${Number(t.dead) > 0 ? ' · ' + num(t.dead) + ' dead' : ''}</b></div>`).join('')}</div>
      <div class="op-kicker">Slowest queries</div>
      <div class="op-card">${slow.length ? slow.map((q) => `<div class="op-row"><div class="op-grow"><div class="op-t" style="font-family:ui-monospace,monospace;font-size:11.5px">${esc(q.query)}</div><div class="op-s">${num(q.calls)} calls · ${q.mean_ms} ms average</div></div></div>`).join('') : '<div class="op-empty">Nothing recorded.</div>'}</div>
      <div class="op-kicker">Busiest people</div>
      <div class="op-card">${top.map((u) => `<div class="op-kv"><span>@${esc(u.username || '?')}</span><b>${num(u.sent)}</b></div>`).join('')}</div>
      <div class="op-kicker">Silent accounts</div>
      <div class="op-card">${lurk.map((u) => `<div class="op-kv"><span>@${esc(u.username || '?')}</span><b>joined ${when(u.created_at)}</b></div>`).join('') || '<div class="op-empty">Everyone has said something.</div>'}</div>
      <div class="op-kicker">Handles</div>
      <div class="op-card">${dup.length ? dup.map((d) => `<div class="op-kv"><span>${esc(d.handle)}</span><b>${d.n} accounts</b></div>`).join('') : '<div class="op-empty">No duplicate handles.</div>'}</div>`;
  } catch (e) {
    box.innerHTML = '<div class="op-card is-danger"><div class="op-msg is-bad">' + esc(e.message) + '</div></div>';
  }
}

/* ---------------------------------------------------------------- actions */

document.addEventListener('click', async (e) => {
  const hit = e.target.closest('[data-act]');
  if (!hit) return;
  const act = hit.dataset.act;

  if (act === 'closesheet') {
    /* Only the backdrop element itself closes the sheet. A click on anything
       inside it, including the role picker, bubbles up to the backdrop, so
       comparing the target to the backdrop is the only safe test. */
    const onBackdrop = e.target.classList && e.target.classList.contains('op-sheet-bg');
    if (!onBackdrop) return;
    $('#op-sheet').innerHTML = '';
    S.person = null;
    return;
  }
  if (act === 'closebtn') {
    $('#op-sheet').innerHTML = '';
    S.person = null;
    return;
  }
  if (act === 'pickrole') {
    S.pickRole = hit.dataset.role;
    $$('[data-act="pickrole"]', $('#op-sheet')).forEach((b) => b.classList.toggle('is-sel', b.dataset.role === S.pickRole));
    const g = $('#op-grant');
    if (g) g.textContent = 'Give ' + (hit.dataset.label || S.pickRole);
    return;
  }

  touchIdle();
  try {
    if (act === 'unlock') {
      const btn = $('#op-open');
      if (btn) { btn.disabled = true; btn.textContent = 'Checking…'; }
      try { await unlock(); }
      finally {
        if (btn) { btn.disabled = false; btn.textContent = 'Unlock'; }
      }
      return;
    }
    if (act === 'lock') { await lock('Locked.'); return; }
    if (act === 'tab') {
      S.tab = hit.dataset.tab;
      await render();
      if (S.tab === 'safety') await loadErrors();
      if (S.tab === 'system') await loadSystem();
      return;
    }
    if (act === 'person') { await openPerson(hit.dataset.user); return; }
    if (act === 'holders') { await openHolders(hit.dataset.role); return; }

    if (act === 'grant') {
      const user = hit.dataset.user;
      const role = S.pickRole;
      if (!role) { say('#op-person-msg', 'Pick a role from the list first.', 'bad'); return; }
      const days = ($('#op-role-days').value || '').trim();
      await call('owner_grant_role', { p_session: S.session, p_user: user, p_role: role, p_days: days ? Number(days) : null });
      S.pickRole = null;
      await openPerson(user);
      say('#op-person-msg', 'Given: ' + role, 'good');
      return;
    }
    if (act === 'revoke') {
      const user = hit.dataset.user;
      const role = hit.dataset.role;
      /* the old check here looked for an element that does not exist, so it
         always fell through to a full re-render: the sheet vanished and
         nothing was said. Two places draw this button, and each one comes back
         to itself: the chips in a person's sheet, and Remove in the list of who
         holds a role, where switching sheets would be a surprise. */
      const fromHolders = !!$('#op-holders');
      await call('owner_revoke_role', { p_session: S.session, p_user: user, p_role: role });
      if (fromHolders) {
        await openHolders(role);
        flash('Removed: ' + role);
      } else {
        await openPerson(user);
        say('#op-person-msg', 'Removed: ' + role, 'good');
      }
      return;
    }
    if (act === 'saveprofile') {
      const user = hit.dataset.user;
      await call('owner_set_profile', {
        p_session: S.session, p_user: user,
        p_username: $('#op-edit-user').value.trim(),
        p_display: $('#op-edit-display').value.trim()
      });
      await openPerson(user);
      say('#op-person-msg', 'Profile saved.', 'good');
      return;
    }
    if (act === 'notify') {
      const user = hit.dataset.user;
      const body = ($('#op-notify-body').value || '').trim();
      if (!body) { say('#op-danger-msg', 'Write the message first.', 'bad'); return; }
      await call('owner_notify', { p_session: S.session, p_user: user, p_body: body });
      $('#op-notify-body').value = '';
      say('#op-danger-msg', 'Sent. They see it inside Hush.', 'good');
      return;
    }
    if (act === 'ban') {
      const user = hit.dataset.user;
      const on = hit.dataset.on === '1';
      const reason = ($('#op-ban-reason') ? $('#op-ban-reason').value : '').trim();
      await call('owner_set_ban', { p_session: S.session, p_user: user, p_banned: on, p_reason: reason || null });
      await openPerson(user);
      say('#op-person-msg', on ? 'Suspended.' : 'Suspension lifted.', 'good');
      return;
    }
    if (act === 'signout') {
      const user = hit.dataset.user;
      const n = await call('owner_signout', { p_session: S.session, p_user: user });
      say('#op-danger-msg', 'Signed out everywhere (' + num(n) + ').', 'good');
      return;
    }
    if (act === 'resetpass') {
      const user = hit.dataset.user;
      const tmp = await call('owner_reset_pass', { p_session: S.session, p_user: user });
      say('#op-danger-msg', 'New password: ' + tmp + ' — send it to them, it is shown once.', 'good');
      return;
    }

    if (act === 'flag') {
      const on = hit.dataset.on === '1';
      hit.classList.add('is-busy');
      await call('owner_set_flag', { p_session: S.session, p_key: hit.dataset.key, p_enabled: on });
      await render();
      if (S.tab === 'safety') await loadErrors();
      flash(hit.dataset.key + ' is now ' + (on ? 'on' : 'off') + '.');
      return;
    }
    if (act === 'lockdown') {
      const on = hit.dataset.on === '1';
      await call('owner_lockdown', { p_session: S.session, p_on: on });
      await render();
      if (S.tab === 'safety') await loadErrors();
      flash(on ? 'Everything is frozen.' : 'Everything is back on.');
      return;
    }
    if (act === 'maint') {
      const p = hit.dataset.platform;
      const on = hit.dataset.on === '1';
      await call('owner_set_app_config', {
        p_session: S.session, p_platform: p,
        p_min: ($('#op-min-' + p).value || '').trim() || null,
        p_latest: ($('#op-latest-' + p).value || '').trim() || null,
        p_maintenance: on,
        p_message: ($('#op-msg-' + p).value || '').trim() || null
      });
      await render();
      flash(p + ' maintenance is ' + (on ? 'on' : 'off') + '.');
      return;
    }
    if (act === 'savecfg') {
      const p = hit.dataset.platform;
      await call('owner_set_app_config', {
        p_session: S.session, p_platform: p,
        p_min: ($('#op-min-' + p).value || '').trim() || null,
        p_latest: ($('#op-latest-' + p).value || '').trim() || null,
        p_maintenance: null,
        p_message: ($('#op-msg-' + p).value || '').trim() || null
      });
      say('#op-cfg-msg-' + p, 'Saved.', 'good');
      return;
    }

    if (act === 'shout') {
      const box = $('#op-shout-body');
      const body = ((box && box.value) || S.shout || '').trim();
      if (!body) { say('#op-shout-msg', 'Write the announcement first.', 'bad'); return; }
      hit.disabled = true;
      await call('owner_shout', { p_session: S.session, p_body: body, p_kind: 'notice' });
      S.shout = '';
      if (box) box.value = '';
      await render();
      flash('Announcement posted. Every client shows it.');
      return;
    }
    if (act === 'shoutoff') {
      await call('owner_shout_off', { p_session: S.session, p_id: hit.dataset.id });
      await render();
      flash('Announcement taken down.');
      return;
    }
    if (act === 'report') {
      await call('owner_report_resolve', { p_session: S.session, p_id: hit.dataset.id, p_action: hit.dataset.do });
      await render();
      flash('Report ' + hit.dataset.do + '.');
      return;
    }
    if (act === 'msgsearch') { await runMessageSearch(); return; }
    if (act === 'delmsg') {
      await call('owner_delete_message', { p_session: S.session, p_message: hit.dataset.id });
      await runMessageSearch();
      flash('Message deleted.');
      return;
    }
    if (act === 'wordadd') {
      const w = ($('#op-word').value || '').trim();
      if (!w) return;
      await call('owner_add_word', { p_session: S.session, p_word: w });
      S.word = '';
      await render();
      flash('Blocked: ' + w);
      return;
    }
    if (act === 'wordrm') {
      await call('owner_remove_word', { p_session: S.session, p_word: hit.dataset.word });
      await render();
      flash('Unblocked: ' + hit.dataset.word);
      return;
    }
    if (act === 'storyrm') {
      await call('owner_story_remove', { p_session: S.session, p_id: hit.dataset.id });
      await render();
      flash('Story deleted.');
      return;
    }
    if (act === 'vidrm') {
      await call('owner_video_remove', { p_session: S.session, p_id: hit.dataset.id });
      await render();
      flash('Clip deleted.');
      return;
    }
    if (act === 'vidset') {
      const k = hit.dataset.k;
      const on = hit.dataset.on === '1';
      const args = { p_session: S.session, p_id: hit.dataset.id };
      if (k === 'pinned') args.p_pinned = on; else args.p_featured = on;
      await call('owner_set_video', args);
      await render();
      flash(k + (on ? ' on' : ' off') + '.');
      return;
    }
    if (act === 'grouprm') {
      await call('owner_group_remove', { p_session: S.session, p_id: hit.dataset.id });
      await render();
      flash('Group deleted.');
      return;
    }
    if (act === 'invite') {
      const uses = Number(($('#op-inv-uses').value || '1')) || 1;
      const days = Number(($('#op-inv-days').value || '7'));
      const out = await call('owner_make_invite', { p_session: S.session, p_max_uses: uses, p_days: days });
      await render();
      flash('Code made: ' + out.code);
      return;
    }
    if (act === 'inviterm') {
      await call('owner_revoke_invite', { p_session: S.session, p_code: hit.dataset.code });
      await render();
      flash('Code revoked.');
      return;
    }
    if (act === 'copy') {
      try { await navigator.clipboard.writeText(hit.dataset.code); flash('Copied ' + hit.dataset.code); }
      catch (err) { flash('Code: ' + hit.dataset.code); }
      await render();
      return;
    }
    if (act === 'clearerr') {
      const n = await call('owner_clear_errors', { p_session: S.session });
      await render();
      if (S.tab === 'safety') await loadErrors();
      flash('Cleared ' + num(n) + ' errors.');
      return;
    }
    if (act === 'export') {
      const out = await call('owner_export', { p_session: S.session });
      const blob = new Blob([JSON.stringify(out, null, 2)], { type: 'application/json' });
      const a = document.createElement('a');
      a.href = URL.createObjectURL(blob);
      a.download = 'hush-owner-export-' + new Date().toISOString().slice(0, 10) + '.json';
      a.click();
      flash('Export downloaded.');
      return;
    }


    if (act === 'cmhide') { await call('owner_comment_hide', { p_session: S.session, p_id: hit.dataset.id, p_on: hit.dataset.on === '1' }); await render(); flash('Comment updated.'); return; }
    if (act === 'cmdel') { await call('owner_comment_delete', { p_session: S.session, p_id: hit.dataset.id }); await render(); flash('Comment deleted.'); return; }
    if (act === 'cmoff') {
      const uid = await resolvePeer(null, '#op-cm-user');
      if (!uid) { flash('No such username.', 'bad'); await render(); return; }
      await call('owner_comments_off', { p_session: S.session, p_user: uid, p_days: 7, p_reason: 'from the panel' });
      await render(); flash('Commenting off for 7 days.'); return;
    }
    if (act === 'tpladd') {
      const label = ($('#op-tpl-label').value || '').trim();
      const body = ($('#op-tpl-body').value || '').trim();
      if (!label || !body) { flash('Need a label and text.', 'bad'); await render(); return; }
      await call('owner_template_add', { p_session: S.session, p_label: label, p_body: body });
      await render(); flash('Reply saved.'); return;
    }
    if (act === 'tpldel') { await call('owner_template_del', { p_session: S.session, p_id: hit.dataset.id }); await render(); flash('Reply deleted.'); return; }
    if (act === 'schedmsg') {
      const uid = await resolvePeer(null, '#op-sm-user');
      const at = $('#op-sm-at').value;
      const body = ($('#op-sm-body').value || '').trim();
      if (!uid || !at || !body) { flash('Need a person, a time and text.', 'bad'); await render(); return; }
      await call('owner_sched_msg', { p_session: S.session, p_user: uid, p_body: body, p_at: new Date(at).toISOString() });
      await render(); flash('Message scheduled.'); return;
    }
    if (act === 'schmsgcancel') { await call('owner_sched_msg_cancel', { p_session: S.session, p_id: hit.dataset.id }); await render(); flash('Cancelled.'); return; }
    if (act === 'setrate') {
      const uid = await resolvePeer(null, '#op-rate-user');
      const n = Number($('#op-rate-n').value || 20);
      if (!uid) { flash('No such username.', 'bad'); await render(); return; }
      await call('owner_set_rate', { p_session: S.session, p_user: uid, p_per_minute: n });
      await render(); flash('Limit set to ' + n + ' a minute.'); return;
    }
    if (act === 'blockip') {
      const ip = ($('#op-ip').value || '').trim();
      if (!ip) { flash('Type an address.', 'bad'); await render(); return; }
      const n = await call('owner_block_ip', { p_session: S.session, p_ip: ip, p_reason: ($('#op-ip-why').value || '').trim() || null });
      await render(); flash('Blocked ' + ip + ', signed out ' + num(n) + ' sessions.'); return;
    }
    if (act === 'unblockip') { await call('owner_unblock_ip', { p_session: S.session, p_ip: hit.dataset.ip }); await render(); flash('Unblocked.'); return; }
    if (act === 'setword') {
      const w = ($('#op-w-word').value || '').trim();
      if (!w) { flash('Type a word.', 'bad'); await render(); return; }
      await call('owner_set_word', { p_session: S.session, p_word: w, p_severity: $('#op-w-sev').value, p_action: null });
      await render(); flash('Saved ' + w + '.'); return;
    }
    if (act === 'setthresh') {
      await call('owner_set_setting', { p_session: S.session, p_key: 'strikes_auto_ban', p_value: ($('#op-thresh').value || '3').trim() });
      await render(); flash('Threshold saved.'); return;
    }
    if (act === 'bulkgo') {
      const raw = ($('#op-bulk-ids').value || '').split(/[\s,]+/).filter(Boolean);
      const ids = [];
      for (const r of raw) {
        const id = await resolvePeer(r, null) || (raw.length === 1 ? await resolvePeer(null, '#op-bulk-ids') : null);
        if (id) ids.push(id);
      }
      if (!ids.length) { say('#op-bulk-msg', 'No accounts matched.', 'bad'); return; }
      const action = $('#op-bulk-act').value;
      const val = ($('#op-bulk-val').value || '').trim() || null;
      const n = await call('owner_bulk', { p_session: S.session, p_action: action, p_ids: ids, p_value: val });
      say('#op-bulk-msg', action + ' applied to ' + num(n) + ' accounts.', 'good');
      return;
    }
    if (act === 'csv') {
      const table = $('#op-csv-table').value;
      const out = await call('owner_csv', { p_session: S.session, p_table: table });
      const blob = new Blob([out], { type: 'text/csv' });
      const a = document.createElement('a');
      a.href = URL.createObjectURL(blob);
      a.download = 'hush-' + table + '.json.csv';
      a.click();
      flash('Downloaded ' + table + '.');
      return;
    }
    if (act === 'runquery') {
      const q = ($('#op-sql').value || '').trim();
      const box = $('#op-sql-out');
      if (!q) { if (box) box.innerHTML = '<div class="op-msg is-bad">Type a select.</div>'; return; }
      try {
        const rows = await call('owner_query', { p_session: S.session, p_sql: q, p_limit: 50 });
        const keys = rows.length ? Object.keys(rows[0]) : [];
        box.innerHTML = '<div class="op-note">' + rows.length + ' rows</div><div class="op-card is-flat" style="overflow-x:auto">'
          + '<table style="width:100%;border-collapse:collapse;font-size:11.5px">'
          + '<tr>' + keys.map((k) => '<th style="text-align:left;padding:4px;color:#8b8b93">' + esc(k) + '</th>').join('') + '</tr>'
          + rows.slice(0, 50).map((r) => '<tr>' + keys.map((k) => '<td style="padding:4px;border-top:1px solid rgba(255,255,255,.06)">' + esc(String(r[k]).slice(0, 40)) + '</td>').join('') + '</tr>').join('')
          + '</table></div>';
      } catch (err) {
        box.innerHTML = '<div class="op-msg is-bad">' + esc(err.message) + '</div>';
      }
      return;
    }
    if (act === 'backup') {
      const table = $('#op-bk-table').value;
      const rows = await call('owner_backup', { p_session: S.session, p_table: table });
      downloadJson(rows, 'hush-backup-' + table + '.json');
      say('#op-bk-msg', 'Backed up ' + (rows.length || 0) + ' rows of ' + table + '.', 'good');
      return;
    }
    if (act === 'ping') {
      const box = $('#op-ping');
      const r = await call('owner_ping', { p_session: S.session });
      if (box) box.innerHTML = '<div class="op-kv"><span>database</span><b>' + r.db_ms + ' ms</b></div>'
        + '<div class="op-kv"><span>storage</span><b>' + r.storage_ms + ' ms</b></div>'
        + '<div class="op-kv"><span>objects</span><b>' + num(r.storage_objects) + '</b></div>';
      return;
    }

    if (act === 'dice') { funSay('<div class="op-t" style="font-size:26px">🎲 d20: ' + (1 + Math.floor(Math.random() * 20)) + ' · d6: ' + (1 + Math.floor(Math.random() * 6)) + '</div>'); return; }
    if (act === 'randomuser') {
      const list = await call('owner_users', { p_session: S.session, p_limit: 100 });
      if (!list.length) { funSay('Nobody here.'); return; }
      const p = list[Math.floor(Math.random() * list.length)];
      funSay('<div class="op-t" style="font-size:18px">@' + esc(p.username || p.id) + '</div><div class="op-s">' + num(p.sent) + ' messages sent</div>');
      return;
    }
    if (act === 'eightball') { funSay('<div class="op-t" style="font-size:18px">🎱 ' + esc(ANSWERS[Math.floor(Math.random() * ANSWERS.length)]) + '</div>'); return; }
    if (act === 'quote') {
      const q = QUOTES[Math.floor(Math.random() * QUOTES.length)];
      funSay('<div class="op-t">' + esc(q) + '</div><div class="op-s">Copy it into Broadcast.</div>');
      return;
    }
    if (act === 'countdown') {
      let n = 10;
      funSay('<div class="op-t" style="font-size:26px">10</div>');
      const iv = setInterval(() => {
        n -= 1;
        funSay('<div class="op-t" style="font-size:26px">' + n + '</div>');
        if (n <= 0) { clearInterval(iv); funSay('<div class="op-t" style="font-size:22px">Time.</div>'); }
      }, 1000);
      return;
    }
    if (act === 'beep') {
      try {
        const ctx = new (window.AudioContext || window.webkitAudioContext)();
        const o = ctx.createOscillator(); const g = ctx.createGain();
        o.frequency.value = 660; o.connect(g); g.connect(ctx.destination);
        g.gain.setValueAtTime(0.15, ctx.currentTime);
        g.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + 0.35);
        o.start(); o.stop(ctx.currentTime + 0.36);
        funSay('Beeped.');
      } catch (e) { funSay('This browser will not play a sound.'); }
      return;
    }
    if (act === 'confetti') { confetti(); funSay('Confetti.'); return; }
    if (act === 'fakeload') {
      funSay('<div style="height:10px;background:#1d1d24;border-radius:6px;overflow:hidden"><div id="op-bar" style="height:100%;width:0;background:var(--accent);transition:width 1.4s"></div></div>');
      requestAnimationFrame(() => { const b = $('#op-bar'); if (b) b.style.width = '100%'; });
      return;
    }
    if (act === 'theme') {
      const list = ['#ffb86b', '#43d98a', '#8ecae6'];
      S.themeIx = ((S.themeIx || 0) + 1) % list.length;
      document.documentElement.style.setProperty('--accent', list[S.themeIx]);
      funSay('Accent is now ' + list[S.themeIx] + '.');
      return;
    }
    if (act === 'ticker') {
      const st = await call('owner_stats', { p_session: S.session });
      funSay('<div class="op-t" style="font-size:22px">' + num(st.online) + ' online</div><div class="op-s">' + num(st.messages_24h) + ' messages today</div>');
      return;
    }

    if (act === 'warn') {
      const user = hit.dataset.user;
      const reason = ($('#op-warn-reason').value || '').trim();
      if (!reason) { say('#op-danger-msg', 'Say what they did.', 'bad'); return; }
      await call('owner_warn', { p_session: S.session, p_user: user, p_reason: reason });
      $('#op-warn-reason').value = '';
      await loadStrikes(user);
      say('#op-danger-msg', 'Warning sent and recorded.', 'good');
      return;
    }
    if (act === 'clearstrikes') {
      const user = hit.dataset.user;
      if (!window.confirm('Clear every warning on this account?')) return;
      const n = await call('owner_strike_clear', { p_session: S.session, p_user: user });
      await loadStrikes(user);
      say('#op-person-msg', (n || 0) + (n === 1 ? ' strike cleared.' : ' strikes cleared.'), 'good');
      return;
    }
    if (act === 'verify') {
      const user = hit.dataset.user;
      const on = hit.dataset.on === '1';
      await call('owner_verify', { p_session: S.session, p_user: user, p_on: on });
      await openPerson(user);
      say('#op-person-msg', on ? 'Verified.' : 'Check removed.', 'good');
      return;
    }
    if (act === 'resetavatar') {
      await call('owner_reset_avatar', { p_session: S.session, p_user: hit.dataset.user });
      say('#op-danger-msg', 'Avatar and banner cleared.', 'good');
      return;
    }
    if (act === 'revokeall') {
      const n = await call('owner_revoke_all_roles', { p_session: S.session, p_user: hit.dataset.user });
      await openPerson(hit.dataset.user);
      say('#op-person-msg', 'Removed ' + num(n) + ' roles.', 'good');
      return;
    }
    if (act === 'mute') {
      const peer = await resolvePeer(hit.dataset.user);
      if (!peer) { say('#op-chat-msg', 'Type who they are chatting with.', 'bad'); return; }
      await call('owner_mute', { p_session: S.session, p_user: hit.dataset.user, p_peer: peer, p_hours: 24 });
      say('#op-chat-msg', 'Muted for 24 hours.', 'good');
      return;
    }
    if (act === 'exportchat') {
      const peer = await resolvePeer(hit.dataset.user);
      if (!peer) { say('#op-chat-msg', 'Type who they are chatting with.', 'bad'); return; }
      const out = await call('owner_export_chat', { p_session: S.session, p_a: hit.dataset.user, p_b: peer });
      downloadJson(out, 'hush-chat-' + new Date().toISOString().slice(0, 10) + '.json');
      say('#op-chat-msg', 'Exported ' + (out.messages || []).length + ' messages.', 'good');
      return;
    }
    if (act === 'clearchat') {
      const peer = await resolvePeer(hit.dataset.user);
      if (!peer) { say('#op-chat-msg', 'Type who they are chatting with.', 'bad'); return; }
      const n = await call('owner_clear_chat', { p_session: S.session, p_a: hit.dataset.user, p_b: peer });
      say('#op-chat-msg', 'Deleted ' + num(n) + ' messages.', 'good');
      return;
    }
    if (act === 'deleteuser') {
      const ok = window.confirm('Delete this account and everything it wrote? This cannot be undone.');
      if (!ok) return;
      await call('owner_delete_user', { p_session: S.session, p_user: hit.dataset.user });
      $('#op-sheet').innerHTML = '';
      await render();
      flash('Account deleted.');
      return;
    }

    if (act === 'pinmsg') {
      const on = hit.dataset.on === '1';
      await call('owner_pin_message', { p_session: S.session, p_message: hit.dataset.id, p_on: on });
      await runMessageSearch();
      flash(on ? 'Pinned for both people.' : 'Unpinned.');
      return;
    }
    if (act === 'wordtest') {
      const t = ($('#op-wordtest').value || '').trim();
      const hits = await call('owner_word_test', { p_session: S.session, p_text: t });
      say('#op-wordtest-msg', hits.length ? 'Would block: ' + hits.join(', ') : 'Nothing in that text is blocked.', hits.length ? 'bad' : 'good');
      return;
    }

    if (act === 'group') { await openGroup(hit.dataset.id); return; }
    if (act === 'grouprename') {
      await call('owner_group_rename', { p_session: S.session, p_id: hit.dataset.id, p_name: $('#op-g-name').value.trim(), p_emoji: $('#op-g-emoji').value.trim() || null });
      flash('Group renamed.');
      await openGroup(hit.dataset.id);
      return;
    }
    if (act === 'grouplock' || act === 'grouparm') {
      const on = hit.dataset.on === '1';
      if (act === 'grouplock') await call('owner_group_lock', { p_session: S.session, p_id: hit.dataset.id, p_on: on });
      else await call('owner_group_archive', { p_session: S.session, p_id: hit.dataset.id, p_on: on });
      await openGroup(hit.dataset.id);
      return;
    }
    if (act === 'groupkick' || act === 'grouptransfer') {
      const peer = await resolvePeer(null, '#op-g-user');
      if (!peer) { say('#op-group-msg', 'Type a username or id.', 'bad'); return; }
      if (act === 'groupkick') await call('owner_group_kick', { p_session: S.session, p_id: hit.dataset.id, p_user: peer });
      else await call('owner_group_transfer', { p_session: S.session, p_id: hit.dataset.id, p_user: peer });
      say('#op-group-msg', act === 'groupkick' ? 'Removed from the group.' : 'Group handed over.', 'good');
      return;
    }

    if (act === 'broadcastall') {
      const body = ($('#op-bc-body').value || '').trim();
      if (!body) { say('#op-bc-msg', 'Write the message first.', 'bad'); return; }
      const n = await call('owner_broadcast_all', { p_session: S.session, p_body: body });
      $('#op-bc-body').value = '';
      say('#op-bc-msg', 'Sent to ' + num(n) + ' accounts.', 'good');
      return;
    }
    if (act === 'schedule') {
      const body = ($('#op-sch-body').value || '').trim();
      const at = $('#op-sch-at').value;
      if (!body || !at) { say('#op-sch-msg', 'Need both a time and a message.', 'bad'); return; }
      await call('owner_schedule_shout', { p_session: S.session, p_at: new Date(at).toISOString(), p_body: body });
      await render();
      flash('Scheduled.');
      return;
    }
    if (act === 'cancelsch') {
      await call('owner_cancel_scheduled', { p_session: S.session, p_id: hit.dataset.id });
      await render();
      flash('Cancelled.');
      return;
    }
    if (act === 'resetconfig') {
      await call('owner_reset_config', { p_session: S.session });
      await render();
      flash('Maintenance cleared on every platform.');
      return;
    }
    if (act === 'rotate') {
      const codes = await call('owner_rotate_invites', { p_session: S.session, p_n: 3 });
      await render();
      flash('Old codes revoked, new ones: ' + codes.join(', '));
      return;
    }
    if (act === 'dbstats') { await loadSystem(); return; }
  } catch (err) {
    if (isSessionError(err)) { await lock(err.message); return; }
    console.error('owner panel:', err);
    const slot = $('#op-person-msg') || $('#op-danger-msg') || $('#op-shout-msg') || $('#op-inv-msg');
    if (slot) say('#' + slot.id, err.message, 'bad'); else alert(err.message);
  }
});

document.addEventListener('input', (e) => {
  const t = e.target;
  touchIdle();
  if (t.id === 'op-shout-body') {
    S.shout = t.value;
    const btn = $('#op-shout-send');
    if (btn) btn.disabled = !t.value.trim();
  }
  if (t.id === 'op-word') S.word = t.value;
  if (t.id === 'op-msgq') S.msgq = t.value;
  if (t.id === 'op-find') {
    const q = t.value.trim().toLowerCase();
    const box = $('#op-find-out');
    if (box) {
      const hits = DIRECTORY.filter((d) => !q || (d[0] + ' ' + d[2]).toLowerCase().includes(q));
      box.innerHTML = hits.length ? hits.map((d) => '<button class="op-chip" data-act="tab" data-tab="' + d[1] + '">' + esc(d[0]) + '</button>').join(' ')
        : '<div class="op-empty">Nothing by that name.</div>';
    }
  }
  if (t.id === 'op-search') {
    S.search = t.value.trim();
    clearTimeout(window.__opSearch);
    window.__opSearch = setTimeout(async () => { await render(); const f = $('#op-search'); if (f) { f.focus(); f.setSelectionRange(f.value.length, f.value.length); } }, 400);
  }
});

document.addEventListener('keydown', (e) => {
  if (e.key === 'Enter' && e.target.id === 'op-pass') unlock();
  touchIdle();
});

/* ---------------------------------------------------------------- start */

(async function start() {
  stamp();
  let auth = null;
  try {
    const res = await db.auth.getSession();
    auth = res.data ? res.data.session : null;
  } catch (e) {
    whoLine('Could not read the sign-in state: ' + esc(String(e.message || e)), true);
    say('#op-gate-msg', 'Press Unlock to try again, or reload the page.', 'bad');
    return;
  }
  if (!auth) {
    whoLine('Not signed in in this browser.', true);
    say('#op-gate-msg', 'Open Hush and sign in as the owner account, then come back to this page.', 'bad');
    $('#op-pass').disabled = true;
    $('#op-open').disabled = true;
    return;
  }
  const { data: me } = await db.from('profiles').select('role, username').eq('id', auth.user.id).maybeSingle();
  const handle = me && me.username ? '@' + me.username : (auth.user.email || 'unknown account');
  if (!me || me.role !== 'owner') {
    whoLine('Signed in as <b>' + esc(handle) + '</b> — that account is ' + esc((me && me.role) || 'not set up') + ', not an owner.', true);
    say('#op-gate-msg', 'This panel opens for the owner account only. You are signed in as ' + esc(handle)
      + '. Open Hush, sign out, sign in as the owner account, then come back to this page.', 'bad');
    $('#op-pass').disabled = true;
    $('#op-open').disabled = true;
    return;
  }
  whoLine('Signed in as <b>' + esc(handle) + '</b> · role <b>owner</b> · ' + BUILD.replace('build ', 'build '), false);
  if (S.session) {
    try { await call('owner_session_state', { p_session: S.session }); await openPanel(); return; }
    catch (e) { S.session = null; sessionStorage.removeItem(SESSION_KEY); }
  }
  $('#op-pass').focus();
})();

/* ---------------------------------------------------------------- console
   Every backend added in the fourth pass, as real controls. Nothing here is
   decorative: each button calls a function that exists and is granted. */

const DIRECTORY = [
  ['Numbers', 'numbers', 'accounts, messages, growth, health'],
  ['People', 'people', 'find a person, roles, ban, notes, chat'],
  ['Roles', 'roles', '35 roles and who holds them'],
  ['Moderation', 'moderation', 'reports, message search, blocked words'],
  ['Content', 'content', 'announcements, stories, clips, groups'],
  ['Growth', 'growth', 'invite codes, reach'],
  ['Safety', 'safety', 'switches, lockdown, security log, errors'],
  ['Platforms', 'platforms', 'versions, maintenance, export'],
  ['Console', 'console', 'comments, replies, schedules, limits, notes, bulk, csv, query, backup'],
  ['Fun', 'fun', 'toys, harmless'],
  ['System', 'system', 'tables, slow queries, busiest, silent, handles'],
  ['Audit', 'audit', 'every action taken']
];

async function tabConsole() {
  const [cm, tpl, sch, rates, ips, words, st] = await Promise.all([
    call('owner_comments', { p_session: S.session, p_limit: 20 }),
    call('owner_templates', { p_session: S.session }),
    call('owner_sched_msgs', { p_session: S.session }),
    call('owner_rates', { p_session: S.session }),
    call('owner_blocked_ips', { p_session: S.session }),
    call('owner_words', { p_session: S.session }),
    call('owner_settings', { p_session: S.session })
  ]);

  const commentRows = cm.length ? cm.map((c) => `
    <div class="op-row"><div class="op-grow"><div class="op-t">${esc(String(c.body || '').slice(0, 60))}</div>
    <div class="op-s">@${esc(c.username || '?')} on ${esc(String(c.caption || c.video_id || '').slice(0, 26))} · ${when(c.at)}${c.hidden ? ' · hidden' : ''}</div></div>
    <div class="op-acts"><button class="op-btn" data-act="cmhide" data-id="${c.id}" data-on="${c.hidden ? '0' : '1'}">${c.hidden ? 'Show' : 'Hide'}</button>
    <button class="op-btn is-danger" data-act="cmdel" data-id="${c.id}">Delete</button></div></div>`).join('') : '<div class="op-empty">No comments yet.</div>';

  const tplRows = tpl.length ? tpl.map((t) => `<div class="op-row"><div class="op-grow"><div class="op-t">${esc(t.label)}</div><div class="op-s">${esc(String(t.body).slice(0, 70))}</div></div>
    <div class="op-acts"><button class="op-btn is-danger" data-act="tpldel" data-id="${t.id}">Delete</button></div></div>`).join('') : '<div class="op-empty">No saved replies.</div>';

  const schRows = sch.length ? sch.map((x) => `<div class="op-row"><div class="op-grow"><div class="op-t">${esc(String(x.body).slice(0, 50))}</div>
    <div class="op-s">to @${esc(x.username || '?')} · ${new Date(x.at).toLocaleString()}</div></div>
    <div class="op-acts">${x.done ? '' : `<button class="op-btn is-danger" data-act="schmsgcancel" data-id="${x.id}">Cancel</button>`}</div></div>`).join('') : '<div class="op-empty">Nothing scheduled.</div>';

  const rateRows = rates.length ? rates.map((r) => `<div class="op-kv"><span>@${esc(r.username || r.user_id)}</span><b>${r.per_minute} / minute</b></div>`).join('') : '<div class="op-empty">No per-account limits.</div>';
  const ipRows = ips.length ? ips.map((i) => `<div class="op-row"><div class="op-grow"><div class="op-t">${esc(i.ip)}</div><div class="op-s">${esc(i.reason || '')} · ${when(i.at)}</div></div>
    <div class="op-acts"><button class="op-btn" data-act="unblockip" data-ip="${esc(i.ip)}">Unblock</button></div></div>`).join('') : '<div class="op-empty">No addresses blocked.</div>';
  const wordRows = words.length ? words.map((w) => `<div class="op-kv"><span>${esc(w.word)}</span><b>${esc(w.severity || 'block')}${w.auto_action ? ' · ' + esc(w.auto_action) : ''}</b></div>`).join('') : '<div class="op-empty">No words.</div>';

  return `
  <div class="op-kicker">Find a tool</div>
  <div class="op-card">
    <input class="op-input" id="op-find" placeholder="type a word: comments, invite, ban, query…" />
    <div id="op-find-out" style="margin-top:10px"></div>
  </div>

  <div class="op-kicker">Comments</div>
  <div class="op-card">${commentRows}
    <div class="op-two" style="margin-top:10px">
      <input class="op-input" id="op-cm-user" placeholder="username" />
      <button class="op-btn" data-act="cmoff">Turn commenting off</button>
    </div>
  </div>

  <div class="op-kicker">Saved replies</div>
  <div class="op-card">
    <div class="op-field"><label>Label</label><input class="op-input" id="op-tpl-label" placeholder="welcome" /></div>
    <div class="op-field"><label>Text</label><textarea class="op-text" id="op-tpl-body" placeholder="the reply"></textarea></div>
    <button class="op-btn is-go op-btn-wide" data-act="tpladd">Save the reply</button>
    <div style="margin-top:12px">${tplRows}</div>
  </div>

  <div class="op-kicker">Scheduled messages</div>
  <div class="op-card">
    <div class="op-field"><label>To (username)</label><input class="op-input" id="op-sm-user" placeholder="nour" /></div>
    <div class="op-field"><label>When</label><input class="op-input" id="op-sm-at" type="datetime-local" /></div>
    <div class="op-field"><label>Text</label><textarea class="op-text" id="op-sm-body" placeholder="what they get"></textarea></div>
    <button class="op-btn is-go op-btn-wide" data-act="schedmsg">Schedule it</button>
    <div style="margin-top:12px">${schRows}</div>
  </div>

  <div class="op-kicker">Rate limits</div>
  <div class="op-card">
    <div class="op-two">
      <input class="op-input" id="op-rate-user" placeholder="username" />
      <input class="op-input" id="op-rate-n" inputmode="numeric" placeholder="per minute" value="20" />
    </div>
    <button class="op-btn op-btn-wide" style="margin-top:10px" data-act="setrate">Set the limit</button>
    <div style="margin-top:12px">${rateRows}</div>
  </div>

  <div class="op-kicker">Addresses</div>
  <div class="op-card">
    <div class="op-two">
      <input class="op-input" id="op-ip" placeholder="203.0.113.9" />
      <input class="op-input" id="op-ip-why" placeholder="reason" />
    </div>
    <button class="op-btn is-danger op-btn-wide" style="margin-top:10px" data-act="blockip">Block and sign out</button>
    <div style="margin-top:12px">${ipRows}</div>
  </div>

  <div class="op-kicker">Words with severity</div>
  <div class="op-card">
    <div class="op-two">
      <input class="op-input" id="op-w-word" placeholder="word" />
      <select class="op-input" id="op-w-sev"><option value="block">block</option><option value="warn">warn</option><option value="flag">flag</option></select>
    </div>
    <button class="op-btn is-go op-btn-wide" style="margin-top:10px" data-act="setword">Add or update</button>
    <div style="margin-top:12px">${wordRows}</div>
  </div>

  <div class="op-kicker">Thresholds</div>
  <div class="op-card">
    <div class="op-note">Warnings before an account is suspended automatically. Currently ${esc(st.strikes_auto_ban || '3')}.</div>
    <input class="op-input" id="op-thresh" inputmode="numeric" value="${esc(st.strikes_auto_ban || '3')}" />
    <button class="op-btn op-btn-wide" style="margin-top:10px" data-act="setthresh">Save threshold</button>
  </div>

  <div class="op-kicker">Bulk</div>
  <div class="op-card">
    <div class="op-note">Paste usernames or ids, one per line.</div>
    <textarea class="op-text" id="op-bulk-ids" placeholder="nour&#10;qaweb1"></textarea>
    <div class="op-two" style="margin-top:10px">
      <select class="op-input" id="op-bulk-act"><option value="notify">notice</option><option value="ban">suspend</option><option value="unban">unsuspend</option><option value="verify">verify</option><option value="role">give a role</option></select>
      <input class="op-input" id="op-bulk-val" placeholder="text or role" />
    </div>
    <button class="op-btn is-go op-btn-wide" style="margin-top:10px" data-act="bulkgo">Run on all of them</button>
    <div class="op-msg" id="op-bulk-msg"></div>
  </div>

  <div class="op-kicker">CSV, query, backup</div>
  <div class="op-card">
    <div class="op-two">
      <select class="op-input" id="op-csv-table"><option>profiles</option><option>messages</option><option>videos</option><option>stories</option><option>groups</option><option>comments</option><option>reports</option><option>invite_codes</option><option>owner_audit</option></select>
      <button class="op-btn" data-act="csv">Download CSV</button>
    </div>
    <div class="op-field" style="margin-top:10px"><label>Read-only query</label><textarea class="op-text" id="op-sql" placeholder="select count(*) from messages"></textarea></div>
    <button class="op-btn op-btn-wide" data-act="runquery">Run it</button>
    <div id="op-sql-out" style="margin-top:10px"></div>
    <div class="op-two" style="margin-top:12px">
      <select class="op-input" id="op-bk-table"><option>feature_flags</option><option>app_config</option><option>owner_settings</option><option>roles</option><option>invite_codes</option></select>
      <button class="op-btn" data-act="backup">Back up</button>
    </div>
    <div class="op-msg" id="op-bk-msg"></div>
  </div>

  <div class="op-kicker">Health check</div>
  <div class="op-card">
    <button class="op-btn op-btn-wide" data-act="ping">Ping the database and storage</button>
    <div id="op-ping" style="margin-top:10px"></div>
  </div>`;
}

/* ---------------------------------------------------------------- fun
   Harmless toys. None of them writes to the database. */

const QUOTES = [
  'Small app, quiet rooms, good company.',
  'Ship it, then listen.',
  'The best notification is no notification.',
  'Slow is smooth, smooth is fast.',
  'Nobody reads the changelog. Everybody notices the bug.'
];
const ANSWERS = ['Yes', 'No', 'Ask again after coffee', 'Definitely', 'Not today', 'Ship it and see', 'Read the logs first'];

function funTab() {
  return `
  <div class="op-kicker">Toys</div>
  <div class="op-card">
    <div class="op-switch"><div class="op-grow"><div class="op-t">Database dice</div><div class="op-s">rolls a d20 and a d6</div></div>
      <button class="op-btn" data-act="dice">Roll</button></div>
    <div class="op-switch"><div class="op-grow"><div class="op-t">Random person</div><div class="op-s">picks one account at random</div></div>
      <button class="op-btn" data-act="randomuser">Pick</button></div>
    <div class="op-switch"><div class="op-grow"><div class="op-t">Magic 8-ball</div><div class="op-s">for feature decisions</div></div>
      <button class="op-btn" data-act="eightball">Shake</button></div>
    <div class="op-switch"><div class="op-grow"><div class="op-t">Quote for an announcement</div><div class="op-s">fills the broadcast box</div></div>
      <button class="op-btn" data-act="quote">Draw one</button></div>
    <div class="op-switch"><div class="op-grow"><div class="op-t">Countdown</div><div class="op-s">ten second timer</div></div>
      <button class="op-btn" data-act="countdown">Start</button></div>
    <div class="op-switch"><div class="op-grow"><div class="op-t">Sound test</div><div class="op-s">a short beep</div></div>
      <button class="op-btn" data-act="beep">Beep</button></div>
    <div class="op-switch"><div class="op-grow"><div class="op-t">Confetti</div><div class="op-s">harmless</div></div>
      <button class="op-btn" data-act="confetti">Throw</button></div>
    <div class="op-switch"><div class="op-grow"><div class="op-t">Fake loading bar</div><div class="op-s">purely decorative</div></div>
      <button class="op-btn" data-act="fakeload">Load</button></div>
    <div class="op-switch"><div class="op-grow"><div class="op-t">Panel theme</div><div class="op-s">amber, mint or ice</div></div>
      <button class="op-btn" data-act="theme">Switch</button></div>
    <div class="op-switch"><div class="op-grow"><div class="op-t">Online ticker</div><div class="op-s">how many are here right now</div></div>
      <button class="op-btn" data-act="ticker">Check</button></div>
  </div>
  <div class="op-card" id="op-fun-out"><div class="op-empty">Press something.</div></div>`;
}

function funSay(html) { const el = $('#op-fun-out'); if (el) el.innerHTML = html; }

function confetti() {
  for (let i = 0; i < 40; i++) {
    const d = document.createElement('div');
    d.style.cssText = 'position:fixed;z-index:9999;width:8px;height:8px;border-radius:2px;pointer-events:none;'
      + 'left:' + Math.random() * 100 + 'vw;top:-10px;background:' + ['#ffb86b', '#43d98a', '#8ecae6', '#c792ea', '#ff6b6b'][i % 5]
      + ';transition:transform 1.6s ease-in, opacity 1.6s';
    document.body.appendChild(d);
    requestAnimationFrame(() => {
      d.style.transform = 'translateY(' + (60 + Math.random() * 40) + 'vh) rotate(' + Math.random() * 720 + 'deg)';
      d.style.opacity = '0';
    });
    setTimeout(() => d.remove(), 1800);
  }
}
