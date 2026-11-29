// Netlify evaluates generated redirect rules before the SPA fallback.
import { execFileSync } from "node:child_process";
import { writeFileSync } from "node:fs";

const target = process.env.RAILWAY_API_ORIGIN?.trim();
const env = { ...process.env };
let origin;
if (target) {
  const url = new URL(target);
  if (
    url.protocol !== "https:" ||
    url.username ||
    url.password ||
    url.pathname !== "/" ||
    url.search ||
    url.hash
  ) {
    throw new Error("RAILWAY_API_ORIGIN must be a public HTTPS origin.");
  }
  origin = url.origin;
  env.VITE_API_BASE = "/api";
}
execFileSync("npm", ["run", "build", "-w", "client"], {
  stdio: "inherit",
  env,
});
const routes = [];
if (origin)
  routes.push(
    "/api/* " + origin + "/api/:splat 200!",
    "/media/* " + origin + "/media/:splat 200!",
  );
else
  routes.push(
    "/api/places /.netlify/functions/places 200!",
    "/api/* /service-unavailable.json 404!",
  );
routes.push("/* /index.html 200");
writeFileSync("client/dist/_redirects", routes.join("\n") + "\n");
writeFileSync(
  "client/dist/service-unavailable.json",
  JSON.stringify({
    error:
      "Account services are unavailable. Your device passport is ready to use.",
  }),
);
