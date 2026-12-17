ALTER TABLE "PushToken" ADD COLUMN "locale" TEXT;
ALTER TABLE "User" ADD COLUMN "tokensValidAfter" TIMESTAMP(3);

CREATE TABLE "RevokedToken" (
    "jti" TEXT NOT NULL,
    "expiresAt" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "RevokedToken_pkey" PRIMARY KEY ("jti")
);
CREATE INDEX "RevokedToken_expiresAt_idx" ON "RevokedToken"("expiresAt");
