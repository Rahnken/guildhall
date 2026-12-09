-- What each picked player was last told in Discord about a published
-- roster, and when the roster last changed since.
ALTER TABLE "Event" ADD COLUMN "rosterTold" TEXT NOT NULL DEFAULT '';
ALTER TABLE "Event" ADD COLUMN "rosterChangedAt" DATETIME;
