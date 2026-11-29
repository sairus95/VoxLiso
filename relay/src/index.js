// Relais des mots appris (Cloudflare Worker), 29/11/2026.
//
// Les téléphones qui l'ont accepté (Réglages > « Partager mes mots appris »)
// envoient ici, au plus une fois par jour, leurs mots confirmés au format
// `voxliso-words` (voir lib/word_pack.dart). Chaque nuit, la tâche GitHub
// « Liste commune des mots » les récupère avec la clé EXPORT_TOKEN, les
// fusionne (un mot doit venir de plusieurs téléphones) et propose la liste
// commune dans le dépôt (shared/mots-communs.json).
//
// - Aucune clé GitHub ici, rien qui identifie le téléphone : seulement un
//   identifiant tiré au hasard (`source`). L'adresse IP n'est jamais gardée :
//   seulement une empreinte (salée avec EXPORT_TOKEN) pendant 24 h, pour
//   limiter les envois.
// - Chaque liste est revérifiée ici (mêmes règles que l'application) et
//   réécrite proprement : un champ inconnu ou un mot mal formé est retiré.
// - Une liste reçue remplace la précédente du même téléphone ; elle est
//   oubliée après 400 jours sans nouvel envoi. DELETE l'efface tout de suite
//   (partage désactivé dans l'application).
//
// Points d'entrée :
//   GET    /v1/health  -> {"ok":true}
//   POST   /v1/packs   -> enregistre une liste (corps : JSON voxliso-words)
//   DELETE /v1/packs   -> efface la liste d'un téléphone (corps : {"source":"…"})
//   GET    /v1/packs   -> toutes les listes (en-tête Authorization: Bearer EXPORT_TOKEN)

export const MAX_BYTES = 256 * 1024;
export const MIN_INTERVAL_MS = 20 * 3600 * 1000; // un envoi par téléphone toutes les 20 h
export const MAX_PER_IP_PER_DAY = 10;
export const PACK_TTL_S = 400 * 24 * 3600;
const SUPPORTED_VERSION = 1;
const MAX_LANGS = 30;
const MAX_WORDS = 5000;
const MAX_FIXES = 2000;
const MAX_REJECTED = 2000;

const LANG = /^[a-z]{2,3}$/;
const SOURCE = /^[0-9a-f]{32}$/;
const WORD = /^\p{Ll}{3,24}$/u;
const APP = /^[0-9][0-9.]{0,19}$/;

export function validWord(w) {
  if (typeof w !== 'string' || !WORD.test(w)) return false;
  const n = [...w].length;
  return n >= 3 && n <= 24;
}

function count(v) {
  return Number.isInteger(v) && v > 0 ? Math.min(v, 1000000) : 1;
}

/** Liste propre (ou une erreur) : seulement ce que le format autorise. */
export function cleanPack(data) {
  if (!data || typeof data !== 'object' || Array.isArray(data)) return { error: 'not_a_pack' };
  if (data.format !== 'voxliso-words') return { error: 'not_a_pack' };
  if (!Number.isInteger(data.version) || data.version < 1) return { error: 'not_a_pack' };
  if (data.version > SUPPORTED_VERSION) return { error: 'version_too_new' };
  if (typeof data.source !== 'string' || !SOURCE.test(data.source)) return { error: 'bad_source' };
  const langs = {};
  let n = 0;
  const raw = data.langs && typeof data.langs === 'object' && !Array.isArray(data.langs) ? data.langs : {};
  for (const [code, l] of Object.entries(raw)) {
    if (n >= MAX_LANGS) break;
    if (!LANG.test(code) || !l || typeof l !== 'object' || Array.isArray(l)) continue;
    const words = {};
    const fixes = {};
    const rejected = [];
    if (l.words && typeof l.words === 'object' && !Array.isArray(l.words)) {
      for (const [w, c] of Object.entries(l.words)) {
        if (Object.keys(words).length >= MAX_WORDS) break;
        if (validWord(w)) words[w] = count(c);
      }
    }
    if (l.fixes && typeof l.fixes === 'object' && !Array.isArray(l.fixes)) {
      for (const [from, v] of Object.entries(l.fixes)) {
        if (Object.keys(fixes).length >= MAX_FIXES) break;
        if (!Array.isArray(v) || !validWord(from) || !validWord(v[0]) || v[0] === from) continue;
        fixes[from] = [v[0], count(v[1])];
      }
    }
    if (Array.isArray(l.rejected)) {
      for (const w of l.rejected) {
        if (rejected.length >= MAX_REJECTED) break;
        if (validWord(w) && !rejected.includes(w)) rejected.push(w);
      }
    }
    if (Object.keys(words).length || Object.keys(fixes).length || rejected.length) {
      langs[code] = { words, fixes, rejected };
      n++;
    }
  }
  return {
    pack: {
      format: 'voxliso-words',
      version: SUPPORTED_VERSION,
      source: data.source,
      app: typeof data.app === 'string' && APP.test(data.app) ? data.app : '',
      created: new Date().toISOString().slice(0, 10),
      sources: 1,
      langs,
    },
  };
}

function json(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' },
  });
}

async function sha256(text) {
  const d = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

function sameSecret(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string' || a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

async function readJson(request) {
  const len = Number(request.headers.get('content-length') || '0');
  if (len > MAX_BYTES) return { error: 'too_big', status: 413 };
  const text = await request.text();
  if (text.length > MAX_BYTES) return { error: 'too_big', status: 413 };
  try {
    return { data: JSON.parse(text) };
  } catch {
    return { error: 'not_json', status: 400 };
  }
}

/** Au plus MAX_PER_IP_PER_DAY envois par adresse IP (empreinte gardée 24 h). */
async function ipAllowed(request, env, now) {
  const ip = request.headers.get('cf-connecting-ip') || 'inconnue';
  const key = 'ip:' + (await sha256(ip + '|' + (env.EXPORT_TOKEN || ''))).slice(0, 32);
  const seen = Number((await env.WORDS.get(key)) || '0');
  if (seen >= MAX_PER_IP_PER_DAY) return false;
  await env.WORDS.put(key, String(seen + 1), { expirationTtl: 86400 });
  return true;
}

async function submit(request, env, now) {
  const body = await readJson(request);
  if (body.error) return json({ error: body.error }, body.status);
  const { pack, error } = cleanPack(body.data);
  if (error) return json({ error }, 400);
  const key = 'pack:' + pack.source;
  const previous = await env.WORDS.getWithMetadata(key);
  const at = previous && previous.metadata && previous.metadata.at;
  if (typeof at === 'number' && now - at < MIN_INTERVAL_MS) return json({ error: 'too_soon' }, 429);
  if (!(await ipAllowed(request, env, now))) return json({ error: 'too_many' }, 429);
  if (Object.keys(pack.langs).length === 0) {
    await env.WORDS.delete(key); // plus rien d'appris : on oublie ce téléphone
    return json({ ok: true, stored: false });
  }
  await env.WORDS.put(key, JSON.stringify(pack), { metadata: { at: now }, expirationTtl: PACK_TTL_S });
  return json({ ok: true, stored: true });
}

async function remove(request, env) {
  const body = await readJson(request);
  if (body.error) return json({ error: body.error }, body.status);
  const source = body.data && body.data.source;
  if (typeof source !== 'string' || !SOURCE.test(source)) return json({ error: 'bad_source' }, 400);
  await env.WORDS.delete('pack:' + source);
  return json({ ok: true });
}

async function exportAll(request, env) {
  if (!env.EXPORT_TOKEN) return json({ error: 'not_configured' }, 503);
  const auth = request.headers.get('authorization') || '';
  if (!sameSecret(auth, 'Bearer ' + env.EXPORT_TOKEN)) return json({ error: 'unauthorized' }, 401);
  const packs = [];
  let cursor;
  do {
    const page = await env.WORDS.list({ prefix: 'pack:', cursor });
    for (const k of page.keys) {
      const v = await env.WORDS.get(k.name, { type: 'json' });
      if (v) packs.push(v);
    }
    cursor = page.list_complete ? undefined : page.cursor;
  } while (cursor);
  return json({ format: 'voxliso-words-export', count: packs.length, packs });
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const now = Date.now();
    try {
      if (url.pathname === '/v1/health') return json({ ok: true });
      if (url.pathname === '/v1/packs') {
        if (request.method === 'POST') return await submit(request, env, now);
        if (request.method === 'DELETE') return await remove(request, env);
        if (request.method === 'GET') return await exportAll(request, env);
        return json({ error: 'method' }, 405);
      }
      return json({ error: 'not_found' }, 404);
    } catch (e) {
      return json({ error: 'internal' }, 500);
    }
  },
};
