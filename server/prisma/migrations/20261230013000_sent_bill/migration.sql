-- The last bill each person's app sent, so an older app sending it again doesn't undo a friend's newer one.
ALTER TABLE "OutingMember" ADD COLUMN "sentBill" JSONB;
