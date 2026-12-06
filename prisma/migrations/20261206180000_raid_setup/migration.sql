-- CreateTable
CREATE TABLE "RaidTemplate" (
    "id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
    "name" TEXT NOT NULL,
    "tanks" INTEGER NOT NULL,
    "healers" INTEGER NOT NULL,
    "damage" INTEGER NOT NULL,
    "minLevel" INTEGER NOT NULL DEFAULT 0
);

-- CreateTable
CREATE TABLE "EventOffer" (
    "id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
    "signupId" INTEGER NOT NULL,
    "position" INTEGER NOT NULL,
    "characterId" INTEGER NOT NULL,
    "role" TEXT NOT NULL,
    CONSTRAINT "EventOffer_signupId_fkey" FOREIGN KEY ("signupId") REFERENCES "EventSignup" ("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "EventOffer_characterId_fkey" FOREIGN KEY ("characterId") REFERENCES "Character" ("id") ON DELETE CASCADE ON UPDATE CASCADE
);

-- Each reply so far named one character and one role: that is its first
-- offer. "Can't make it" replies offer nothing.
INSERT INTO "EventOffer" ("signupId", "position", "characterId", "role")
SELECT "id", 0, "characterId", "role" FROM "EventSignup" WHERE "reply" <> 'out';

-- Starter raid setups, for officers to change on the Settings page.
INSERT INTO "RaidTemplate" ("name", "tanks", "healers", "damage") VALUES
    ('5 players', 1, 1, 3),
    ('10 players', 2, 2, 6),
    ('20 players', 2, 5, 13),
    ('40 players', 4, 10, 26);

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
    "minLevel" INTEGER NOT NULL DEFAULT 0
);
INSERT INTO "new_Event" ("cancelled", "createdAt", "createdBy", "description", "id", "repeats", "startsAt", "timeZone", "title") SELECT "cancelled", "createdAt", "createdBy", "description", "id", "repeats", "startsAt", "timeZone", "title" FROM "Event";
DROP TABLE "Event";
ALTER TABLE "new_Event" RENAME TO "Event";
CREATE INDEX "Event_startsAt_idx" ON "Event"("startsAt");
CREATE TABLE "new_EventSignup" (
    "id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
    "eventId" INTEGER NOT NULL,
    "memberId" TEXT NOT NULL,
    "reply" TEXT NOT NULL,
    "note" TEXT NOT NULL DEFAULT '',
    "updatedAt" DATETIME NOT NULL,
    CONSTRAINT "EventSignup_eventId_fkey" FOREIGN KEY ("eventId") REFERENCES "Event" ("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "EventSignup_memberId_fkey" FOREIGN KEY ("memberId") REFERENCES "Member" ("id") ON DELETE CASCADE ON UPDATE CASCADE
);
INSERT INTO "new_EventSignup" ("eventId", "id", "memberId", "note", "reply", "updatedAt") SELECT "eventId", "id", "memberId", "note", "reply", "updatedAt" FROM "EventSignup";
DROP TABLE "EventSignup";
ALTER TABLE "new_EventSignup" RENAME TO "EventSignup";
CREATE UNIQUE INDEX "EventSignup_eventId_memberId_key" ON "EventSignup"("eventId", "memberId");
PRAGMA foreign_keys=ON;
PRAGMA defer_foreign_keys=OFF;

-- CreateIndex
CREATE INDEX "EventOffer_signupId_idx" ON "EventOffer"("signupId");

-- CreateIndex
CREATE INDEX "EventOffer_characterId_idx" ON "EventOffer"("characterId");
