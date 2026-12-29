import { test, after } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { createPrivateKey, sign, X509Certificate } from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { FOR_GOOD, isPro, proTransaction, readAppleJws } from "../server/src/lib/appStore.ts";
import { finishFor } from "../server/src/lib/cardColours.ts";

// A stand-in for Apple's chain: root, intermediate and signing certificate, with Apple's two marker extensions.
const dir = fs.mkdtempSync(path.join(os.tmpdir(), "chili-pro-"));
after(() => fs.rmSync(dir, { recursive: true, force: true }));
const f = (n: string) => path.join(dir, n);
const ssl = (...a: string[]) => execFileSync("openssl", a, { stdio: "pipe" });
function chain(tag: string, leafMark = true) {
  const make = (n: string, ext: string, by?: string) => {
    fs.writeFileSync(f(`${tag}${n}.ext`), ext);
    ssl("ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", f(`${tag}${n}.key`));
    ssl("req", "-new", "-key", f(`${tag}${n}.key`), "-subj", `/CN=${tag}${n}`, "-out", f(`${tag}${n}.csr`));
    ssl("x509", "-req", "-days", "2", "-in", f(`${tag}${n}.csr`), "-extfile", f(`${tag}${n}.ext`), "-out", f(`${tag}${n}.pem`),
      ...(by ? ["-CA", f(`${tag}${by}.pem`), "-CAkey", f(`${tag}${by}.key`), "-CAcreateserial"] : ["-signkey", f(`${tag}${n}.key`)]));
  };
  make("root", "basicConstraints=critical,CA:TRUE\n");
  make("mid", "basicConstraints=critical,CA:TRUE\n1.2.840.113635.100.6.2.1=DER:0500\n", "root");
  make("leaf", `basicConstraints=critical,CA:FALSE\n${leafMark ? "1.2.840.113635.100.6.11.1=DER:0500\n" : ""}`, "mid");
  const certs = ["leaf", "mid", "root"].map((n) => new X509Certificate(fs.readFileSync(f(`${tag}${n}.pem`))));
  const key = createPrivateKey(fs.readFileSync(f(`${tag}leaf.key`)));
  const jws = (payload: object) => {
    const b = (o: object) => Buffer.from(JSON.stringify(o)).toString("base64url");
    const head = `${b({ alg: "ES256", x5c: certs.map((c) => c.raw.toString("base64")) })}.${b(payload)}`;
    return `${head}.${sign("sha256", Buffer.from(head), { key, dsaEncoding: "ieee-p1363" }).toString("base64url")}`;
  };
  return { jws, root: certs[2].fingerprint256 };
}

const bundle = "com.adityavaidya.chili";
const tx = {
  bundleId: bundle, productId: `${bundle}.pro.yearly`, originalTransactionId: "1", signedDate: 1_798_000_000_000, expiresDate: 1_829_000_000_000,
  price: 29_990, currency: "USD", offerDiscountType: "FREE_TRIAL", environment: "Production",
};

test("a purchase signed down from the trusted root is read", async () => {
  const a = chain("a");
  assert.deepEqual(await readAppleJws(a.jws(tx), a.root), tx);
});

test("anything else signed is refused", async () => {
  const a = chain("b"), unmarked = chain("c", false);
  await assert.rejects(readAppleJws(a.jws(tx)), /App Store/);                         // a good chain, but not Apple's
  await assert.rejects(readAppleJws(unmarked.jws(tx), unmarked.root), /App Store/);   // not a receipt-signing certificate
  const [h, , s] = a.jws(tx).split(".");
  const forged = Buffer.from(JSON.stringify({ ...tx, expiresDate: 9e12 })).toString("base64url");
  await assert.rejects(readAppleJws(`${h}.${forged}.${s}`, a.root));
  await assert.rejects(readAppleJws("not.a.jws", a.root));
});

test("only Chili Pro counts, and TestFlight purchases are marked", () => {
  assert.equal(proTransaction(tx, bundle)?.trial, true);
  assert.equal(proTransaction(tx, bundle)?.sandbox, false);
  assert.equal(proTransaction({ ...tx, environment: "Sandbox" }, bundle)?.sandbox, true);
  assert.equal(proTransaction({ ...tx, bundleId: "com.other" }, bundle), null);
  assert.equal(proTransaction({ ...tx, productId: "com.other.thing" }, bundle), null);
  assert.equal(proTransaction({ ...tx, expiresDate: undefined }, bundle), null);
});

test("bought for good never runs out, unless it's refunded", () => {
  const once = { ...tx, productId: `${bundle}.pro.lifetime`, expiresDate: undefined, offerDiscountType: undefined };
  const t = proTransaction(once, bundle);
  assert.deepEqual(t?.expiresAt, FOR_GOOD);
  assert.equal(isPro({ proUntil: t?.expiresAt }), true);
  assert.equal(t?.trial, false);
  assert.deepEqual(proTransaction({ ...once, revocationDate: 1_799_000_000_000 }, bundle)?.revokedAt, new Date(1_799_000_000_000));
});

test("a picked finish is worn only while Pro runs", () => {
  const soon = new Date(Date.now() + 60_000), past = new Date(Date.now() - 60_000);
  assert.equal(isPro({ proUntil: soon }), true);
  assert.equal(isPro({ proUntil: past }), false);
  assert.equal(finishFor({ proUntil: soon, cardFinish: "connoisseur" }, "gem"), "connoisseur");
  assert.equal(finishFor({ proUntil: past, cardFinish: "connoisseur" }, "gem"), "gem");
  assert.equal(finishFor({ proUntil: soon, cardFinish: "toString" }, "gem"), "gem");
  // Their eating type's card instead of First Edition.
  assert.equal(finishFor({ proUntil: soon, cardFinish: "type" }, "gem"), "gem");
  assert.equal(finishFor(null, "gem"), "gem");
});
