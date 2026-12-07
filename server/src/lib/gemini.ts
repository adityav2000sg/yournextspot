import { env } from "../env.js";
import { prisma } from "../prisma.js";

/** Counts one use of something capped per day; false once today's allowance is gone. */
export async function spend(kind: string, cap: number): Promise<boolean> {
  const day = new Date().toISOString().slice(0, 10);
  const row = await prisma.aiUsage.upsert({ where: { day_kind: { day, kind } }, create: { day, kind, count: 1 }, update: { count: { increment: 1 } } });
  return row.count <= cap;
}

type GeminiResponse = {
  candidates?: {
    content?: { parts?: { text?: string }[] };
    groundingMetadata?: {
      webSearchQueries?: string[];
      searchEntryPoint?: { renderedContent?: string };
      groundingChunks?: { web?: { uri?: string; title?: string } }[];
    };
  }[];
};

/** One structured (JSON schema) Gemini call. Null when there's no key or anything goes wrong. */
export async function geminiJson<T>(prompt: string, schema: unknown, opts: { model?: string; maxTokens?: number; timeoutMs?: number } = {}): Promise<T | null> {
  if (!env.geminiApiKey) return null;
  try {
    const r = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${opts.model ?? env.receiptAiModel}:generateContent`, {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-goog-api-key": env.geminiApiKey },
      body: JSON.stringify({
        contents: [{ parts: [{ text: prompt }] }],
        generationConfig: { temperature: 0, responseMimeType: "application/json", responseSchema: schema, maxOutputTokens: opts.maxTokens ?? 6000 },
      }),
      signal: AbortSignal.timeout(opts.timeoutMs ?? 25_000),
    });
    if (!r.ok) return null;
    const data = (await r.json()) as GeminiResponse;
    return JSON.parse(data.candidates?.[0]?.content?.parts?.map((p) => p.text ?? "").join("") ?? "null") as T;
  } catch {
    return null;
  }
}

export type Grounded = { text: string; queries: string[]; searchHtml: string; sources: { title: string; uri: string }[] };

/**
 * A Gemini answer grounded in Google Search. Google's terms: show it only to the person who asked, with the
 * Search Suggestions (searchHtml) displayed as given, and don't keep it. So this is never cached or stored.
 */
export async function geminiGrounded(prompt: string, opts: { model?: string; timeoutMs?: number } = {}): Promise<Grounded | null> {
  if (!env.geminiApiKey) return null;
  try {
    const r = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${opts.model ?? env.wordAiModel}:generateContent`, {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-goog-api-key": env.geminiApiKey },
      body: JSON.stringify({
        contents: [{ parts: [{ text: prompt }] }],
        tools: [{ google_search: {} }],
        generationConfig: { temperature: 0.2, maxOutputTokens: 1200 },
      }),
      signal: AbortSignal.timeout(opts.timeoutMs ?? 30_000),
    });
    if (!r.ok) return null;
    const data = (await r.json()) as GeminiResponse;
    const c = data.candidates?.[0];
    const text = c?.content?.parts?.map((p) => p.text ?? "").join("").trim() ?? "";
    if (!text) return null;
    const g = c?.groundingMetadata;
    return {
      text,
      queries: g?.webSearchQueries ?? [],
      searchHtml: g?.searchEntryPoint?.renderedContent ?? "",
      sources: (g?.groundingChunks ?? []).map((x) => ({ title: x.web?.title ?? "", uri: x.web?.uri ?? "" })).filter((x) => x.uri),
    };
  } catch {
    return null;
  }
}
