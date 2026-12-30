-- Reels sent to @chili.app as a message (lib/instagram.ts).
CREATE TABLE "InstagramRef" ("token" TEXT NOT NULL, "userId" TEXT NOT NULL, "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP, CONSTRAINT "InstagramRef_pkey" PRIMARY KEY ("token"));
CREATE TABLE "InstagramLink" ("igId" TEXT NOT NULL, "userId" TEXT NOT NULL, "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP, CONSTRAINT "InstagramLink_pkey" PRIMARY KEY ("igId"));
CREATE TABLE "SentReel" ("id" TEXT NOT NULL, "userId" TEXT NOT NULL, "names" TEXT[], "city" TEXT, "link" TEXT, "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP, "doneAt" TIMESTAMP(3), CONSTRAINT "SentReel_pkey" PRIMARY KEY ("id"));
CREATE TABLE "KeptToken" ("name" TEXT NOT NULL, "sealed" TEXT NOT NULL, "fromHash" TEXT NOT NULL, "at" TIMESTAMP(3) NOT NULL, CONSTRAINT "KeptToken_pkey" PRIMARY KEY ("name"));
CREATE INDEX "InstagramRef_userId_idx" ON "InstagramRef"("userId");
CREATE INDEX "InstagramLink_userId_idx" ON "InstagramLink"("userId");
CREATE INDEX "SentReel_userId_doneAt_idx" ON "SentReel"("userId", "doneAt");
ALTER TABLE "InstagramRef" ADD CONSTRAINT "InstagramRef_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "InstagramLink" ADD CONSTRAINT "InstagramLink_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "SentReel" ADD CONSTRAINT "SentReel_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;
