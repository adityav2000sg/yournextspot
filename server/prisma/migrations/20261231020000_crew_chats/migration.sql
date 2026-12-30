-- Crew chats, asking where to go, and trips in a chat (routes/chats.ts).
-- AlterTable
ALTER TABLE "ChatMessage" ADD COLUMN     "tripId" TEXT,
ADD COLUMN     "voteId" TEXT;

-- AlterTable
ALTER TABLE "ChatRoom" ADD COLUMN     "crewId" TEXT;

-- AlterTable
ALTER TABLE "ChatSeat" ADD COLUMN     "joinedAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
ADD COLUMN     "muted" BOOLEAN NOT NULL DEFAULT false;

-- AlterTable
ALTER TABLE "ContentReport" ADD COLUMN     "crewId" TEXT;

-- CreateTable
CREATE TABLE "CrewOut" (
    "crewId" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "CrewOut_pkey" PRIMARY KEY ("crewId","userId")
);

-- CreateTable
CREATE TABLE "ChatVote" (
    "id" TEXT NOT NULL,
    "roomId" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "day" TEXT,
    "time" TEXT,
    "options" JSONB NOT NULL,
    "winner" TEXT,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "ChatVote_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "ChatBallot" (
    "voteId" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "placeKey" TEXT NOT NULL,
    "at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "ChatBallot_pkey" PRIMARY KEY ("voteId","userId")
);

-- CreateTable
CREATE TABLE "ChatTrip" (
    "id" TEXT NOT NULL,
    "roomId" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "tripId" TEXT NOT NULL,
    "trip" JSONB NOT NULL,
    "off" BOOLEAN NOT NULL DEFAULT false,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "ChatTrip_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "ChatTripStop" (
    "cardId" TEXT NOT NULL,
    "placeKey" TEXT NOT NULL,
    "place" JSONB NOT NULL,
    "day" TEXT,
    "userId" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "ChatTripStop_pkey" PRIMARY KEY ("cardId","placeKey")
);

-- CreateIndex
CREATE INDEX "CrewOut_userId_idx" ON "CrewOut"("userId");

-- CreateIndex
CREATE INDEX "ChatVote_roomId_idx" ON "ChatVote"("roomId");

-- CreateIndex
CREATE INDEX "ChatVote_userId_idx" ON "ChatVote"("userId");

-- CreateIndex
CREATE INDEX "ChatBallot_userId_idx" ON "ChatBallot"("userId");

-- CreateIndex
CREATE INDEX "ChatTrip_userId_tripId_idx" ON "ChatTrip"("userId", "tripId");

-- CreateIndex
CREATE UNIQUE INDEX "ChatTrip_roomId_userId_tripId_key" ON "ChatTrip"("roomId", "userId", "tripId");

-- CreateIndex
CREATE INDEX "ChatTripStop_userId_idx" ON "ChatTripStop"("userId");

-- CreateIndex
CREATE UNIQUE INDEX "ChatRoom_crewId_key" ON "ChatRoom"("crewId");

-- AddForeignKey
ALTER TABLE "CrewOut" ADD CONSTRAINT "CrewOut_crewId_fkey" FOREIGN KEY ("crewId") REFERENCES "Crew"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "CrewOut" ADD CONSTRAINT "CrewOut_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ChatRoom" ADD CONSTRAINT "ChatRoom_crewId_fkey" FOREIGN KEY ("crewId") REFERENCES "Crew"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ChatMessage" ADD CONSTRAINT "ChatMessage_voteId_fkey" FOREIGN KEY ("voteId") REFERENCES "ChatVote"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ChatMessage" ADD CONSTRAINT "ChatMessage_tripId_fkey" FOREIGN KEY ("tripId") REFERENCES "ChatTrip"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ChatVote" ADD CONSTRAINT "ChatVote_roomId_fkey" FOREIGN KEY ("roomId") REFERENCES "ChatRoom"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ChatVote" ADD CONSTRAINT "ChatVote_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ChatBallot" ADD CONSTRAINT "ChatBallot_voteId_fkey" FOREIGN KEY ("voteId") REFERENCES "ChatVote"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ChatBallot" ADD CONSTRAINT "ChatBallot_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ChatTrip" ADD CONSTRAINT "ChatTrip_roomId_fkey" FOREIGN KEY ("roomId") REFERENCES "ChatRoom"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ChatTrip" ADD CONSTRAINT "ChatTrip_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ChatTripStop" ADD CONSTRAINT "ChatTripStop_cardId_fkey" FOREIGN KEY ("cardId") REFERENCES "ChatTrip"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ChatTripStop" ADD CONSTRAINT "ChatTripStop_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;

