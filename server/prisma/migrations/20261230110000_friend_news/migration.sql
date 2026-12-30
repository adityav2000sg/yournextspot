-- Friends' visits as alerts from the server (lib/friendNews.ts). Null: this phone makes those alerts itself.
ALTER TABLE "PushToken" ADD COLUMN "friendNewsSince" TIMESTAMP(3);
CREATE TABLE "FriendNews" (
  "viewerId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "visitId" TEXT NOT NULL REFERENCES "VisitEntry"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "sent" BOOLEAN NOT NULL DEFAULT false,
  "at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "FriendNews_pkey" PRIMARY KEY ("viewerId", "visitId")
);
CREATE INDEX "FriendNews_visitId_idx" ON "FriendNews"("visitId");
CREATE INDEX "FriendNews_at_idx" ON "FriendNews"("at");
CREATE INDEX "VisitEntry_createdAt_idx" ON "VisitEntry"("createdAt");
