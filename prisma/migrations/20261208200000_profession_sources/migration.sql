-- AlterTable
ALTER TABLE "Guild" ADD COLUMN "professionsAt" DATETIME;
ALTER TABLE "Guild" ADD COLUMN "professionsBy" TEXT NOT NULL DEFAULT '';

-- AlterTable
ALTER TABLE "Profession" ADD COLUMN "recipesSource" TEXT NOT NULL DEFAULT '';
ALTER TABLE "Profession" ADD COLUMN "recipesAt" DATETIME;

-- Recipe lists saved before this came from the character's own addon file.
UPDATE "Profession"
SET "recipesSource" = 'own', "recipesAt" = "scannedAt"
WHERE "id" IN (SELECT "professionId" FROM "KnownRecipe");
