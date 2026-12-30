-- When a subscription began, its free trial ended and it was first paid for.
ALTER TABLE "ProSubscription" ADD COLUMN "startedAt" TIMESTAMP(3), ADD COLUMN "trialEndsAt" TIMESTAMP(3), ADD COLUMN "paidAt" TIMESTAMP(3);

-- What Apple said happened to it: leaving, changing their mind, ending, coming back.
CREATE TABLE "ProEvent" (
    "id" TEXT NOT NULL,
    "originalId" TEXT NOT NULL,
    "kind" TEXT NOT NULL,
    "productId" TEXT NOT NULL,
    "trial" BOOLEAN NOT NULL,
    "at" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "ProEvent_pkey" PRIMARY KEY ("id")
);
CREATE INDEX "ProEvent_at_idx" ON "ProEvent"("at");
CREATE INDEX "ProEvent_originalId_idx" ON "ProEvent"("originalId");
ALTER TABLE "ProEvent" ADD CONSTRAINT "ProEvent_originalId_fkey" FOREIGN KEY ("originalId") REFERENCES "ProSubscription"("originalId") ON DELETE CASCADE ON UPDATE CASCADE;
