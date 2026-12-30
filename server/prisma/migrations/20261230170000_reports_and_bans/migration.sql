-- A report outlives the account of whoever made it, without saying who that was (lib/account.ts, lib/moderation.ts).
ALTER TABLE "ContentReport" DROP CONSTRAINT "ContentReport_reporterId_fkey";
ALTER TABLE "ContentReport" ALTER COLUMN "reporterId" DROP NOT NULL;
ALTER TABLE "ContentReport" ADD CONSTRAINT "ContentReport_reporterId_fkey" FOREIGN KEY ("reporterId") REFERENCES "User"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- Everyone who's banned is looked up whenever somebody's friends are (lib/social.ts).
CREATE INDEX "User_bannedAt_idx" ON "User"("bannedAt");
