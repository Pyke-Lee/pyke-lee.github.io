/** 올릴 수 있는 형식. SVG나 HTML은 스크립트가 들어갈 수 있어 받지 않습니다. */
const EXTENSIONS: Record<string, string> = {
  "image/png": "png",
  "image/jpeg": "jpg",
  "image/webp": "webp",
  "image/gif": "gif",
  "image/avif": "avif",
  "application/pdf": "pdf",
};

export const MAX_UPLOAD_BYTES = 25 * 1024 * 1024;

export async function saveUpload(bucket: R2Bucket, file: File): Promise<string | null> {
  const extension = EXTENSIONS[file.type];
  if (!extension) return null;
  const now = new Date();
  const month = `${now.getUTCFullYear()}/${String(now.getUTCMonth() + 1).padStart(2, "0")}`;
  const key = `${month}/${crypto.randomUUID()}.${extension}`;
  await bucket.put(key, file.stream(), { httpMetadata: { contentType: file.type } });
  return `/media/${key}`;
}

/** 파일마다 이름이 새로 정해지므로 브라우저가 오래 저장해 두어도 됩니다. */
export async function serveMedia(bucket: R2Bucket, key: string, request: Request): Promise<Response | null> {
  const object = await bucket.get(key, { onlyIf: request.headers });
  if (!object) return null;
  const headers = new Headers({
    "cache-control": "public, max-age=31536000, immutable",
    "x-content-type-options": "nosniff",
    etag: object.httpEtag,
  });
  object.writeHttpMetadata(headers);
  if (!("body" in object)) return new Response(null, { status: 304, headers });
  return new Response(object.body, { headers });
}
