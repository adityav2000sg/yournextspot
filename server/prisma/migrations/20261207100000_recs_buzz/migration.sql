-- AlterTable
ALTER TABLE "PlaceTag" ADD COLUMN "aesthetic" INTEGER NOT NULL DEFAULT 0,
ADD COLUMN "signature" TEXT NOT NULL DEFAULT '',
ADD COLUMN "bestFor" TEXT[] DEFAULT ARRAY[]::TEXT[],
ADD COLUMN "version" INTEGER NOT NULL DEFAULT 1;

-- CreateTable
CREATE TABLE "BuzzCity" (
    "city" TEXT NOT NULL,
    "refreshedAt" TIMESTAMP(3) NOT NULL,
    "feedsOk" INTEGER NOT NULL DEFAULT 0,
    "feedsFailed" TEXT[] DEFAULT ARRAY[]::TEXT[],
    "articles" INTEGER NOT NULL DEFAULT 0,
    "mentions" INTEGER NOT NULL DEFAULT 0,

    CONSTRAINT "BuzzCity_pkey" PRIMARY KEY ("city")
);

-- CreateTable
CREATE TABLE "BuzzArticle" (
    "url" TEXT NOT NULL,
    "city" TEXT NOT NULL,
    "source" TEXT NOT NULL,
    "title" TEXT NOT NULL,
    "publishedAt" TIMESTAMP(3),
    "readAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "BuzzArticle_pkey" PRIMARY KEY ("url")
);

-- CreateTable
CREATE TABLE "BuzzMention" (
    "id" TEXT NOT NULL,
    "city" TEXT NOT NULL,
    "nameKey" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "area" TEXT NOT NULL DEFAULT '',
    "kind" TEXT NOT NULL DEFAULT 'restaurant',
    "why" TEXT NOT NULL DEFAULT '',
    "signature" TEXT NOT NULL DEFAULT '',
    "aesthetic" BOOLEAN NOT NULL DEFAULT false,
    "source" TEXT NOT NULL,
    "url" TEXT NOT NULL,
    "title" TEXT NOT NULL,
    "publishedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "BuzzMention_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE INDEX "BuzzArticle_city_idx" ON "BuzzArticle"("city");

-- CreateIndex
CREATE UNIQUE INDEX "BuzzMention_url_nameKey_key" ON "BuzzMention"("url", "nameKey");

-- CreateIndex
CREATE INDEX "BuzzMention_city_publishedAt_idx" ON "BuzzMention"("city", "publishedAt");
