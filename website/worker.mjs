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
    let skip = 0;
    let remaining = 0;
    const body = new ReadableStream({
      async pull(controller) {
        try {
          while (true) {
          if (!reader) {
            if (position > end) { controller.close(); return; }
            const index = Math.floor(position / release.chunkBytes);
            const localStart = position % release.chunkBytes;
            const localEnd = Math.min(end - index * release.chunkBytes, release.chunkBytes - 1);
            const assetUrl = new URL(`/_release/${release.version}-${index}.bin`, url);
            // The asset binding returns full 200 responses, even with Range.
            // Slice the byte stream here rather than assuming a 206 response.
            const response = await env.ASSETS.fetch(new Request(assetUrl));
            if (response.status !== 200) throw new Error('Release asset unavailable');
            reader = response.body.getReader();
            skip = localStart;
            remaining = localEnd - localStart + 1;
            position = index * release.chunkBytes + localEnd + 1;
          }
          const next = await reader.read();
          if (next.done) throw new Error('Incomplete release asset');
          if (skip >= next.value.byteLength) { skip -= next.value.byteLength; continue; }
          const value = next.value.subarray(skip, skip + remaining);
          skip = 0;
          remaining -= value.byteLength;
          if (remaining === 0) { await reader.cancel(); reader.releaseLock(); reader = null; }
          controller.enqueue(value);
          return;
          }
        } catch (error) { controller.error(error); }
      },
      async cancel(reason) { await reader?.cancel(reason); },
    });
    // Workers only preserves Content-Length for a known-length response body.
    const fixed = new FixedLengthStream(end - start + 1);
    body.pipeTo(fixed.writable).catch(() => {}); // pipeTo also errors the readable side.
    return new Response(fixed.readable, { status: partial ? 206 : 200, headers });
  },
};
