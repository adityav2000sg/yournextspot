-- "Yes, I was there" on a shared visit, before (or without) a rating of your own.
ALTER TABLE "OutingMember" ADD COLUMN "acceptedAt" TIMESTAMP(3);
