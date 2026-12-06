-- AlterTable
ALTER TABLE "RosterSlot" ADD COLUMN "attended" BOOLEAN;

-- CreateTable
CREATE TABLE "RaidSettings" (
    "id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT DEFAULT 1,
    "channelId" TEXT NOT NULL DEFAULT '',
    "reminderMinutes" INTEGER NOT NULL DEFAULT 60
);

-- RedefineTables
PRAGMA defer_foreign_keys=ON;
PRAGMA foreign_keys=OFF;
CREATE TABLE "new_Event" (
    "id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
    "title" TEXT NOT NULL,
    "description" TEXT NOT NULL DEFAULT '',
    "startsAt" DATETIME NOT NULL,
    "timeZone" TEXT NOT NULL DEFAULT 'UTC',
    "repeats" BOOLEAN NOT NULL DEFAULT false,
    "cancelled" BOOLEAN NOT NULL DEFAULT false,
    "createdBy" TEXT NOT NULL DEFAULT '',
    "createdAt" DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "tanks" INTEGER NOT NULL DEFAULT 0,
    "healers" INTEGER NOT NULL DEFAULT 0,
    "damage" INTEGER NOT NULL DEFAULT 0,
    "minLevel" INTEGER NOT NULL DEFAULT 0,
    "rosterPublishedAt" DATETIME,
    "previousId" INTEGER,
    "discordChannelId" TEXT NOT NULL DEFAULT '',
    "discordMessageId" TEXT NOT NULL DEFAULT '',
    "postClosedAt" DATETIME,
    "reminderSentAt" DATETIME,
    "attendanceAt" DATETIME,
    "attendanceBy" TEXT NOT NULL DEFAULT ''
);
INSERT INTO "new_Event" ("cancelled", "createdAt", "createdBy", "damage", "description", "healers", "id", "minLevel", "previousId", "repeats", "rosterPublishedAt", "startsAt", "tanks", "timeZone", "title") SELECT "cancelled", "createdAt", "createdBy", "damage", "description", "healers", "id", "minLevel", "previousId", "repeats", "rosterPublishedAt", "startsAt", "tanks", "timeZone", "title" FROM "Event";
DROP TABLE "Event";
ALTER TABLE "new_Event" RENAME TO "Event";
CREATE INDEX "Event_startsAt_idx" ON "Event"("startsAt");
PRAGMA foreign_keys=ON;
PRAGMA defer_foreign_keys=OFF;

