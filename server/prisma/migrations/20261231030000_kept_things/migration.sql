-- What an editor took down (30 days, to put back after an objection) or is keeping for the police (a year). No links to the
-- account or the report: it has to outlive both.
CREATE TABLE "KeptThing" (
    "id" TEXT NOT NULL,
    "police" BOOLEAN NOT NULL DEFAULT false,
    "kind" TEXT NOT NULL,
    "thingId" TEXT NOT NULL,
    "ownerId" TEXT,
    "reportId" TEXT NOT NULL,
    "reason" TEXT NOT NULL,
    "data" JSONB NOT NULL,
    "photoKeys" TEXT[] DEFAULT ARRAY[]::TEXT[],
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "until" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "KeptThing_pkey" PRIMARY KEY ("id")
);
CREATE INDEX "KeptThing_ownerId_idx" ON "KeptThing"("ownerId");
CREATE INDEX "KeptThing_until_idx" ON "KeptThing"("until");
