-- CreateTable
CREATE TABLE "AskBooking" (
    "userId" TEXT NOT NULL,
    "month" TEXT NOT NULL,
    "key" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "AskBooking_pkey" PRIMARY KEY ("userId","month")
);

-- AddForeignKey
ALTER TABLE "AskBooking" ADD CONSTRAINT "AskBooking_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;
