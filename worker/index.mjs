// Stores listing photos in R2. The bucket binding means no R2 keys exist to leak.
const MAX_BYTES = 5 * 1024 * 1024;

// Trust the bytes, not the caller's Content-Type.
function imageType(bytes) {
  const starts = (at, ...values) => values.every((value, i) => bytes[at + i] === value);
  if (starts(0, 0xff, 0xd8, 0xff)) return 'image/jpeg';
  if (starts(0, 0x89, 0x50, 0x4e, 0x47)) return 'image/png';
  if (starts(0, 0x52, 0x49, 0x46, 0x46) && starts(8, 0x57, 0x45, 0x42, 0x50)) return 'image/webp';
  return null;
}

async function upload(request, env) {
  const authorization = request.headers.get('Authorization');
  if (!authorization) return Response.json({ error: 'Sign in first' }, { status: 401 });
  const auth = await fetch(`${env.SUPABASE_URL}/auth/v1/user`, {
    headers: { Authorization: authorization, apikey: request.headers.get('apikey') ?? '' },
  });
  if (auth.status >= 500) return Response.json({ error: 'Sign-in check failed' }, { status: 502 });
  if (!auth.ok) return Response.json({ error: 'Sign in first' }, { status: 401 });
  const { id } = await auth.json();

  if (Number(request.headers.get('Content-Length')) > MAX_BYTES) {
    return Response.json({ error: 'Photo is over 5 MB' }, { status: 413 });
  }
  const body = await request.arrayBuffer();
  if (body.byteLength > MAX_BYTES) {
    return Response.json({ error: 'Photo is over 5 MB' }, { status: 413 });
  }
  const contentType = imageType(new Uint8Array(body));
  if (!contentType) return Response.json({ error: 'Use a JPEG, PNG or WebP photo' }, { status: 415 });

  const key = `${id}/${crypto.randomUUID()}`;
  await env.PHOTOS.put(key, body, { httpMetadata: { contentType } });
  return Response.json({ key }, { status: 201 });
}

export default {
  async fetch(request, env) {
    const key = new URL(request.url).pathname.slice(1);
    if (request.method === 'POST' && !key) return upload(request, env);
    if (request.method !== 'GET' || !key) return new Response('Not found', { status: 404 });

    const photo = await env.PHOTOS.get(key);
    if (!photo) return new Response('Not found', { status: 404 });
    return new Response(photo.body, {
      headers: {
        'Content-Type': photo.httpMetadata.contentType,
        'X-Content-Type-Options': 'nosniff',
        // A key is never reused, so its photo never changes.
        'Cache-Control': 'public, max-age=31536000, immutable',
      },
    });
  },
};
