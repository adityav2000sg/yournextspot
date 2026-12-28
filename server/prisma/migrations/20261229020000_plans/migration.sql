-- A plan: when, what and where, three places, and what everyone going said (in the app or on its web page).
CREATE TABLE "Plan" (
    "id" TEXT NOT NULL,
    "token" TEXT NOT NULL,
    "ownerId" TEXT NOT NULL,
    "at" TIMESTAMP(3) NOT NULL,
    "timeZone" TEXT,
    "kind" TEXT NOT NULL,
    "city" TEXT NOT NULL,
    "area" TEXT NOT NULL,
    "lat" DOUBLE PRECISION NOT NULL,
    "lng" DOUBLE PRECISION NOT NULL,
    "radius" INTEGER NOT NULL,
    "budget" INTEGER NOT NULL DEFAULT 0,
    "picks" JSONB NOT NULL DEFAULT '[]',
    "picksAt" TIMESTAMP(3),
    "chosen" TEXT,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "Plan_pkey" PRIMARY KEY ("id")
);
CREATE UNIQUE INDEX "Plan_token_key" ON "Plan"("token");
CREATE INDEX "Plan_ownerId_at_idx" ON "Plan"("ownerId", "at");
CREATE INDEX "Plan_at_idx" ON "Plan"("at");

CREATE TABLE "PlanVoice" (
    "id" TEXT NOT NULL,
    "planId" TEXT NOT NULL,
    "userId" TEXT,
    "secretHash" TEXT,
    "name" TEXT NOT NULL,
    "diet" TEXT[] DEFAULT ARRAY[]::TEXT[],
    "up" TEXT[] DEFAULT ARRAY[]::TEXT[],
    "skip" TEXT[] DEFAULT ARRAY[]::TEXT[],
    "budget" INTEGER NOT NULL DEFAULT 0,
    "votes" TEXT[] DEFAULT ARRAY[]::TEXT[],
    "answeredAt" TIMESTAMP(3),
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "PlanVoice_pkey" PRIMARY KEY ("id")
);
CREATE UNIQUE INDEX "PlanVoice_planId_userId_key" ON "PlanVoice"("planId", "userId");
CREATE UNIQUE INDEX "PlanVoice_planId_secretHash_key" ON "PlanVoice"("planId", "secretHash");
CREATE INDEX "PlanVoice_userId_idx" ON "PlanVoice"("userId");

ALTER TABLE "Plan" ADD CONSTRAINT "Plan_ownerId_fkey" FOREIGN KEY ("ownerId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "PlanVoice" ADD CONSTRAINT "PlanVoice_planId_fkey" FOREIGN KEY ("planId") REFERENCES "Plan"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "PlanVoice" ADD CONSTRAINT "PlanVoice_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;
