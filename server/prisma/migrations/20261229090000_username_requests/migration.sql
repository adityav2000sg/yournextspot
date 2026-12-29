-- "Ask for a change" on a set username: one person's ask, answered by Chili's editors.
CREATE TABLE "UsernameRequest" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "oldUsername" TEXT NOT NULL,
    "username" TEXT NOT NULL,
    "reason" TEXT,
    "status" TEXT NOT NULL DEFAULT 'open',
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "decidedAt" TIMESTAMP(3),

    CONSTRAINT "UsernameRequest_pkey" PRIMARY KEY ("id")
);
CREATE INDEX "UsernameRequest_status_createdAt_idx" ON "UsernameRequest"("status", "createdAt");
CREATE INDEX "UsernameRequest_oldUsername_idx" ON "UsernameRequest"("oldUsername");
-- One open ask each, even if two arrive at once.
CREATE UNIQUE INDEX "UsernameRequest_open_key" ON "UsernameRequest"("userId") WHERE "status" = 'open';
ALTER TABLE "UsernameRequest" ADD CONSTRAINT "UsernameRequest_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;
