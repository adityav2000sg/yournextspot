-- Recommend me stops repeating itself: what each person was last shown. Additive: a new table.
CREATE TABLE "RecShown" (
    "userId" TEXT NOT NULL,
    "key" TEXT NOT NULL,
    "brand" TEXT NOT NULL DEFAULT '',
    "shownAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "RecShown_pkey" PRIMARY KEY ("userId","key")
);

-- CreateIndex
CREATE INDEX "RecShown_userId_shownAt_idx" ON "RecShown"("userId", "shownAt");

-- AddForeignKey
ALTER TABLE "RecShown" ADD CONSTRAINT "RecShown_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;
