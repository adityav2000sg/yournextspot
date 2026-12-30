import assert from "node:assert/strict";
import test from "node:test";
import { cityIn, linkKind, placeNames, previewText } from "../server/src/lib/linkReader.ts";

test("link kinds", () => {
  assert.equal(linkKind("https://www.tiktok.com/@a/video/1"), "tiktok");
  assert.equal(linkKind("https://vm.tiktok.com/ZS123/"), "tiktok");
  assert.equal(linkKind("https://www.instagram.com/reel/abc/"), "instagram");
  assert.equal(linkKind("https://example.com/x"), "web");
  assert.equal(linkKind("javascript:alert(1)"), null);
  assert.equal(linkKind("not a url"), null);
});

test("place names from captions", () => {
  assert.deepEqual(placeNames("Best ribs of my life 🔥 📍 Burnt Ends, Dempsey #sgfood #fyp")[0], "Burnt Ends");
  assert.equal(placeNames("Dinner at Kurasu Kyoto was unreal")[0], "Kurasu Kyoto");
  assert.ok(placeNames("so good!! @dishoom_ldn").includes("dishoom"));
  assert.deepEqual(placeNames("Location: Taberna da Rua das Flores | Lisbon"), ["Taberna da Rua das Flores"]);
  assert.deepEqual(placeNames("#fyp #foodie"), []);
});

test("city in caption", () => {
  assert.equal(cityIn("Best bagel in NYC honestly", []), "New York");
  assert.equal(cityIn("Lisbon food diary day 2", ["lisbon"]), "Lisbon");
  assert.equal(cityIn("no city here", []), null);
});

test("preview tags", () => {
  const p = previewText(`<html><head><meta property="og:title" content="Chili &amp; Co on Instagram"><meta content="📍 Atlas Bar" property="og:description"></head></html>`);
  assert.equal(p.title, "Chili & Co on Instagram");
  assert.equal(p.description, "📍 Atlas Bar");
});

test("Instagram's pages are never opened, wherever the link starts from", async () => {
  const { readLink } = await import("../server/src/lib/linkFetch.ts");
  const real = globalThis.fetch, asked: string[] = [];
  globalThis.fetch = (async (u: string) => {
    asked.push(String(u));
    if (String(u).includes("short.example")) return new Response(null, { status: 302, headers: { location: "https://www.instagram.com/reel/abc/" } });
    if (String(u).includes("inside.example")) return new Response(null, { status: 302, headers: { location: "http://169.254.169.254/latest" } });
    if (String(u).includes("oembed")) return new Response(JSON.stringify({ title: "Dinner at Kurasu Kyoto", author_name: "a" }));
    return new Response(`<meta property="og:title" content="Atlas Bar">`);
  }) as typeof fetch;
  try {
    assert.deepEqual(await readLink("https://www.instagram.com/reel/abc/"), { caption: "", author: null, thumbnail: null, kind: "instagram" });
    assert.equal(asked.length, 0);
    assert.equal((await readLink("https://short.example/x")).caption, "");
    assert.equal((await readLink("https://inside.example/x")).caption, "");
    assert.ok(!asked.some((u) => /instagram|169\.254/.test(u)));
    assert.equal((await readLink("https://www.tiktok.com/@a/video/1")).caption, "Dinner at Kurasu Kyoto");
    assert.equal((await readLink("https://eater.example/atlas")).caption, "Atlas Bar");
  } finally { globalThis.fetch = real; }
});
