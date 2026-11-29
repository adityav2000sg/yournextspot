ALTER TABLE "VisitEntry"
  ALTER COLUMN "spotId" DROP NOT NULL,
  ALTER COLUMN "rating" DROP NOT NULL,
  ALTER COLUMN "wouldReturn" DROP NOT NULL,
  ADD COLUMN "customName" TEXT,
  ADD COLUMN "customCategory" "Category",
  ADD COLUMN "customCuisine" TEXT,
  ADD COLUMN "customArea" TEXT,
  ADD COLUMN "clientKey" TEXT,
  ADD COLUMN "googlePlaceId" TEXT,
  ADD CONSTRAINT "VisitEntry_has_place" CHECK (
    "spotId" IS NOT NULL OR ("customName" IS NOT NULL AND "customCategory" IS NOT NULL)
  );
CREATE UNIQUE INDEX "VisitEntry_userId_clientKey_key" ON "VisitEntry"("userId", "clientKey");

CREATE TABLE "VisitMemoryPhoto" (
  "id" TEXT PRIMARY KEY,
  "visitId" TEXT NOT NULL REFERENCES "VisitEntry"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "jpeg" BYTEA NOT NULL
);
CREATE INDEX "VisitMemoryPhoto_visitId_idx" ON "VisitMemoryPhoto"("visitId");
