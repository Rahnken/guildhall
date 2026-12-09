-- An event that is not a raid can have a post in Discord too, in a channel
-- of its own or the raids channel.
ALTER TABLE "Event" ADD COLUMN "postInDiscord" BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE "Event" ADD COLUMN "postChannelId" TEXT NOT NULL DEFAULT '';
