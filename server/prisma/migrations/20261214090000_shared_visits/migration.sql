-- Shared visits: a visit logged together, each person keeping their own linked record (Outing, OutingMember, VisitEntry.outingId).
-- CreateEnum
CREATE TYPE "OutingStatus" AS ENUM ('invited', 'joined', 'declined', 'left');

-- AlterTable
ALTER TABLE "VisitEntry" ADD COLUMN     "outingId" TEXT;

-- CreateTable
CREATE TABLE "Outing" (
    "id" TEXT NOT NULL,
    "creatorId" TEXT,
    "place" JSONB NOT NULL,
    "visitDate" TIMESTAMP(3) NOT NULL,
    "moment" TEXT,
    "guests" TEXT[] DEFAULT ARRAY[]::TEXT[],
    "bill" JSONB,
    "editedById" TEXT,
    "editedAt" TIMESTAMP(3),
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "Outing_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "OutingMember" (
    "outingId" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "status" "OutingStatus" NOT NULL DEFAULT 'invited',
    "invitedById" TEXT,
    "visitClientKey" TEXT,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "OutingMember_pkey" PRIMARY KEY ("outingId","userId")
);

-- CreateIndex
CREATE INDEX "OutingMember_userId_status_idx" ON "OutingMember"("userId", "status");

-- CreateIndex
CREATE INDEX "VisitEntry_outingId_idx" ON "VisitEntry"("outingId");

-- AddForeignKey
ALTER TABLE "VisitEntry" ADD CONSTRAINT "VisitEntry_outingId_fkey" FOREIGN KEY ("outingId") REFERENCES "Outing"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "OutingMember" ADD CONSTRAINT "OutingMember_outingId_fkey" FOREIGN KEY ("outingId") REFERENCES "Outing"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "OutingMember" ADD CONSTRAINT "OutingMember_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;

