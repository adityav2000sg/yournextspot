-- Articles read per city, so a feed shared by several cities is read for each of them. Additive: a new table.
CREATE TABLE "BuzzRead" (
    "city" TEXT NOT NULL,
    "url" TEXT NOT NULL,
    "readAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "BuzzRead_pkey" PRIMARY KEY ("city","url")
);
