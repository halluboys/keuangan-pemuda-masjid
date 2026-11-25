import release from './release.json' with { type: 'json' };

export function parseRange(header, size) {
  if (!header) return { start: 0, end: size - 1, partial: false };
  const match = /^bytes=(\d*)-(\d*)$/.exec(header);
  if (!match || (!match[1] && !match[2])) return null;
  const start = match[1] ? Number(match[1]) : Math.max(0, size - Number(match[2]));
  const end = match[1] && match[2] ? Math.min(Number(match[2]), size - 1) : size - 1;
  return Number.isSafeInteger(start) && Number.isSafeInteger(end) && start >= 0 && start <= end && start < size
    ? { start, end, partial: true } : null;
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname.startsWith('/_release/')) return new Response('Not found', { status: 404 });
    if (!url.pathname.startsWith('/download/')) return env.ASSETS.fetch(request);
    if (!['GET', 'HEAD'].includes(request.method)) return new Response('Method not allowed', { status: 405, headers: { Allow: 'GET, HEAD' } });
    if (![ `/download/${release.filename}`, '/download/kaskita.apk' ].includes(decodeURI(url.pathname))) return new Response('Not found', { status: 404 });
    const range = parseRange(request.headers.get('Range'), release.bytes);
    if (!range) return new Response(null, { status: 416, headers: { 'Content-Range': `bytes */${release.bytes}` } });
    const { start, end, partial } = range;
    const headers = new Headers({
      'Content-Type': 'application/vnd.android.package-archive',
      'Content-Disposition': `attachment; filename="${release.filename}"`,
      'Content-Length': String(end - start + 1),
      'Accept-Ranges': 'bytes',
      'Cache-Control': 'public, max-age=3600',
      'X-Content-Type-Options': 'nosniff',
      'ETag': `"${release.sha256}"`,
    });
    if (partial) headers.set('Content-Range', `bytes ${start}-${end}/${release.bytes}`);
    if (request.method === 'HEAD') return new Response(null, { status: partial ? 206 : 200, headers });
    // Each static asset stays below Cloudflare's 25 MiB limit. Fetch sequentially
    // and stream the original APK bytes without buffering the 61 MiB download.
    let position = start;
    let reader;
    const body = new ReadableStream({
      async pull(controller) {
        try {
          if (!reader) {
            if (position > end) { controller.close(); return; }
            const index = Math.floor(position / release.chunkBytes);
            const localStart = position % release.chunkBytes;
            const localEnd = Math.min(end - index * release.chunkBytes, release.chunkBytes - 1);
            const assetUrl = new URL(`/_release/${release.version}-${index}.bin`, url);
            const response = await env.ASSETS.fetch(new Request(assetUrl, { headers: { Range: `bytes=${localStart}-${localEnd}` } }));
            if (response.status !== 206) throw new Error('Release asset unavailable');
            reader = response.body.getReader();
            position = index * release.chunkBytes + localEnd + 1;
          }
          const next = await reader.read();
          if (next.done) { reader.releaseLock(); reader = null; return this.pull(controller); }
          controller.enqueue(next.value);
        } catch (error) { controller.error(error); }
      },
      async cancel(reason) { await reader?.cancel(reason); },
    });
    return new Response(body, { status: partial ? 206 : 200, headers });
  },
};
