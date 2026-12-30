-- Which place a Reel, a TikTok or a page is about, as the people who shared it to Chili said (lib/linkPlaces.ts).
CREATE TABLE "LinkPlace" ("link" TEXT NOT NULL, "userId" TEXT NOT NULL, "placeKey" TEXT NOT NULL, "name" TEXT NOT NULL, "lat" DOUBLE PRECISION NOT NULL, "lng" DOUBLE PRECISION NOT NULL, "at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP, CONSTRAINT "LinkPlace_pkey" PRIMARY KEY ("link", "userId"));
CREATE INDEX "LinkPlace_userId_idx" ON "LinkPlace"("userId");
ALTER TABLE "LinkPlace" ADD CONSTRAINT "LinkPlace_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;
