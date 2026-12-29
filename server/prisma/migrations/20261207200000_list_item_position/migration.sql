-- Keep list items in the order the app saved them. Additive: existing rows get 0 and fall back to createdAt.
ALTER TABLE "PlaceListItem" ADD COLUMN "position" INTEGER NOT NULL DEFAULT 0;
