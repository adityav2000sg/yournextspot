import { Router, type Request } from "express";
import { z } from "zod";
import { env } from "../env.js";
import { prisma } from "../prisma.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";

/**
 * Backup receipt reader. The phone reads receipts itself for free (Apple's on-device text recognition and model);
 * it only sends a photo here when that read failed its own checks (no total, items that don't add up) or the phone
 * has no on-device model. We ask Gemini Flash-Lite (paid tier: Google doesn't train on it) for structured JSON.
 * Cost: about US$0.0003 a receipt. Caps: RECEIPT_AI_DAILY_CAP for everyone (default 100 a day, so at most about
 * US$1 a month), and a few a day per person. The photo is not stored.
 * Mounted under /native.
 */
export const receiptReadRouter = Router();

const me = (req: Request) => (req as Request & { auth?: AuthPayload }).auth!;
const PER_PERSON_DAILY = 8;
const perPerson = new Map<string, { day: string; n: number }>();

const today = () => new Date().toISOString().slice(0, 10);

async function spend(userId: string): Promise<boolean> {
  const day = today();
  const mine = perPerson.get(userId);
  const n = mine?.day === day ? mine.n : 0;
  if (n >= PER_PERSON_DAILY) return false;
  const row = await prisma.aiUsage.upsert({
    where: { day_kind: { day, kind: "receipt" } },
    create: { day, kind: "receipt", count: 1 },
    update: { count: { increment: 1 } },
  });
  if (row.count > env.receiptAiDailyCap) return false;
  perPerson.set(userId, { day, n: n + 1 });
  return true;
}

const PROMPT = `This is a photo of a restaurant, cafe or bar receipt. It may be curled, folded, faded or have flash glare.
"items": every food and drink line, with each line's price for all units together. Use title case names a person
would say, without codes.
"charges": every line the bill adds or takes off after the food and drink, each on its own, with the receipt's own
wording and rate, like "Service charge 10%", "GST 9%", "VAT 20%", "Sales tax", "Tip", "Cover charge", "Discount",
"Rounding". Discounts and negative rounding are negative numbers. Leave out lines that only say tax is already
included in the prices (like "incl. GST"), and leave out subtotal, total and payment lines (cash, card, change).
Set "unsure" true for any line whose name or price you can't read with confidence. Never invent a number: if the
total or subtotal can't be read, use 0. Currency is the symbol or code printed (like S$, $, £, €, SGD), else empty.`;

const line = {
  type: "OBJECT",
  properties: { name: { type: "STRING" }, price: { type: "NUMBER" }, unsure: { type: "BOOLEAN" } },
  required: ["name", "price", "unsure"],
};

const schema = {
  type: "OBJECT",
  properties: {
    items: { type: "ARRAY", items: line },
    charges: { type: "ARRAY", items: line },
    subtotal: { type: "NUMBER" },
    total: { type: "NUMBER" },
    currency: { type: "STRING" },
  },
  required: ["items", "charges", "subtotal", "total", "currency"],
};

const lineResult = z.object({ name: z.string(), price: z.number(), unsure: z.boolean().default(false) });
const result = z.object({
  items: z.array(lineResult).max(60),
  charges: z.array(lineResult).max(12).default([]),
  subtotal: z.number().default(0),
  total: z.number().default(0),
  currency: z.string().max(8).default(""),
});

receiptReadRouter.post("/receipt/read", requireAuth, async (req, res) => {
  if (!env.geminiApiKey) return res.status(503).json({ error: "Backup reader is off." });
  const body = z.object({ jpeg: z.string().min(100).max(4_000_000) }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "That photo didn't come through." });
  if (!(await spend(me(req).userId))) return res.status(429).json({ error: "We can't read any more receipts today. Type it in, or try again tomorrow." });

  try {
    const r = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${env.receiptAiModel}:generateContent`, {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-goog-api-key": env.geminiApiKey },
      body: JSON.stringify({
        contents: [{ parts: [{ inline_data: { mime_type: "image/jpeg", data: body.data.jpeg } }, { text: PROMPT }] }],
        // Default temperature for Gemini 3; room for thinking, which counts against maxOutputTokens.
        generationConfig: { responseMimeType: "application/json", responseSchema: schema, maxOutputTokens: 4096 },
      }),
      signal: AbortSignal.timeout(25_000),
    });
    if (!r.ok) {
      console.warn(`gemini receipt: ${r.status} ${(await r.text().catch(() => "")).slice(0, 300).replace(/\s+/g, " ")}`);
      return res.status(502).json({ error: "Couldn't read it this time." });
    }
    const data = (await r.json()) as { candidates?: { content?: { parts?: { text?: string }[] } }[] };
    const text = data.candidates?.[0]?.content?.parts?.map((p) => p.text ?? "").join("") ?? "";
    const parsed = result.safeParse(JSON.parse(text));
    if (!parsed.success) return res.status(502).json({ error: "Couldn't read it this time." });
    const p = parsed.data;
    res.json({
      items: p.items.filter((i) => i.name.trim() && i.price > 0).map((i) => ({ name: i.name.trim().slice(0, 80), price: i.price, unsure: i.unsure })),
      // Service charge, GST, VAT, tips, discounts (negative) and rounding, each on its own line.
      charges: p.charges.filter((c) => c.name.trim() && c.price !== 0).map((c) => ({ name: c.name.trim().slice(0, 40), price: c.price, unsure: c.unsure })),
      subtotal: p.subtotal > 0 ? p.subtotal : null,
      total: p.total > 0 ? p.total : null,
      currency: p.currency,
    });
  } catch {
    res.status(502).json({ error: "Couldn't read it this time." });
  }
});
