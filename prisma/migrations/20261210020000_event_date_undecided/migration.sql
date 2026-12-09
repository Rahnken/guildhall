-- An event can have no date yet: "startsAt" may be null. SQLite cannot drop
-- NOT NULL from a column, so the table is rebuilt with every row kept.
-- RedefineTables
PRAGMA defer_foreign_keys=ON;
PRAGMA foreign_keys=OFF;
CREATE TABLE "new_Event" (
    "id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
    "title" TEXT NOT NULL,
    "description" TEXT NOT NULL DEFAULT '',
    "startsAt" DATETIME,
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
    "rosterTold" TEXT NOT NULL DEFAULT '',
    "rosterChangedAt" DATETIME,
    "previousId" INTEGER,
    "postInDiscord" BOOLEAN NOT NULL DEFAULT false,
    "postChannelId" TEXT NOT NULL DEFAULT '',
    "discordChannelId" TEXT NOT NULL DEFAULT '',
    "discordMessageId" TEXT NOT NULL DEFAULT '',
    "postClosedAt" DATETIME,
    "reminderSentAt" DATETIME,
    "attendanceAt" DATETIME,
    "attendanceBy" TEXT NOT NULL DEFAULT ''
);
INSERT INTO "new_Event" ("attendanceAt", "attendanceBy", "cancelled", "createdAt", "createdBy", "damage", "description", "discordChannelId", "discordMessageId", "healers", "id", "minLevel", "postChannelId", "postClosedAt", "postInDiscord", "previousId", "reminderSentAt", "repeats", "rosterChangedAt", "rosterPublishedAt", "rosterTold", "startsAt", "tanks", "timeZone", "title") SELECT "attendanceAt", "attendanceBy", "cancelled", "createdAt", "createdBy", "damage", "description", "discordChannelId", "discordMessageId", "healers", "id", "minLevel", "postChannelId", "postClosedAt", "postInDiscord", "previousId", "reminderSentAt", "repeats", "rosterChangedAt", "rosterPublishedAt", "rosterTold", "startsAt", "tanks", "timeZone", "title" FROM "Event";
DROP TABLE "Event";
ALTER TABLE "new_Event" RENAME TO "Event";
CREATE INDEX "Event_startsAt_idx" ON "Event"("startsAt");
PRAGMA foreign_keys=ON;
PRAGMA defer_foreign_keys=OFF;
