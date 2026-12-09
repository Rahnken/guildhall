-- The Discord channels events can be posted in, picked from a list.
CREATE TABLE "SignupChannel" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "name" TEXT NOT NULL DEFAULT ''
);
-- The channel for events that are not raids; raids keep "channelId".
ALTER TABLE "RaidSettings" ADD COLUMN "eventChannelId" TEXT NOT NULL DEFAULT '';
-- The raids channel already set becomes the first on the list.
INSERT INTO "SignupChannel" ("id", "name")
SELECT "channelId", '' FROM "RaidSettings" WHERE "channelId" <> '';
