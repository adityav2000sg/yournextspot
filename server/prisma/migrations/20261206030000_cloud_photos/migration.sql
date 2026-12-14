-- CreateTable
CREATE TABLE "CloudPhoto" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "visitClientKey" TEXT NOT NULL,
    "objectKey" TEXT NOT NULL,
    "contentType" TEXT NOT NULL,
    "bytes" INTEGER NOT NULL,
    "position" INTEGER NOT NULL DEFAULT 0,
    "uploaded" BOOLEAN NOT NULL DEFAULT false,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "CloudPhoto_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "CloudPhoto_objectKey_key" ON "CloudPhoto"("objectKey");

-- CreateIndex
CREATE INDEX "CloudPhoto_userId_visitClientKey_idx" ON "CloudPhoto"("userId", "visitClientKey");

-- AddForeignKey
ALTER TABLE "CloudPhoto" ADD CONSTRAINT "CloudPhoto_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;
