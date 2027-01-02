-- Every change made on the switches page (lib/switches.ts). The newest row for a name is its setting now.
CREATE TABLE "SwitchChange" (
    "id" SERIAL NOT NULL,
    "name" TEXT NOT NULL,
    "value" JSONB,
    "was" JSONB,
    "by" TEXT NOT NULL,
    "at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "SwitchChange_pkey" PRIMARY KEY ("id")
);
CREATE INDEX "SwitchChange_name_id_idx" ON "SwitchChange"("name", "id");
