import { prisma } from "../prisma.js";
import { addDays, sgDay } from "./growthDays.js";

/**
 * Where people leave the first open: a daily count per screen, sent by the app once per install and screen.
 * No account, device or address is kept with it.
 */
export const SETUP_FLOWS = ["classic", "first-open"] as const;
export const SETUP_STEPS = ["opening", "places", "verdicts", "reveal", "picks", "keep", "username", "share", "shared", "alerts", "friends", "done"] as const;
export type SetupFlow = (typeof SETUP_FLOWS)[number];
export type SetupStep = (typeof SETUP_STEPS)[number];

export async function countSetupStep(flow: SetupFlow, step: SetupStep, day = sgDay()) {
  await prisma.setupStepDay.upsert({
    where: { day_flow_step: { day, flow, step } },
    create: { day, flow, step, count: 1 },
    update: { count: { increment: 1 } },
  });
}

/** The last `days` days, per flow: how many reached each screen, in order. Flows nobody opened are left out. */
export async function setupFunnel(days = 30, today = sgDay()) {
  const rows = await prisma.setupStepDay.groupBy({
    by: ["flow", "step"],
    where: { day: { gt: addDays(today, -days), lte: today } },
    _sum: { count: true },
  });
  return SETUP_FLOWS.filter((flow) => rows.some((r) => r.flow === flow)).map((flow) => ({
    flow,
    steps: SETUP_STEPS.map((step) => ({ step, count: rows.find((r) => r.flow === flow && r.step === step)?._sum.count ?? 0 })),
  }));
}
