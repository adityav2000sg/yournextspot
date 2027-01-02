ALTER TABLE "OutingMember" ADD COLUMN "toldAt" TIMESTAMP(3);
CREATE INDEX "OutingMember_toldAt_idx" ON "OutingMember"("toldAt");
CREATE TABLE "TabSent" (
  "fromId" TEXT NOT NULL,
  "toId" TEXT NOT NULL,
  "sentAt" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "TabSent_pkey" PRIMARY KEY ("fromId", "toId"),
  CONSTRAINT "TabSent_fromId_fkey" FOREIGN KEY ("fromId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT "TabSent_toId_fkey" FOREIGN KEY ("toId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE
);
CREATE INDEX "TabSent_toId_idx" ON "TabSent"("toId");
