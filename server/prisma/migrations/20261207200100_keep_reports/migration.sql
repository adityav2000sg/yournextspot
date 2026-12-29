-- Reports outlive the visit or account they're about: the link is cleared instead of the report being deleted.
-- Only the ON DELETE rule changes (no columns, no data); the constraints are swapped in one transaction.

-- DropForeignKey
ALTER TABLE "ContentReport" DROP CONSTRAINT "ContentReport_visitId_fkey";

-- DropForeignKey
ALTER TABLE "ContentReport" DROP CONSTRAINT "ContentReport_reportedUserId_fkey";

-- AddForeignKey
ALTER TABLE "ContentReport" ADD CONSTRAINT "ContentReport_visitId_fkey" FOREIGN KEY ("visitId") REFERENCES "VisitEntry"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ContentReport" ADD CONSTRAINT "ContentReport_reportedUserId_fkey" FOREIGN KEY ("reportedUserId") REFERENCES "User"("id") ON DELETE SET NULL ON UPDATE CASCADE;
