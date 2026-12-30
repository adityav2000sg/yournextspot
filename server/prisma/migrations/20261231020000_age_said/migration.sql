-- That somebody is 16 or over: when they said so as they signed in, and how ("said" or "apple"). Never an age or a birthday.
ALTER TABLE "User" ADD COLUMN "ageAt" TIMESTAMP(3);
ALTER TABLE "User" ADD COLUMN "ageHow" TEXT;
