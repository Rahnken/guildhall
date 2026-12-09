-- A character missing from the roster is kept for a while, marked with when
-- it was first missed, so a claim and its recipes survive a short absence.
ALTER TABLE "Character" ADD COLUMN "leftAt" DATETIME;
