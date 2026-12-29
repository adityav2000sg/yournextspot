-- How many people reach each screen of the first open, per day. Counts only: nothing says who.
CREATE TABLE "SetupStepDay" (
    "day" TEXT NOT NULL,
    "flow" TEXT NOT NULL,
    "step" TEXT NOT NULL,
    "count" INTEGER NOT NULL DEFAULT 0,

    CONSTRAINT "SetupStepDay_pkey" PRIMARY KEY ("day", "flow", "step")
);
