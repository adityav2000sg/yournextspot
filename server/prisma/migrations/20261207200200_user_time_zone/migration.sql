-- The IANA time zone the app last sent, for weekday maths ("Usually out"). Additive and nullable.
ALTER TABLE "User" ADD COLUMN "timeZone" TEXT;
