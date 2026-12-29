-- The order of a person's ranking, kept whole so a new phone gets it back.
ALTER TABLE "User" ADD COLUMN "rankings" JSONB;
