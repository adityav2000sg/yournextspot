-- Founding-member numbers, in sign-up order for everyone already here.
CREATE SEQUENCE "User_memberNo_seq";
ALTER TABLE "User" ADD COLUMN "memberNo" INTEGER;
UPDATE "User" u SET "memberNo" = n.rn
FROM (SELECT id, ROW_NUMBER() OVER (ORDER BY "createdAt", id) AS rn FROM "User") n
WHERE u.id = n.id;
SELECT setval('"User_memberNo_seq"', COALESCE((SELECT MAX("memberNo") FROM "User"), 0) + 1, false);
ALTER TABLE "User" ALTER COLUMN "memberNo" SET DEFAULT nextval('"User_memberNo_seq"');
ALTER TABLE "User" ALTER COLUMN "memberNo" SET NOT NULL;
ALTER SEQUENCE "User_memberNo_seq" OWNED BY "User"."memberNo";
CREATE UNIQUE INDEX "User_memberNo_key" ON "User"("memberNo");

ALTER TABLE "User" ADD COLUMN "dietary" TEXT[] DEFAULT ARRAY[]::TEXT[];
ALTER TABLE "User" ADD COLUMN "source" TEXT;
ALTER TABLE "User" ADD COLUMN "sourceRef" TEXT;

CREATE TABLE "RateHit" (
    "id" BIGSERIAL NOT NULL,
    "name" TEXT NOT NULL,
    "key" TEXT NOT NULL,
    "at" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "RateHit_pkey" PRIMARY KEY ("id")
);
CREATE INDEX "RateHit_at_idx" ON "RateHit"("at");

CREATE TABLE "AppDiagnostic" (
    "id" TEXT NOT NULL,
    "userId" TEXT,
    "kind" TEXT NOT NULL,
    "appVersion" TEXT NOT NULL,
    "build" TEXT NOT NULL,
    "os" TEXT NOT NULL,
    "device" TEXT NOT NULL,
    "signature" TEXT NOT NULL,
    "payload" JSONB NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "AppDiagnostic_pkey" PRIMARY KEY ("id")
);
CREATE INDEX "AppDiagnostic_createdAt_idx" ON "AppDiagnostic"("createdAt");
CREATE INDEX "AppDiagnostic_signature_idx" ON "AppDiagnostic"("signature");

CREATE TABLE "ContactWatch" (
    "ownerId" TEXT NOT NULL,
    "hash" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "ContactWatch_pkey" PRIMARY KEY ("ownerId","hash")
);
CREATE INDEX "ContactWatch_hash_idx" ON "ContactWatch"("hash");
ALTER TABLE "ContactWatch" ADD CONSTRAINT "ContactWatch_ownerId_fkey" FOREIGN KEY ("ownerId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;

CREATE TABLE "GrowthDay" (
    "day" TEXT NOT NULL,
    "data" JSONB NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "GrowthDay_pkey" PRIMARY KEY ("day")
);

CREATE TABLE "ActiveDay" (
    "userId" TEXT NOT NULL,
    "day" TEXT NOT NULL,
    CONSTRAINT "ActiveDay_pkey" PRIMARY KEY ("userId","day")
);
CREATE INDEX "ActiveDay_day_idx" ON "ActiveDay"("day");
ALTER TABLE "ActiveDay" ADD CONSTRAINT "ActiveDay_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- Reactions, comments, closed flags, shared lists, Hot Takes pages
-- AlterTable
ALTER TABLE "ContentReport" ADD COLUMN     "commentId" TEXT,
ADD COLUMN     "commentText" TEXT;

-- AlterTable
ALTER TABLE "PlaceList" ADD COLUMN     "shareToken" TEXT,
ADD COLUMN     "shared" BOOLEAN NOT NULL DEFAULT false;

-- CreateTable
CREATE TABLE "VisitChili" (
    "visitId" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "VisitChili_pkey" PRIMARY KEY ("visitId","userId")
);

-- CreateTable
CREATE TABLE "VisitComment" (
    "id" TEXT NOT NULL,
    "visitId" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "text" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "VisitComment_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "ClosedFlag" (
    "placeKey" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "ClosedFlag_pkey" PRIMARY KEY ("placeKey","userId")
);

-- CreateTable
CREATE TABLE "HotTakesShare" (
    "token" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "year" INTEGER NOT NULL,
    "data" JSONB NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "HotTakesShare_pkey" PRIMARY KEY ("token")
);

-- CreateIndex
CREATE INDEX "VisitComment_visitId_createdAt_idx" ON "VisitComment"("visitId", "createdAt");

-- CreateIndex
CREATE INDEX "ClosedFlag_placeKey_idx" ON "ClosedFlag"("placeKey");

-- CreateIndex
CREATE UNIQUE INDEX "HotTakesShare_userId_year_key" ON "HotTakesShare"("userId", "year");

-- CreateIndex
CREATE UNIQUE INDEX "PlaceList_shareToken_key" ON "PlaceList"("shareToken");

-- AddForeignKey
ALTER TABLE "VisitChili" ADD CONSTRAINT "VisitChili_visitId_fkey" FOREIGN KEY ("visitId") REFERENCES "VisitEntry"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "VisitChili" ADD CONSTRAINT "VisitChili_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "VisitComment" ADD CONSTRAINT "VisitComment_visitId_fkey" FOREIGN KEY ("visitId") REFERENCES "VisitEntry"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "VisitComment" ADD CONSTRAINT "VisitComment_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ClosedFlag" ADD CONSTRAINT "ClosedFlag_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "HotTakesShare" ADD CONSTRAINT "HotTakesShare_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;

