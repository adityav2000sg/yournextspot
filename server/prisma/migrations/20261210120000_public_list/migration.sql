-- Opt-in public "best spots" page. Off for everyone until they turn it on. Additive.
ALTER TABLE "User" ADD COLUMN "publicList" BOOLEAN NOT NULL DEFAULT false;
