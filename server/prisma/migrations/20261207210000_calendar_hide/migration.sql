-- Bookings marked "Not a visit", per account, so every phone agrees. Additive: a new table.
CREATE TABLE "CalendarHide" (
    "userId" TEXT NOT NULL,
    "key" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "CalendarHide_pkey" PRIMARY KEY ("userId","key")
);

-- AddForeignKey
ALTER TABLE "CalendarHide" ADD CONSTRAINT "CalendarHide_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;
