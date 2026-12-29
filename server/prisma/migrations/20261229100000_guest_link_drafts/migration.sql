-- A guest link can be sent while the visit is still being logged: it waits for the visit by its client key.
ALTER TABLE "OutingGuest" ALTER COLUMN "outingId" DROP NOT NULL,
  ADD COLUMN "clientKey" TEXT,
  ADD COLUMN "place" JSONB;
CREATE UNIQUE INDEX "OutingGuest_invitedById_clientKey_name_key" ON "OutingGuest"("invitedById", "clientKey", "name");
