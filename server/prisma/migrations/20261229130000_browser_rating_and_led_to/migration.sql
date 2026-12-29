-- A verdict tapped on the guest link page, without the app.
ALTER TABLE "OutingGuest" ADD COLUMN "verdict" INTEGER, ADD COLUMN "ratedAt" TIMESTAMP(3);

-- The first time someone opened a friend's take on a spot.
CREATE TABLE "TakeSeen" (
  "viewerId" TEXT NOT NULL,
  "ownerId" TEXT NOT NULL,
  "spot" TEXT NOT NULL,
  "at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "TakeSeen_pkey" PRIMARY KEY ("viewerId", "ownerId", "spot")
);
CREATE INDEX "TakeSeen_ownerId_idx" ON "TakeSeen"("ownerId");
CREATE INDEX "TakeSeen_at_idx" ON "TakeSeen"("at");
ALTER TABLE "TakeSeen" ADD CONSTRAINT "TakeSeen_viewerId_fkey" FOREIGN KEY ("viewerId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "TakeSeen" ADD CONSTRAINT "TakeSeen_ownerId_fkey" FOREIGN KEY ("ownerId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- ...and then they went, and loved it.
CREATE TABLE "LedTo" (
  "ownerId" TEXT NOT NULL,
  "friendId" TEXT NOT NULL,
  "spot" TEXT NOT NULL,
  "visitId" TEXT NOT NULL,
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "toldAt" TIMESTAMP(3),
  CONSTRAINT "LedTo_pkey" PRIMARY KEY ("ownerId", "friendId", "spot")
);
CREATE INDEX "LedTo_friendId_idx" ON "LedTo"("friendId");
CREATE INDEX "LedTo_visitId_idx" ON "LedTo"("visitId");
CREATE INDEX "LedTo_toldAt_createdAt_idx" ON "LedTo"("toldAt", "createdAt");
ALTER TABLE "LedTo" ADD CONSTRAINT "LedTo_ownerId_fkey" FOREIGN KEY ("ownerId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "LedTo" ADD CONSTRAINT "LedTo_friendId_fkey" FOREIGN KEY ("friendId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "LedTo" ADD CONSTRAINT "LedTo_visitId_fkey" FOREIGN KEY ("visitId") REFERENCES "VisitEntry"("id") ON DELETE CASCADE ON UPDATE CASCADE;
