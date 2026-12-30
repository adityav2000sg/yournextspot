-- Chats: answers, edits, reactions, how far a message has got, and a switch for read.
ALTER TABLE "User" ADD COLUMN "chatReceipts" BOOLEAN NOT NULL DEFAULT true;
ALTER TABLE "ChatSeat" ADD COLUMN "gotAt" TIMESTAMP(3);
ALTER TABLE "ChatMessage" ADD COLUMN "replyTo" TEXT, ADD COLUMN "editedAt" TIMESTAMP(3);
CREATE TABLE "ChatReaction" (
    "messageId" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "kind" TEXT NOT NULL,
    "at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "ChatReaction_pkey" PRIMARY KEY ("messageId", "userId")
);
CREATE INDEX "ChatReaction_userId_idx" ON "ChatReaction"("userId");
ALTER TABLE "ChatReaction" ADD CONSTRAINT "ChatReaction_messageId_fkey" FOREIGN KEY ("messageId") REFERENCES "ChatMessage"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "ChatReaction" ADD CONSTRAINT "ChatReaction_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;
