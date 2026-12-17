-- Public or private account. Public: friends see your visit photos and can open your friend list.
-- Private: no photos, and only your friend count. Starts as whatever photo sharing each person had chosen.
ALTER TABLE "User" ADD COLUMN "publicProfile" BOOLEAN NOT NULL DEFAULT false;
UPDATE "User" SET "publicProfile" = "sharePhotos";
