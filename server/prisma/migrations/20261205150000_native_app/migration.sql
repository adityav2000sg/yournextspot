-- CreateEnum
CREATE TYPE "FriendStatus" AS ENUM ('pending', 'accepted');

-- AlterTable
ALTER TABLE "ContentReport" ADD COLUMN     "reportedUserId" TEXT,
ADD COLUMN     "visitId" TEXT;

-- AlterTable
ALTER TABLE "User" ADD COLUMN     "appleSub" TEXT,
ADD COLUMN     "googleSub" TEXT,
ADD COLUMN     "homeCity" TEXT,
ADD COLUMN     "inviteCode" TEXT,
ADD COLUMN     "shareVisits" BOOLEAN NOT NULL DEFAULT true;

-- AlterTable
ALTER TABLE "VisitEntry" ADD COLUMN     "answers" JSONB,
ADD COLUMN     "applePlaceId" TEXT,
ADD COLUMN     "city" TEXT,
ADD COLUMN     "country" TEXT,
ADD COLUMN     "lat" DOUBLE PRECISION,
ADD COLUMN     "lng" DOUBLE PRECISION,
ADD COLUMN     "moment" TEXT,
ADD COLUMN     "rank" INTEGER,
ADD COLUMN     "verdict" INTEGER,
ADD COLUMN     "vibes" TEXT[] DEFAULT ARRAY[]::TEXT[],
ADD COLUMN     "withNames" TEXT[] DEFAULT ARRAY[]::TEXT[];

-- CreateTable
CREATE TABLE "Friendship" (
    "id" TEXT NOT NULL,
    "requesterId" TEXT NOT NULL,
    "addresseeId" TEXT NOT NULL,
    "status" "FriendStatus" NOT NULL DEFAULT 'pending',
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "Friendship_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "PlaceList" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "clientKey" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "emoji" TEXT,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "PlaceList_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "PlaceListItem" (
    "id" TEXT NOT NULL,
    "listId" TEXT NOT NULL,
    "placeKey" TEXT NOT NULL,
    "place" JSONB NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "PlaceListItem_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "CityIndex" (
    "key" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "restaurant" INTEGER NOT NULL,
    "coffee" INTEGER NOT NULL,
    "bar" INTEGER NOT NULL,
    "source" TEXT NOT NULL DEFAULT 'openstreetmap',
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "CityIndex_pkey" PRIMARY KEY ("key")
);

-- CreateIndex
CREATE INDEX "Friendship_addresseeId_idx" ON "Friendship"("addresseeId");

-- CreateIndex
CREATE UNIQUE INDEX "Friendship_requesterId_addresseeId_key" ON "Friendship"("requesterId", "addresseeId");

-- CreateIndex
CREATE INDEX "PlaceList_userId_idx" ON "PlaceList"("userId");

-- CreateIndex
CREATE UNIQUE INDEX "PlaceList_userId_clientKey_key" ON "PlaceList"("userId", "clientKey");

-- CreateIndex
CREATE UNIQUE INDEX "PlaceListItem_listId_placeKey_key" ON "PlaceListItem"("listId", "placeKey");

-- CreateIndex
CREATE UNIQUE INDEX "User_appleSub_key" ON "User"("appleSub");

-- CreateIndex
CREATE UNIQUE INDEX "User_googleSub_key" ON "User"("googleSub");

-- CreateIndex
CREATE UNIQUE INDEX "User_inviteCode_key" ON "User"("inviteCode");

-- AddForeignKey
ALTER TABLE "ContentReport" ADD CONSTRAINT "ContentReport_visitId_fkey" FOREIGN KEY ("visitId") REFERENCES "VisitEntry"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ContentReport" ADD CONSTRAINT "ContentReport_reportedUserId_fkey" FOREIGN KEY ("reportedUserId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "Friendship" ADD CONSTRAINT "Friendship_requesterId_fkey" FOREIGN KEY ("requesterId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "Friendship" ADD CONSTRAINT "Friendship_addresseeId_fkey" FOREIGN KEY ("addresseeId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "PlaceList" ADD CONSTRAINT "PlaceList_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "PlaceListItem" ADD CONSTRAINT "PlaceListItem_listId_fkey" FOREIGN KEY ("listId") REFERENCES "PlaceList"("id") ON DELETE CASCADE ON UPDATE CASCADE;

