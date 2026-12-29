-- 25% off Chili Pro's first year for bringing friends: one App Store code per person (lib/inviteOffer.ts).
CREATE TABLE "InviteOfferCode" (
    "code" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "expiresAt" TIMESTAMP(3) NOT NULL,
    "takenAt" TIMESTAMP(3),
    "userId" TEXT,

    CONSTRAINT "InviteOfferCode_pkey" PRIMARY KEY ("code")
);
CREATE UNIQUE INDEX "InviteOfferCode_userId_key" ON "InviteOfferCode"("userId");
ALTER TABLE "InviteOfferCode" ADD CONSTRAINT "InviteOfferCode_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE SET NULL ON UPDATE CASCADE;
