ALTER TABLE "User" ADD COLUMN "tabFree" TEXT;
ALTER TABLE "Outing" ADD COLUMN "paidBy" TEXT;

CREATE TABLE "TabMark" (
  "outingId" TEXT NOT NULL,
  "debtor" TEXT NOT NULL,
  "payer" TEXT NOT NULL,
  "cents" INTEGER NOT NULL,
  "claimed" BOOLEAN NOT NULL DEFAULT false,
  "batch" TEXT NOT NULL,
  "byId" TEXT,
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "TabMark_pkey" PRIMARY KEY ("outingId", "debtor", "payer")
);
CREATE INDEX "TabMark_batch_idx" ON "TabMark"("batch");
ALTER TABLE "TabMark" ADD CONSTRAINT "TabMark_outingId_fkey" FOREIGN KEY ("outingId") REFERENCES "Outing"("id") ON DELETE CASCADE ON UPDATE CASCADE;

CREATE TABLE "TabLink" (
  "token" TEXT NOT NULL,
  "ownerId" TEXT NOT NULL,
  "person" TEXT NOT NULL,
  "name" TEXT NOT NULL,
  "saidPaidAt" TIMESTAMP(3),
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "TabLink_pkey" PRIMARY KEY ("token")
);
CREATE INDEX "TabLink_ownerId_person_idx" ON "TabLink"("ownerId", "person");
ALTER TABLE "TabLink" ADD CONSTRAINT "TabLink_ownerId_fkey" FOREIGN KEY ("ownerId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;
