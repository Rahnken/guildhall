-- The guild's message of the day, from the roster upload, and when a
-- requester said a finished request reached them.
ALTER TABLE "Guild" ADD COLUMN "motd" TEXT NOT NULL DEFAULT '';
ALTER TABLE "CraftRequest" ADD COLUMN "receivedAt" DATETIME;
