-- CreateTable
CREATE TABLE "PlaceTag" (
    "key" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "city" TEXT NOT NULL DEFAULT '',
    "setting" TEXT NOT NULL,
    "priceTier" INTEGER NOT NULL,
    "vibes" TEXT[] DEFAULT ARRAY[]::TEXT[],
    "cuisine" TEXT NOT NULL DEFAULT '',
    "crowd" TEXT NOT NULL DEFAULT '',
    "chain" BOOLEAN NOT NULL DEFAULT false,
    "reputation" INTEGER NOT NULL DEFAULT 0,
    "blurb" TEXT NOT NULL DEFAULT '',
    "taggedAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "PlaceTag_pkey" PRIMARY KEY ("key")
);
