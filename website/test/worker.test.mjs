import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import worker, { parseRange } from '../worker.mjs';
import release from '../release.json' with { type: 'json' };

// Node's streams have no native FixedLengthStream; model its byte-count guard.
globalThis.FixedLengthStream = class extends TransformStream {
  constructor(length) {
    let written = 0;
    super({
      transform(value, controller) {
        written += value.byteLength;
        if (written > length) throw new Error('Too many bytes');
        controller.enqueue(value);
      },
      flush() { if (written !== length) throw new Error('Too few bytes'); },
    });
  }
};

const assets = {
  async fetch(request) {
    const pathname = new URL(request.url).pathname;
    if (!pathname.startsWith('/_release/')) return new Response('asset');
    const bytes = await readFile(new URL(`../dist${pathname}`, import.meta.url));
    // Match the real ASSETS binding: Range is ignored and the full asset is 200.
    return new Response(bytes, { status: 200 });
  },
};
const get = (path, init) => worker.fetch(new Request(`https://kaskita.example${path}`, init), { ASSETS: assets });

test('full streamed download matches the original signed release SHA-256', async () => {
  const response = await get('/download/KasKita%201.4.0.apk');
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('Content-Length'), String(release.bytes));
  assert.equal(response.headers.get('Content-Disposition'), 'attachment; filename="KasKita 1.4.0.apk"');
  const bytes = new Uint8Array(await response.arrayBuffer());
  assert.equal(bytes.length, release.bytes);
  assert.equal(createHash('sha256').update(bytes).digest('hex'), release.sha256);
});

test('resumable range crossing a chunk boundary preserves exact bytes', async () => {
  const start = release.chunkBytes - 12;
  const end = release.chunkBytes + 12;
  const response = await get('/download/kaskita.apk', { headers: { Range: `bytes=${start}-${end}` } });
  const left = await readFile(new URL('../dist/_release/1.4.0-0.bin', import.meta.url));
  const right = await readFile(new URL('../dist/_release/1.4.0-1.bin', import.meta.url));
  assert.equal(response.status, 206);
  assert.equal(response.headers.get('Content-Range'), `bytes ${start}-${end}/${release.bytes}`);
  assert.deepEqual(Buffer.from(await response.arrayBuffer()), Buffer.concat([left.subarray(-12), right.subarray(0, 13)]));
});

test('HEAD sends metadata without reading download assets', async () => {
  const response = await worker.fetch(new Request('https://example.com/download/kaskita.apk', { method: 'HEAD' }), { ASSETS: { fetch() { throw new Error('Unexpected read'); } } });
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('Content-Length'), String(release.bytes));
  assert.equal(await response.text(), '');
});

test('invalid ranges, raw chunks, unknown releases, and unsafe methods are rejected', async () => {
  for (const range of ['bytes=-0', 'bytes=abc', 'bytes=0-1,4-5', `bytes=${release.bytes}-`, 'bytes=40-1']) {
    assert.equal((await get('/download/kaskita.apk', { headers: { Range: range } })).status, 416);
  }
  assert.equal((await get('/_release/1.4.0-0.bin')).status, 404);
  assert.equal((await get('/download/unknown.apk')).status, 404);
  assert.equal((await get('/download/kaskita.apk', { method: 'POST' })).status, 405);
});

test('range parser handles suffix and open-ended ranges', () => {
  assert.deepEqual(parseRange('bytes=-12', 100), { start: 88, end: 99, partial: true });
  assert.deepEqual(parseRange('bytes=98-', 100), { start: 98, end: 99, partial: true });
  assert.deepEqual(parseRange('bytes=98-999', 100), { start: 98, end: 99, partial: true });
});
