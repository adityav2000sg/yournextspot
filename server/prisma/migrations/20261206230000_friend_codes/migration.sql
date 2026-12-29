-- Friendly friend codes and contact matching
ALTER TABLE "User" ADD COLUMN "friendCode" TEXT;
ALTER TABLE "User" ADD COLUMN "emailHash" TEXT;
CREATE UNIQUE INDEX "User_friendCode_key" ON "User"("friendCode");
CREATE INDEX "User_emailHash_idx" ON "User"("emailHash");
UPDATE "User" SET "emailHash" = encode(sha256(lower("email")::bytea), 'hex') WHERE "email" NOT LIKE '%@users.yournextspot.app';
