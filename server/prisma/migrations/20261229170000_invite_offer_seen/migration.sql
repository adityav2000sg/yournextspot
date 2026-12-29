-- Who has been shown 25% off for bringing friends: nobody is told there's a limit, so it can't vanish on them.
ALTER TABLE "User" ADD COLUMN "inviteOfferSeenAt" TIMESTAMP(3);
