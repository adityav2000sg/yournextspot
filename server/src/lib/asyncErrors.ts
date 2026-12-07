import type { ErrorRequestHandler, NextFunction } from "express";

/**
 * Express 4 doesn't catch errors thrown inside async handlers: they become unhandled rejections, and Node 22 exits
 * on those. catchAsyncErrors() walks every route and middleware already mounted on the app (nested routers too)
 * and wraps each handler so a rejected promise goes to next(err), where finalErrorHandler answers with a 500.
 * Call it once, after every route is mounted. Self-contained so tests can load it.
 */

type Handler = ((...args: unknown[]) => unknown) & { __catches?: true; stack?: Layer[] };
type Layer = { handle: Handler; route?: { stack: Layer[] } };

function wrap(fn: Handler): Handler {
  if (fn.__catches) return fn;
  // Express tells error middleware (err, req, res, next) apart by its arity, so keep the original length.
  const nextAt = fn.length === 4 ? 3 : 2;
  const wrapped = function (this: unknown, ...args: unknown[]) {
    const ret = fn.apply(this, args);
    if (ret && typeof (ret as Promise<unknown>).then === "function") {
      (ret as Promise<unknown>).then(undefined, (err: unknown) => {
        const next = args[nextAt] as NextFunction | undefined;
        // next() with nothing would carry on to the next route, so a bare rejection still counts as an error.
        if (typeof next === "function") next(err ?? new Error("Handler rejected without a reason"));
        else console.error("Async handler failed:", err);
      });
    }
    return ret;
  } as Handler;
  Object.defineProperty(wrapped, "length", { value: fn.length });
  wrapped.__catches = true;
  return wrapped;
}

function walk(stack: Layer[]) {
  for (const layer of stack) {
    if (layer.route) {
      for (const l of layer.route.stack) l.handle = wrap(l.handle);
    } else if (Array.isArray(layer.handle?.stack)) {
      walk(layer.handle.stack);   // a mounted Router
    } else if (typeof layer.handle === "function") {
      layer.handle = wrap(layer.handle);
    }
  }
}

/** Wraps every handler mounted on an Express app or Router so async errors reach the error middleware. */
export function catchAsyncErrors(appOrRouter: unknown) {
  const target = appOrRouter as { _router?: { stack: Layer[] }; stack?: Layer[] };
  const stack = target._router?.stack ?? target.stack;
  if (Array.isArray(stack)) walk(stack);
}

const SORRY = "Something went wrong on our side.";

/** The last middleware: logs the error and answers with JSON. Client errors from body parsing keep their status. */
export const finalErrorHandler: ErrorRequestHandler = (err, req, res, next) => {
  const e = (err ?? {}) as { status?: unknown; statusCode?: unknown; type?: unknown };
  const status = Number(e.status ?? e.statusCode);
  if (status >= 400 && status < 500) {
    // Bad JSON, a body over the size limit and the like: the request's fault, not ours.
    if (res.headersSent) return next(err);
    return res.status(status).json({ error: status === 413 ? "That's too big to send." : "Check the request." });
  }
  console.error(`Unhandled error on ${req.method} ${req.originalUrl.split("?")[0]}:`, err);
  // Half a response is already out: let Express close the connection.
  if (res.headersSent) return next(err);
  res.status(500).json({ error: SORRY });
};
