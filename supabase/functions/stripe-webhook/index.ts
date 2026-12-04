// Club Groups: Stripe webhook -> turn on the Season Pass.
// Supabase > Edge Functions > deploy as "stripe-webhook" with "Verify JWT" OFF.
// Secret needed: STRIPE_WEBHOOK_SECRET (whsec_...). SUPABASE_URL and the secret key
// (SUPABASE_SECRET_KEYS, or legacy SUPABASE_SERVICE_ROLE_KEY) are provided by Supabase automatically.
// Stripe event: checkout.session.completed. The app sends the user id as client_reference_id.

const enc = new TextEncoder();
const hex = (b: ArrayBuffer) => [...new Uint8Array(b)].map(x => x.toString(16).padStart(2, '0')).join('');

async function validSignature(body: string, header: string, secret: string): Promise<boolean> {
  const parts = Object.fromEntries(header.split(',').map(p => p.split('=') as [string, string]));
  const t = parts['t'];
  const sigs = header.split(',').filter(p => p.startsWith('v1=')).map(p => p.slice(3));
  if (!t || !sigs.length || Math.abs(Date.now() / 1000 - Number(t)) > 300) return false;
  const key = await crypto.subtle.importKey('raw', enc.encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const want = hex(await crypto.subtle.sign('HMAC', key, enc.encode(`${t}.${body}`)));
  return sigs.includes(want);
}

// Season runs Nov 1 - Apr 30. A pass bought May-Dec ends next Apr 30; Jan-Apr ends this Apr 30.
export function seasonEnd(now = new Date()): string {
  const y = now.getUTCMonth() >= 4 ? now.getUTCFullYear() + 1 : now.getUTCFullYear();
  return `${y}-04-30`;
}

export async function handle(req: Request, env: (k: string) => string | undefined): Promise<Response> {
  if (req.method !== 'POST') return new Response('ok');
  const body = await req.text();
  const ok = await validSignature(body, req.headers.get('stripe-signature') || '', env('STRIPE_WEBHOOK_SECRET') || '');
  if (!ok) return new Response('bad signature', { status: 400 });
  const ev = JSON.parse(body);
  if (ev.type !== 'checkout.session.completed') return new Response('ignored');
  const s = ev.data.object;
  const uid = s.client_reference_id;
  if (s.payment_status !== 'paid' || !uid || !/^[0-9a-f-]{36}$/i.test(uid)) return new Response('skipped');
  let key = env('SUPABASE_SERVICE_ROLE_KEY') || '';
  try { key = JSON.parse(env('SUPABASE_SECRET_KEYS') || '{}').default || key; } catch { /* keep legacy key */ }
  const headers: Record<string, string> = { apikey: key, 'Content-Type': 'application/json', Prefer: 'return=minimal' };
  if (key.startsWith('eyJ')) headers.Authorization = `Bearer ${key}`; // legacy JWT key
  const r = await fetch(`${env('SUPABASE_URL')}/rest/v1/accounts?user_id=eq.${uid}`, {
    method: 'PATCH',
    headers,
    body: JSON.stringify({ plan: 'season', season_end: seasonEnd() }),
  });
  if (!r.ok) return new Response('db error ' + r.status + ' ' + (await r.text()), { status: 500 });
  return new Response('unlocked');
}

if (typeof Deno !== 'undefined') Deno.serve(req => handle(req, k => Deno.env.get(k)));
