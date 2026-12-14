-- AlterTable
ALTER TABLE "User" ADD COLUMN     "leaderboards" BOOLEAN NOT NULL DEFAULT true;

-- CreateTable
CREATE TABLE "OutingGuest" (
    "token" TEXT NOT NULL,
    "outingId" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "invitedById" TEXT NOT NULL,
    "claimedById" TEXT,
    "claimedAt" TIMESTAMP(3),
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "OutingGuest_pkey" PRIMARY KEY ("token")
);

-- CreateIndex
CREATE INDEX "OutingGuest_invitedById_idx" ON "OutingGuest"("invitedById");

-- CreateIndex
CREATE UNIQUE INDEX "OutingGuest_outingId_name_key" ON "OutingGuest"("outingId", "name");

-- AddForeignKey
ALTER TABLE "OutingGuest" ADD CONSTRAINT "OutingGuest_outingId_fkey" FOREIGN KEY ("outingId") REFERENCES "Outing"("id") ON DELETE CASCADE ON UPDATE CASCADE;

