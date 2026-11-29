// Tests du relais, sans Cloudflare : node relay/test.mjs
import assert from 'node:assert/strict';
import worker, { cleanPack, MIN_INTERVAL_MS } from './src/index.js';

class FakeKV {
  constructor() {
    this.data = new Map();
  }
  async get(key, opts) {
    const e = this.data.get(key);
    if (!e) return null;
    return opts && opts.type === 'json' ? JSON.parse(e.value) : e.value;
  }
  async getWithMetadata(key) {
    const e = this.data.get(key);
    return e ? { value: e.value, metadata: e.metadata ?? null } : { value: null, metadata: null };
  }
  async put(key, value, opts = {}) {
    this.data.set(key, { value, metadata: opts.metadata });
  }
  async delete(key) {
    this.data.delete(key);
  }
  async list({ prefix }) {
    return { keys: [...this.data.keys()].filter((k) => k.startsWith(prefix)).map((name) => ({ name })), list_complete: true };
  }
}

const env = { WORDS: new FakeKV(), EXPORT_TOKEN: 'secret-de-test-1234567890' };
const src = 'a'.repeat(32);
const call = (method, path, body, headers = {}) =>
  worker.fetch(
    new Request('https://relais.test' + path, {
      method,
      headers: { 'cf-connecting-ip': '203.0.113.7', ...headers },
      body: body === undefined ? undefined : typeof body === 'string' ? body : JSON.stringify(body),
    }),
    env,
  );
const pack = (source, words, extra = {}) => ({
  format: 'voxliso-words',
  version: 1,
  source,
  app: '1.0.115',
  langs: { fr: { words, fixes: { rnaison: ['maison', 3] }, rejected: ['carnion'] } },
  ...extra,
});

let tests = 0;
async function test(name, fn) {
  await fn();
  tests++;
  console.log('ok -', name);
}

await test('santé', async () => {
  const r = await call('GET', '/v1/health');
  assert.equal(r.status, 200);
  assert.deepEqual(await r.json(), { ok: true });
});

await test('liste nettoyée : mots mal formés, champs inconnus et langues invalides retirés', async () => {
  const { pack: p } = cleanPack({
    ...pack(src, { arya: 5, HD: 2, x1y: 1, ok: 3, élodie: 2 }),
    secret: 'à retirer',
    langs: {
      fr: { words: { arya: 5, HD: 2, x1y: 1, ok: 3, élodie: 2 }, fixes: { abc: ['abc', 2], rnaison: ['maison', 3] } },
      '??': { words: { mot: 1 } },
    },
  });
  assert.deepEqual(Object.keys(p.langs), ['fr']);
  assert.deepEqual(p.langs.fr.words, { arya: 5, élodie: 2 });
  assert.deepEqual(p.langs.fr.fixes, { rnaison: ['maison', 3] });
  assert.equal(p.secret, undefined);
  assert.equal(cleanPack({ format: 'autre' }).error, 'not_a_pack');
  assert.equal(cleanPack({ format: 'voxliso-words', version: 9, source: src }).error, 'version_too_new');
  assert.equal(cleanPack({ format: 'voxliso-words', version: 1, source: 'court' }).error, 'bad_source');
});

await test('envoi enregistré, puis refusé avant 20 h', async () => {
  let r = await call('POST', '/v1/packs', pack(src, { arya: 5 }));
  assert.equal(r.status, 200);
  assert.equal((await r.json()).stored, true);
  r = await call('POST', '/v1/packs', pack(src, { arya: 6 }));
  assert.equal(r.status, 429);
  // 21 h plus tard : accepté, il remplace le précédent.
  const e = env.WORDS.data.get('pack:' + src);
  e.metadata.at -= MIN_INTERVAL_MS + 3600 * 1000;
  r = await call('POST', '/v1/packs', pack(src, { arya: 7, zorvan: 3 }));
  assert.equal(r.status, 200);
  assert.deepEqual(JSON.parse(env.WORDS.data.get('pack:' + src).value).langs.fr.words, { arya: 7, zorvan: 3 });
});

await test('pas de JSON, trop gros, mauvaise adresse : refusés', async () => {
  assert.equal((await call('POST', '/v1/packs', 'pas du json')).status, 400);
  assert.equal((await call('POST', '/v1/packs', 'x'.repeat(300 * 1024))).status, 413);
  assert.equal((await call('GET', '/ailleurs')).status, 404);
  assert.equal((await call('PUT', '/v1/packs', '{}')).status, 405);
});

await test("au plus 10 envois par jour depuis une même adresse IP, jamais gardée en clair", async () => {
  let last;
  for (let i = 0; i < 12; i++) {
    last = await call('POST', '/v1/packs', pack(i.toString(16).padStart(32, 'b'), { arya: 1 }), {
      'cf-connecting-ip': '198.51.100.9',
    });
  }
  assert.equal(last.status, 429);
  const keys = [...env.WORDS.data.keys()].join(' ');
  assert.equal(keys.includes('198.51.100.9'), false);
});

await test('export : clé obligatoire, toutes les listes', async () => {
  assert.equal((await call('GET', '/v1/packs')).status, 401);
  assert.equal((await call('GET', '/v1/packs', undefined, { authorization: 'Bearer faux' })).status, 401);
  const r = await call('GET', '/v1/packs', undefined, { authorization: 'Bearer ' + env.EXPORT_TOKEN });
  assert.equal(r.status, 200);
  const body = await r.json();
  assert.equal(body.format, 'voxliso-words-export');
  assert.ok(body.count >= 2);
  assert.ok(body.packs.every((p) => p.format === 'voxliso-words'));
});

await test('effacement à la demande du téléphone', async () => {
  assert.ok(env.WORDS.data.has('pack:' + src));
  assert.equal((await call('DELETE', '/v1/packs', { source: src })).status, 200);
  assert.equal(env.WORDS.data.has('pack:' + src), false);
  assert.equal((await call('DELETE', '/v1/packs', { source: 'x' })).status, 400);
});

await test('export impossible sans clé configurée', async () => {
  const r = await worker.fetch(new Request('https://relais.test/v1/packs'), { WORDS: new FakeKV() });
  assert.equal(r.status, 503);
});

console.log(`${tests} tests du relais réussis`);
