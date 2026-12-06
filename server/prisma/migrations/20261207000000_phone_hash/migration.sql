-- Phone numbers confirmed by text, stored only as a hash
ALTER TABLE "User" ADD COLUMN "phoneHash" TEXT;
ALTER TABLE "User" ADD COLUMN "phoneVerifiedAt" TIMESTAMP(3);
CREATE UNIQUE INDEX "User_phoneHash_key" ON "User"("phoneHash");
