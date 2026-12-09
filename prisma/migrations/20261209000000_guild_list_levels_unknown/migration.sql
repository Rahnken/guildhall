-- The game's guild profession list reports every level as 1, whatever it
-- really is, and uploads made before this was known stored that as a level.

-- Professions the list created: nothing else has given them a level (an
-- upload from a character's own file always sets a maximum), so the level is
-- not known.
UPDATE "Profession" SET "skill" = 0 WHERE "skill" = 1 AND "maxSkill" = 0;

-- Levels the list may have overwritten with 1 cannot be told from a real
-- level of 1, so they stay; dating them at the beginning lets the next upload
-- of the character's own file put the real level back.
UPDATE "Profession" SET "scannedAt" = '1970-01-01T00:00:00.000+00:00'
WHERE "skill" = 1 AND "maxSkill" > 0;
