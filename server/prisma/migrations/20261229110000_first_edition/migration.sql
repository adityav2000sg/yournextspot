-- First Edition given from the app: their number (1 to 50) and when the free Chili Pro that comes with it ends.
ALTER TABLE "User" ADD COLUMN "editionNo" INTEGER, ADD COLUMN "editionUntil" TIMESTAMP(3);
CREATE UNIQUE INDEX "User_editionNo_key" ON "User"("editionNo");
