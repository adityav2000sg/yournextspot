ALTER TABLE "User" ADD COLUMN "proUntil" TIMESTAMP(3), ADD COLUMN "cardFinish" TEXT;

CREATE TABLE "ProSubscription" (
    "originalId" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "productId" TEXT NOT NULL,
    "expiresAt" TIMESTAMP(3) NOT NULL,
    "revokedAt" TIMESTAMP(3),
    "signedAt" TIMESTAMP(3) NOT NULL,
    "trial" BOOLEAN NOT NULL,
    "priceMilli" INTEGER,
    "currency" TEXT,
    "sandbox" BOOLEAN NOT NULL,

    CONSTRAINT "ProSubscription_pkey" PRIMARY KEY ("originalId")
);

CREATE INDEX "ProSubscription_userId_idx" ON "ProSubscription"("userId");

ALTER TABLE "ProSubscription" ADD CONSTRAINT "ProSubscription_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;
