CREATE TABLE "NotThem" (
    "visitId" TEXT NOT NULL,
    "personId" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "NotThem_pkey" PRIMARY KEY ("visitId", "personId", "name")
);
CREATE INDEX "NotThem_personId_idx" ON "NotThem"("personId");
ALTER TABLE "NotThem" ADD CONSTRAINT "NotThem_visitId_fkey" FOREIGN KEY ("visitId") REFERENCES "VisitEntry"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "NotThem" ADD CONSTRAINT "NotThem_personId_fkey" FOREIGN KEY ("personId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;
