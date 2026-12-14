-- What friends see on a visit beyond the verdict, dishes and note: off until the person turns each on.
ALTER TABLE "User" ADD COLUMN "sharePhotos" BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE "User" ADD COLUMN "shareCompany" BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE "User" ADD COLUMN "shareSpend" BOOLEAN NOT NULL DEFAULT false;
