import { googlePlaces } from "../../server/src/lib/googlePlaces";
export default function handler(request: Request, context: { ip: string }) {
  if (request.method !== "GET") return new Response(null, { status: 405 });
  return googlePlaces(new URL(request.url).searchParams, context.ip);
}
