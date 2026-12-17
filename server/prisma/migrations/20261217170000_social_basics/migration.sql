ALTER TABLE "User" ADD COLUMN "founder" BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE "User" ADD COLUMN "username" TEXT;
ALTER TABLE "User" ADD COLUMN "activitySeenAt" TIMESTAMP(3);
CREATE UNIQUE INDEX "User_username_key" ON "User"("username");
ALTER TABLE "VisitEntry" ADD COLUMN "justMe" BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE "PushToken" ADD COLUMN "offKinds" TEXT[] DEFAULT ARRAY[]::TEXT[];
ALTER TABLE "VisitComment" ADD COLUMN "editedAt" TIMESTAMP(3);

CREATE TABLE "FriendMute" (
    "userId" TEXT NOT NULL,
    "mutedId" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "FriendMute_pkey" PRIMARY KEY ("userId","mutedId")
);

CREATE TABLE "ActivityNote" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "kind" TEXT NOT NULL,
    "byId" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "ActivityNote_pkey" PRIMARY KEY ("id")
);
CREATE INDEX "ActivityNote_userId_createdAt_idx" ON "ActivityNote"("userId", "createdAt");
