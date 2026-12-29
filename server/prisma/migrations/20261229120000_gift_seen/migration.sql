-- First Edition: when they opened it in the app, so the opening plays once per person and not once per phone.
ALTER TABLE "User" ADD COLUMN "giftSeenAt" TIMESTAMP(3);
