import dns from "node:dns";
import http from "node:http";
import https from "node:https";
import net from "node:net";

/**
 * Opens a page somebody shared, and only a page on the public internet. Where a name leads is checked as the
 * connection is made, and never more than MAX_BYTES of the answer is read.
 */
const MAX_BYTES = 400_000;
const TIMEOUT_MS = 6000;

const closed = new net.BlockList();
for (const [ip, bits] of [["0.0.0.0", 8], ["10.0.0.0", 8], ["100.64.0.0", 10], ["127.0.0.0", 8], ["169.254.0.0", 16], ["172.16.0.0", 12],
  ["192.0.0.0", 24], ["192.0.2.0", 24], ["192.88.99.0", 24], ["192.168.0.0", 16], ["198.18.0.0", 15], ["198.51.100.0", 24], ["203.0.113.0", 24], ["224.0.0.0", 3]] as const) closed.addSubnet(ip, bits, "ipv4");
// Of IPv6 only 2000::/3 is the public internet, and these parts of it can carry an IPv4 address inside.
const open6 = new net.BlockList();
open6.addSubnet("2000::", 3, "ipv6");
for (const [ip, bits] of [["2001::", 32], ["2001:db8::", 32], ["2002::", 16]] as const) closed.addSubnet(ip, bits, "ipv6");

export function isPublicAddress(ip: string): boolean {
  const v = net.isIP(ip);
  return v === 4 ? !closed.check(ip, "ipv4") : v === 6 ? open6.check(ip, "ipv6") && !closed.check(ip, "ipv6") : false;
}

type Resolve = (host: string) => Promise<{ address: string; family: number }[]>;
const resolveAll: Resolve = (host) => dns.promises.lookup(host, { all: true });

export type Answer = { status: number; location: string | null; text: string };

export function openPage(url: string, resolve: Resolve = resolveAll): Promise<Answer> {
  return new Promise((done, fail) => {
    const u = new URL(url);
    if (net.isIP(u.hostname.replace(/^\[|\]$/g, ""))) return fail(new Error("not a public page"));
    const lookup: net.LookupFunction = (host, opts, cb) => {
      resolve(host).then((found) => {
        // One private address among them is enough to say no.
        if (!found.length || !found.every((a) => isPublicAddress(a.address))) throw new Error("not a public page");
        if (opts.all) cb(null, found); else cb(null, found[0].address, found[0].family);
      }).catch((e: Error) => cb(e as NodeJS.ErrnoException, "", 4));
    };
    const req = (u.protocol === "https:" ? https : http).get(u, {
      lookup, agent: false, signal: AbortSignal.timeout(TIMEOUT_MS),
      headers: { "accept-language": "en", "user-agent": "ChiliLinkPreview/1.0", "accept-encoding": "identity" },
    }, (res) => {
      const chunks: Buffer[] = [];
      let size = 0;
      const finish = () => done({ status: res.statusCode ?? 0, location: res.headers.location ?? null, text: Buffer.concat(chunks).subarray(0, MAX_BYTES).toString("utf8") });
      res.on("data", (c: Buffer) => {
        chunks.push(c);
        size += c.length;
        if (size >= MAX_BYTES) { finish(); res.destroy(); }
      });
      res.on("end", finish);
      res.on("error", fail);
    });
    req.on("error", fail);
  });
}
