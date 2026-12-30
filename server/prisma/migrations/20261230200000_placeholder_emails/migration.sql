-- Accounts without an email got a made-up one at a domain we don't own. ".invalid" can't be owned by anyone.
UPDATE "User" SET "email" = replace("email", '@users.yournextspot.app', '@users.chili.invalid') WHERE "email" LIKE '%@users.yournextspot.app';
-- Codes asked for one of those would have gone to that domain.
DELETE FROM "OtpCode" WHERE "email" LIKE '%yournextspot.app';
