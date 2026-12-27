// Hush: short-lived TURN credentials for signed-in call participants.
//
// The Turnix API token lives in this function's secrets and never reaches a
// client. Each signed-in user gets their own credential, good for an hour,
// instead of one fixed username/password shipped inside the app.
//
// Deploy:  tools turn-credentials (see supabase/README-turn.md)
// Secrets: TURNIX_API_TOKEN  (Turnix dashboard -> API tokens -> hush-backend)

const TURNIX_URL = 'https://turnix.io/api/v1/credentials/ice';
const TTL_SECONDS = 3600;
const MAX_PER_HOUR = 30;

const SUPABASE_URL = Deno.env.get('SUPABASE_URL') ?? '';
const SERVICE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
const TURNIX_API_TOKEN = Deno.env.get('TURNIX_API_TOKEN') ?? '';

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
  });
}

function rest(path: string, init: RequestInit = {}) {
  return fetch(`${SUPABASE_URL}/rest/v1/${path}`, {
    ...init,
    headers: {
      apikey: SERVICE_KEY,
      authorization: `Bearer ${SERVICE_KEY}`,
      'Content-Type': 'application/json',
      ...(init.headers ?? {}),
    },
  });
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return json({ error: 'method not allowed' }, 405);
  if (!TURNIX_API_TOKEN || !SUPABASE_URL || !SERVICE_KEY) {
    return json({ error: 'relay credentials are not configured' }, 503);
  }

  // Only a real signed-in account gets relay time. The publishable key is a
  // valid JWT too, so check it against the auth server instead of trusting the
  // signature alone.
  const auth = req.headers.get('authorization') ?? '';
  const token = auth.toLowerCase().startsWith('bearer ') ? auth.slice(7) : '';
  if (!token) return json({ error: 'not signed in' }, 401);

  const userRes = await fetch(`${SUPABASE_URL}/auth/v1/user`, {
    headers: { authorization: `Bearer ${token}`, apikey: SERVICE_KEY },
  });
  if (!userRes.ok) return json({ error: 'not signed in' }, 401);
  const user = await userRes.json().catch(() => null);
  if (!user?.id) return json({ error: 'not signed in' }, 401);

  // One account cannot drain the free relay allowance.
  const since = new Date(Date.now() - 3600_000).toISOString();
  const usedRes = await rest(
    `turn_credential_issues?select=id&user_id=eq.${user.id}&created_at=gte.${since}&limit=${MAX_PER_HOUR}`,
  );
  const used = usedRes.ok ? await usedRes.json().catch(() => []) : [];
  if (Array.isArray(used) && used.length >= MAX_PER_HOUR) {
    return json({ error: 'too many calls this hour, try again later' }, 429);
  }

  // Region: let Turnix route by the caller's address, which keeps EU Central
  // for Egypt (the only region the free plan issues) and stays correct if that
  // changes.
  const forwarded = req.headers.get('x-forwarded-for') ?? '';
  const clientIp = forwarded.split(',')[0].trim();

  let minted: { iceServers?: unknown; expiresAt?: string } | null = null;
  let status = 0;
  try {
    const res = await fetch(TURNIX_URL, {
      method: 'POST',
      headers: {
        authorization: `Bearer ${TURNIX_API_TOKEN}`,
        'Content-Type': 'application/json',
        ...(clientIp ? { 'X-TURN-CLIENT-IP': clientIp } : {}),
      },
      body: JSON.stringify({ ttl: TTL_SECONDS, room: 'hush', initiator_client: user.id.slice(0, 8) }),
    });
    status = res.status;
    minted = await res.json().catch(() => null);
  } catch (err) {
    console.error('turnix request failed', (err as Error).message);
    return json({ error: 'relay unavailable' }, 502);
  }
  if (!minted || status !== 200 || !Array.isArray(minted.iceServers)) {
    console.error('turnix refused', status, JSON.stringify(minted));
    return json({ error: 'relay unavailable' }, 502);
  }

  const region = String(
    (minted.iceServers as { urls?: string[] }[])
      .flatMap((s) => (Array.isArray(s.urls) ? s.urls : []))
      .map((u) => u.match(/^(?:turns?|stun):([^.]+)\./)?.[1] ?? '')
      .find((slug) => slug && slug !== 'stun') ?? '',
  );

  // Recorded so a real call can be traced back to a credential this backend
  // issued (and to which region, from which address).
  await rest('turn_credential_issues', {
    method: 'POST',
    headers: { Prefer: 'return=minimal' },
    body: JSON.stringify({
      user_id: user.id,
      region: region || null,
      client_ip: clientIp || null,
      expires_at: minted.expiresAt ?? null,
    }),
  }).catch(() => {});

  return json({ iceServers: minted.iceServers, expiresAt: minted.expiresAt ?? null, ttl: TTL_SECONDS });
});
