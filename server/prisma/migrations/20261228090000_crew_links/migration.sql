CREATE TABLE "CrewLink" (
    "token" TEXT NOT NULL,
    "crewId" TEXT NOT NULL,
    "invitedById" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "CrewLink_pkey" PRIMARY KEY ("token")
);

CREATE UNIQUE INDEX "CrewLink_crewId_invitedById_key" ON "CrewLink"("crewId", "invitedById");

ALTER TABLE "CrewLink" ADD CONSTRAINT "CrewLink_crewId_fkey" FOREIGN KEY ("crewId") REFERENCES "Crew"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "CrewLink" ADD CONSTRAINT "CrewLink_invitedById_fkey" FOREIGN KEY ("invitedById") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;
