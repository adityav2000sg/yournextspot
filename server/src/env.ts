import dotenv from "dotenv";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
// Load the repo-root .env (one level up from /server) and a local .env if present.
dotenv.config({ path: path.resolve(__dirname, "../../.env") });
dotenv.config();

export const env = {
  port: Number(process.env.PORT ?? 8080),
  databaseUrl: process.env.DATABASE_URL ?? "",
  jwtSecret: process.env.JWT_SECRET ?? "dev-insecure-secret-change-me",
  clientOrigin: process.env.CLIENT_ORIGIN ?? "http://localhost:5173",
  isProd: process.env.NODE_ENV === "production",

  resendApiKey: process.env.RESEND_API_KEY ?? "",
  otpFromEmail: process.env.OTP_FROM_EMAIL ?? "YourNextSpot <onboarding@resend.dev>",

  anthropicApiKey: process.env.ANTHROPIC_API_KEY ?? "",
  anthropicModel: process.env.ANTHROPIC_MODEL ?? "claude-haiku-4-5-20251001",

  uploadDir: process.env.UPLOAD_DIR ?? path.resolve(__dirname, "../../uploads"),
  publicMediaBase: (process.env.PUBLIC_MEDIA_BASE ?? "").replace(/\/$/, ""),

  // Native sign-in: audiences the identity tokens must be issued for.
  appleBundleIds: (process.env.APPLE_BUNDLE_IDS ?? "com.yournextspot.app").split(",").map((s) => s.trim()).filter(Boolean),
  googleClientIds: (process.env.GOOGLE_IOS_CLIENT_IDS ?? "").split(",").map((s) => s.trim()).filter(Boolean),
  // Public web page that opens invite links (and hosts privacy/support pages).
  publicWebBase: (process.env.PUBLIC_WEB_BASE || process.env.PUBLIC_MEDIA_BASE || "https://yournextspot.netlify.app").replace(/\/$/, ""),
};

export const hasEmail = Boolean(env.resendApiKey);
export const hasClaude = Boolean(env.anthropicApiKey);
