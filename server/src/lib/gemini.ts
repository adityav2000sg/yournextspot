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
    finishReason?: string;
    content?: { parts?: { text?: string }[] };
    groundingMetadata?: {
      webSearchQueries?: string[];
      searchEntryPoint?: { renderedContent?: string };
      groundingChunks?: { web?: { uri?: string; title?: string } }[];
    };
  }[];
};

/**
 * How each kind of Gemini call last went since the server started, for GET /recs/usage: when, and on a failure the
 * HTTP status and Google's short error status (NOT_FOUND, INVALID_ARGUMENT, RESOURCE_EXHAUSTED...). Never the prompt
 * or the answer.
 */
export const geminiHealth: Record<string, { at: string; ok: boolean; status?: number; reason?: string }> = {};
function note(label: string, ok: boolean, status?: number, reason?: string) {
  geminiHealth[label] = { at: new Date().toISOString(), ok, ...(status ? { status } : {}), ...(reason ? { reason: reason.slice(0, 160) } : {}) };
}

/** One structured (JSON schema) Gemini call. Null when there's no key or anything goes wrong. */
export async function geminiJson<T>(prompt: string, schema: unknown, opts: { model?: string; maxTokens?: number; timeoutMs?: number; label?: string } = {}): Promise<T | null> {
  if (!env.geminiApiKey) return null;
  const label = opts.label ?? "json";
  try {
    const r = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${opts.model ?? env.receiptAiModel}:generateContent`, {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-goog-api-key": env.geminiApiKey },
      body: JSON.stringify({
        contents: [{ parts: [{ text: prompt }] }],
        // Gemini 3 models want their default temperature; thinking counts against maxOutputTokens.
        generationConfig: { responseMimeType: "application/json", responseSchema: schema, maxOutputTokens: opts.maxTokens ?? 6000 },
      }),
      signal: AbortSignal.timeout(opts.timeoutMs ?? 25_000),
    });
    if (!r.ok) return logFailure(label, r);
    const data = (await r.json()) as GeminiResponse;
    const c = data.candidates?.[0];
    const text = c?.content?.parts?.map((p) => p.text ?? "").join("") ?? "";
    if (!text) { note(label, false, 200, `empty answer (finishReason ${c?.finishReason ?? "none"})`); return null; }
    const out = JSON.parse(text) as T;
    note(label, true);
    return out;
  } catch (e) {
    console.warn(`gemini ${label}: ${(e as Error).name}`);
    note(label, false, undefined, (e as Error).name);
    return null;
  }
}

/** Says in the logs why Gemini refused (model gone, key, quota), without the prompt. Always null. */
async function logFailure(kind: string, r: Response): Promise<null> {
  const body = await r.text().catch(() => "");
  console.warn(`gemini ${kind}: ${r.status} ${body.slice(0, 300).replace(/\s+/g, " ")}`);
  let reason = "";
  try {
    const e = (JSON.parse(body) as { error?: { status?: string; message?: string } }).error;
    reason = [e?.status, e?.message].filter(Boolean).join(": ");
  } catch { /* not JSON */ }
  note(kind, false, r.status, reason || undefined);
  return null;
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
        // Room for the model's thinking as well as the four short lines (thinking counts against this).
        generationConfig: { maxOutputTokens: 4096 },
      }),
      signal: AbortSignal.timeout(opts.timeoutMs ?? 40_000),
    });
    if (!r.ok) return logFailure("grounded", r);
    const data = (await r.json()) as GeminiResponse;
    const c = data.candidates?.[0];
    const text = c?.content?.parts?.map((p) => p.text ?? "").join("").trim() ?? "";
    if (!text) {
      console.warn(`gemini grounded: empty answer (finishReason ${c?.finishReason ?? "none"})`);
      return null;
    }
    const g = c?.groundingMetadata;
    return {
      text,
      queries: g?.webSearchQueries ?? [],
      searchHtml: g?.searchEntryPoint?.renderedContent ?? "",
      sources: (g?.groundingChunks ?? []).map((x) => ({ title: x.web?.title ?? "", uri: x.web?.uri ?? "" })).filter((x) => x.uri),
    };
  } catch (e) {
    console.warn(`gemini grounded: ${(e as Error).name}`);
    return null;
  }
}
