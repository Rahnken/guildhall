-- AlterTable
ALTER TABLE "Event" ADD COLUMN "previousId" INTEGER;
ALTER TABLE "Event" ADD COLUMN "rosterPublishedAt" DATETIME;

-- CreateTable
CREATE TABLE "RosterSlot" (
    "id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
    "eventId" INTEGER NOT NULL,
    "position" INTEGER NOT NULL,
    "characterId" INTEGER,
    "guestName" TEXT NOT NULL DEFAULT '',
    "role" TEXT NOT NULL,
    CONSTRAINT "RosterSlot_eventId_fkey" FOREIGN KEY ("eventId") REFERENCES "Event" ("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "RosterSlot_characterId_fkey" FOREIGN KEY ("characterId") REFERENCES "Character" ("id") ON DELETE CASCADE ON UPDATE CASCADE
);

-- CreateIndex
CREATE INDEX "RosterSlot_characterId_idx" ON "RosterSlot"("characterId");

-- CreateIndex
CREATE UNIQUE INDEX "RosterSlot_eventId_position_key" ON "RosterSlot"("eventId", "position");

