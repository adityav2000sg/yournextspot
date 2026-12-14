import { DeleteObjectsCommand, GetObjectCommand, HeadObjectCommand, ListObjectsV2Command, PutObjectCommand, S3Client } from "@aws-sdk/client-s3";
import { getSignedUrl } from "@aws-sdk/s3-request-presigner";
import { env, hasR2 } from "../env.js";

/** Cloudflare R2 speaks the S3 API. The bucket stays private; the app only ever gets short-lived signed URLs. */
let client: S3Client | null = null;
function r2() {
  if (!hasR2) throw new Error("R2 is not configured");
  client ??= new S3Client({
    region: "auto",
    endpoint: `https://${env.r2AccountId}.r2.cloudflarestorage.com`,
    credentials: { accessKeyId: env.r2AccessKeyId, secretAccessKey: env.r2SecretAccessKey },
  });
  return client;
}

export function uploadUrl(key: string, contentType: string, bytes: number) {
  return getSignedUrl(r2(), new PutObjectCommand({ Bucket: env.r2Bucket, Key: key, ContentType: contentType, ContentLength: bytes }), { expiresIn: 15 * 60 });
}

export function downloadUrl(key: string) {
  return getSignedUrl(r2(), new GetObjectCommand({ Bucket: env.r2Bucket, Key: key }), { expiresIn: 60 * 60 });
}

export async function exists(key: string) {
  try {
    const head = await r2().send(new HeadObjectCommand({ Bucket: env.r2Bucket, Key: key }));
    return head.ContentLength ?? 0;
  } catch {
    return null;
  }
}

/** Best effort: a stray object costs fractions of a cent, a failed account deletion costs trust. */
export async function removeObjects(keys: string[]) {
  if (!hasR2 || keys.length === 0) return;
  for (let i = 0; i < keys.length; i += 1000) {
    const batch = keys.slice(i, i + 1000).map((Key) => ({ Key }));
    try {
      await r2().send(new DeleteObjectsCommand({ Bucket: env.r2Bucket, Delete: { Objects: batch, Quiet: true } }));
    } catch (err) {
      console.error("R2 delete failed", err);
    }
  }
}

/**
 * Deletes every object under a folder-like prefix (for example "u/<userId>/" when an account goes), including
 * uploads that were never confirmed and so have no CloudPhoto row. Best effort, like removeObjects.
 */
export async function removePrefix(prefix: string) {
  // Never anything that could match the whole bucket or another person's folder.
  if (!hasR2 || prefix.length < 3 || !prefix.endsWith("/")) return;
  let token: string | undefined;
  do {
    try {
      const page = await r2().send(new ListObjectsV2Command({ Bucket: env.r2Bucket, Prefix: prefix, ContinuationToken: token, MaxKeys: 1000 }));
      await removeObjects((page.Contents ?? []).map((o) => o.Key).filter((k): k is string => !!k && k.startsWith(prefix)));
      token = page.IsTruncated ? page.NextContinuationToken : undefined;
    } catch (err) {
      console.error("R2 prefix delete failed", err);
      return;
    }
  } while (token);
}
