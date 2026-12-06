-- AlterTable
ALTER TABLE "GooglePlaceRef" ADD COLUMN "coverRank" INTEGER,
ADD COLUMN "coverLocked" BOOLEAN NOT NULL DEFAULT false;
