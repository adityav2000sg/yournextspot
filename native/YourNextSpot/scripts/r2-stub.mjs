// GitHub's runner only: photos on visits, without Cloudflare. Every photo is the same made-up one, and nothing leaves this machine.
// Copied into the server's folder by ci-server.sh, so it finds the server's own packages.
import fs from "node:fs";
import { Readable } from "node:stream";
import { S3Client } from "@aws-sdk/client-s3";
const photo = fs.readFileSync(process.env.STUB_PHOTO);
S3Client.prototype.send = async (c) => {
  if (c.constructor.name === "HeadObjectCommand") return { ContentLength: photo.length };
  if (c.constructor.name !== "GetObjectCommand") return { Contents: [] };
  const m = /bytes=(\d+)-(\d+)/.exec(c.input.Range ?? ""), from = m ? +m[1] : 0, to = Math.min(m ? +m[2] : photo.length - 1, photo.length - 1);
  return { ContentRange: `bytes ${from}-${to}/${photo.length}`, ContentLength: to - from + 1, Body: Readable.from([photo.subarray(from, to + 1)]) };
};
