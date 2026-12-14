-- CreateTable
CREATE TABLE "GooglePlaceRef" (
    "key" TEXT NOT NULL,
    "googleId" TEXT,
    "checkedAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "GooglePlaceRef_pkey" PRIMARY KEY ("key")
);

-- CreateTable
CREATE TABLE "GooglePhotoUsage" (
    "day" TEXT NOT NULL,
    "count" INTEGER NOT NULL DEFAULT 0,

    CONSTRAINT "GooglePhotoUsage_pkey" PRIMARY KEY ("day")
);
