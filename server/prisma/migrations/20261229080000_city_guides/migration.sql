-- "Your guide": one public page per city in someone's name, holding only what they chose to publish.
CREATE TABLE "CityGuide" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "token" TEXT NOT NULL,
    "slug" TEXT NOT NULL,
    "city" TEXT NOT NULL,
    "country" TEXT,
    "live" BOOLEAN NOT NULL DEFAULT true,
    "intro" TEXT,
    "places" JSONB NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "CityGuide_pkey" PRIMARY KEY ("id")
);
CREATE UNIQUE INDEX "CityGuide_token_key" ON "CityGuide"("token");
CREATE UNIQUE INDEX "CityGuide_userId_slug_key" ON "CityGuide"("userId", "slug");
ALTER TABLE "CityGuide" ADD CONSTRAINT "CityGuide_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- Guide analytics: how often a guide was opened, sent someone to the App Store, or was saved. Counts only, never who.
CREATE TABLE "CityGuideDay" (
    "guideId" TEXT NOT NULL,
    "day" TEXT NOT NULL,
    "opens" INTEGER NOT NULL DEFAULT 0,
    "gets" INTEGER NOT NULL DEFAULT 0,
    "saves" INTEGER NOT NULL DEFAULT 0,

    CONSTRAINT "CityGuideDay_pkey" PRIMARY KEY ("guideId", "day")
);
ALTER TABLE "CityGuideDay" ADD CONSTRAINT "CityGuideDay_guideId_fkey" FOREIGN KEY ("guideId") REFERENCES "CityGuide"("id") ON DELETE CASCADE ON UPDATE CASCADE;
