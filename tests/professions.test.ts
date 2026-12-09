// How professions reach the site from an upload: the game's guild profession
// list, recipe lists heard from other addons, and a character's own file,
// and which of them wins. Runs against a scratch database.
// Run with: npm run test:site
import assert from 'node:assert/strict'
import { execSync } from 'node:child_process'
import { mkdtempSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { before, test } from 'node:test'

import { snapshotsFromSavedVariables } from '../src/lib/snapshot'
import type * as Db from '../src/db'
import type * as Crafting from '../src/server/crafting.server'
import type * as Ingest from '../src/server/ingest.server'

process.env.DATABASE_URL = `file:${join(mkdtempSync(join(tmpdir(), 'guildhall-')), 'test.db')}`
delete process.env.DISCORD_WEBHOOK_URL

// Loaded after the database is made: they connect when first imported.
let ingest: typeof Ingest.ingest
let storeCrafting: typeof Crafting.storeCrafting
let prisma: typeof Db.prisma

// Two Alchemy recipes and a Tailoring one from src/data/recipes.json.
const FORCE = 1245250
const ARCANE = 1245246
const LINEN_BAG = 3755

const T0 = 1_765_000_000
const guild = { name: 'Test Guild', realm: 'Testrealm', faction: 'Horde' }
const member = (name: string) => ({
  name,
  rank: 'Member',
  rankIndex: 3,
  level: 30,
  classToken: 'MAGE',
  zone: '',
  note: '',
  online: false,
  lastOnlineHours: 1,
})
const roster = (at: number, ...names: Array<string>) => ({
  capturedAt: at,
  capturedBy: 'Officer',
  members: names.map(member),
})

const professionsOf = async (name: string) =>
  Object.fromEntries(
    (
      await prisma.profession.findMany({
        where: { character: { name } },
        include: { recipes: true },
      })
    ).map((p) => [
      p.name,
      {
        skill: p.skill,
        source: p.recipesSource,
        recipes: p.recipes.map((r) => r.spellId).sort((a, b) => a - b),
      },
    ]),
  )

before(async () => {
  execSync('npx prisma migrate deploy', { stdio: 'ignore' })
  ;({ ingest } = await import('../src/server/ingest.server'))
  ;({ storeCrafting } = await import('../src/server/crafting.server'))
  ;({ prisma } = await import('../src/db'))
})

test('the addon file is read into the guild list and the heard lists', () => {
  const [snapshot] = snapshotsFromSavedVariables(`
MankriksFluffersDB = {
  ["guilds"] = {
    ["Test Guild - Testrealm"] = {
      ["name"] = "Test Guild", ["realm"] = "Testrealm",
      ["professions"] = {
        ["at"] = ${T0}, ["by"] = "Rahn Ken",
        ["listed"] = { "Alchemy", "Jewelcrafting" },
        ["members"] = {
          { ["name"] = "Hamuul", ["profession"] = "Alchemy", ["skill"] = 60 },
          { ["name"] = "Hamuul", ["profession"] = "Jewelcrafting", ["skill"] = 5 },
        },
      },
      ["heard"] = {
        ["Hamuul"] = {
          ["Alchemy"] = { ["from"] = "oneforall", ["at"] = ${T0 + 5}, ["recipes"] = { ${ARCANE}, ${FORCE} } },
          ["Cooking"] = { ["from"] = "someone else", ["at"] = ${T0 + 5}, ["recipes"] = { 1 } },
          ["Tailoring"] = { ["from"] = "guildhall", ["at"] = ${T0 + 6}, ["heard"] = ${T0 + 9}, ["skill"] = 140, ["max"] = 150, ["recipes"] = { ${LINEN_BAG} }, ["items"] = { 4238 }, ["sum"] = 7 },
        },
      },
    },
  },
}`)
  assert.deepEqual(snapshot.professions, {
    capturedAt: T0,
    capturedBy: 'Rahn Ken',
    listed: ['Alchemy'],
    members: [{ name: 'Hamuul', profession: 'Alchemy', skill: 60 }],
  })
  assert.deepEqual(snapshot.heard, [
    {
      name: 'Hamuul',
      profession: 'Alchemy',
      heardAt: T0 + 5,
      from: 'oneforall',
      spellIds: [ARCANE, FORCE],
      itemIds: [],
      skill: 0,
      max: 0,
    },
    {
      name: 'Hamuul',
      profession: 'Tailoring',
      heardAt: T0 + 6,
      from: 'guildhall',
      spellIds: [LINEN_BAG],
      itemIds: [4238],
      skill: 140,
      max: 150,
    },
  ])
})

test('the guild list gives everyone a profession and a level', async () => {
  const result = await ingest(
    {
      guild,
      roster: roster(T0, 'Hamuul', 'Jaina', 'Cairne'),
      bank: {},
      professions: {
        capturedAt: T0,
        capturedBy: 'Officer',
        listed: ['Alchemy', 'Tailoring'],
        members: [
          { name: 'Hamuul', profession: 'Alchemy', skill: 60 },
          { name: 'Jaina', profession: 'Tailoring', skill: 140 },
          { name: 'Stranger', profession: 'Alchemy', skill: 300 },
        ],
      },
    },
    'test',
  )
  assert.equal(result.professionsUpdated, 2)
  assert.deepEqual(await professionsOf('Hamuul'), {
    Alchemy: { skill: 60, source: '', recipes: [] },
  })
  assert.equal(await prisma.profession.count(), 2, 'nobody outside the roster')
})

test('a heard list adds recipes, and only ones of that profession', async () => {
  const heard = (at: number, spellIds: Array<number>, name = 'Hamuul') => ({
    guild,
    bank: {},
    heard: [
      { name, profession: 'Alchemy', heardAt: at, from: 'oneforall', spellIds },
    ],
  })
  const result = await ingest(
    heard(T0 + 10, [FORCE, ARCANE, LINEN_BAG]),
    'test',
  )
  assert.equal(result.recipeListsHeard, 1)
  assert.deepEqual(await professionsOf('Hamuul'), {
    Alchemy: { skill: 60, source: 'oneforall', recipes: [ARCANE, FORCE] },
  })

  // The same list again, or an older one, changes nothing.
  assert.equal(
    (await ingest(heard(T0 + 10, [FORCE]), 'test')).recipeListsHeard,
    0,
  )
  // Someone with no level on record yet gets the profession from the list.
  await ingest(heard(T0 + 10, [FORCE], 'Cairne'), 'test')
  assert.deepEqual(await professionsOf('Cairne'), {
    Alchemy: { skill: 0, source: 'oneforall', recipes: [FORCE] },
  })
  // Nobody outside the guild.
  await ingest(heard(T0 + 10, [FORCE], 'Stranger'), 'test')
  assert.equal(await prisma.profession.count(), 3)
})

test('a newer guild list sets levels and drops what is gone', async () => {
  const result = await ingest(
    {
      guild,
      bank: {},
      professions: {
        capturedAt: T0 + 100,
        capturedBy: 'Officer',
        // Tailoring is not covered this time, so Jaina's stays.
        listed: ['Alchemy'],
        members: [{ name: 'Cairne', profession: 'Alchemy', skill: 75 }],
      },
    },
    'test',
  )
  assert.equal(result.professionsUpdated, 2)
  assert.deepEqual(await professionsOf('Hamuul'), {}, 'dropped Alchemy')
  assert.deepEqual(await professionsOf('Cairne'), {
    Alchemy: { skill: 75, source: 'oneforall', recipes: [FORCE] },
  })
  assert.deepEqual(Object.keys(await professionsOf('Jaina')), ['Tailoring'])

  // An older list than the one held is ignored.
  const older = await ingest(
    {
      guild,
      bank: {},
      professions: {
        capturedAt: T0 + 50,
        capturedBy: 'Officer',
        listed: ['Alchemy', 'Tailoring'],
        members: [],
      },
    },
    'test',
  )
  assert.equal(older.professionsUpdated, 0)
})

test('a guild list whose levels are all 1 names professions, not levels', async () => {
  // What the Forever client gives: level 1 for everyone, whatever it is.
  const result = await ingest(
    {
      guild,
      bank: {},
      professions: {
        capturedAt: T0 + 120,
        capturedBy: 'Officer',
        listed: ['Alchemy', 'Tailoring'],
        members: [
          { name: 'Cairne', profession: 'Alchemy', skill: 1 },
          { name: 'Jaina', profession: 'Tailoring', skill: 1 },
          { name: 'Hamuul', profession: 'Tailoring', skill: 1 },
        ],
      },
    },
    'test',
  )
  assert.equal(result.professionsUpdated, 1, 'only the new profession counts')
  assert.equal((await professionsOf('Cairne')).Alchemy.skill, 75, 'kept')
  assert.equal((await professionsOf('Jaina')).Tailoring.skill, 140, 'kept')
  assert.equal((await professionsOf('Hamuul')).Tailoring.skill, 0, 'not known')
})

test("a character's own file wins when it is newer, not when older", async () => {
  const own = (at: number, skill: number) => ({
    characters: [
      {
        name: 'Cairne',
        realm: 'Testrealm',
        professions: [
          {
            name: 'Alchemy',
            skill,
            max: 150,
            scannedAt: at,
            recipes: [{ name: 'Minor Arcane Elixir', id: `spell:${ARCANE}` }],
          },
        ],
      },
    ],
  })
  // Older than both the level (T0+100) and the heard list (T0+10): nothing.
  await storeCrafting(own(T0 + 5, 20), null)
  assert.deepEqual(await professionsOf('Cairne'), {
    Alchemy: { skill: 75, source: 'oneforall', recipes: [FORCE] },
  })
  // Newer than the heard list but older than the level: recipes only.
  await storeCrafting(own(T0 + 60, 70), null)
  assert.deepEqual(await professionsOf('Cairne'), {
    Alchemy: { skill: 75, source: 'own', recipes: [ARCANE] },
  })
  // Newer than everything: both.
  await storeCrafting(own(T0 + 200, 90), null)
  assert.deepEqual(await professionsOf('Cairne'), {
    Alchemy: { skill: 90, source: 'own', recipes: [ARCANE] },
  })
  // A list heard before the file was read does not replace it.
  await ingest(
    {
      guild,
      bank: {},
      heard: [
        {
          name: 'Cairne',
          profession: 'Alchemy',
          heardAt: T0 + 150,
          from: 'oneforall',
          spellIds: [FORCE],
        },
      ],
    },
    'test',
  )
  assert.deepEqual((await professionsOf('Cairne')).Alchemy.recipes, [ARCANE])
})

test("a guildmate's own copy of the addon gives a level and recipes", async () => {
  const told = (
    at: number,
    skill: number,
    spellIds: Array<number>,
    itemIds: Array<number> = [],
  ) => ({
    guild,
    bank: {},
    heard: [
      {
        name: 'Jaina',
        profession: 'Tailoring',
        heardAt: at,
        from: 'guildhall',
        skill,
        max: 225,
        spellIds,
        itemIds,
      },
    ],
  })
  // Jaina's Tailoring is 140 from the guild list at T0. Item 4238 is the
  // Linen Bag, as the game sometimes names a recipe.
  const result = await ingest(told(T0 + 300, 180, [], [4238]), 'test')
  assert.equal(result.recipeListsHeard, 1)
  assert.deepEqual(await professionsOf('Jaina'), {
    Tailoring: { skill: 180, source: 'guildhall', recipes: [LINEN_BAG] },
  })
  // Read before what is held: nothing changes.
  assert.equal(
    (await ingest(told(T0 + 250, 170, []), 'test')).recipeListsHeard,
    0,
  )
  // A newer level with no recipes read: the level moves, the list stays.
  await ingest(told(T0 + 400, 185, []), 'test')
  assert.deepEqual(await professionsOf('Jaina'), {
    Tailoring: { skill: 185, source: 'guildhall', recipes: [LINEN_BAG] },
  })
  // Her own file, uploaded later still, wins over what was heard.
  await storeCrafting(
    {
      characters: [
        {
          name: 'Jaina',
          realm: 'Testrealm',
          professions: [
            {
              name: 'Tailoring',
              skill: 190,
              max: 225,
              scannedAt: T0 + 500,
              recipes: [],
            },
          ],
        },
      ],
    },
    null,
  )
  assert.equal((await professionsOf('Jaina')).Tailoring.skill, 190)
  // OneForAll's list, heard after, still replaces the recipes but not the level.
  await ingest(
    {
      guild,
      bank: {},
      heard: [
        {
          name: 'Jaina',
          profession: 'Tailoring',
          heardAt: T0 + 600,
          from: 'oneforall',
          spellIds: [LINEN_BAG],
        },
      ],
    },
    'test',
  )
  assert.deepEqual(await professionsOf('Jaina'), {
    Tailoring: { skill: 190, source: 'oneforall', recipes: [LINEN_BAG] },
  })
})

test('the message of the day comes with the roster, and an older addon keeps it', async () => {
  const at = Math.floor(Date.now() / 1000) - 60
  await ingest(
    {
      guild,
      bank: {},
      roster: {
        ...roster(at, 'Hamuul', 'Jaina', 'Cairne'),
        motd: ' Raid Thursday. Bring flasks. ',
      },
    },
    'test',
  )
  assert.equal(
    (await prisma.guild.findUniqueOrThrow({ where: { id: 1 } })).motd,
    'Raid Thursday. Bring flasks.',
  )
  // A roster from an addon that does not send one leaves it alone.
  await ingest(
    { guild, bank: {}, roster: roster(at + 10, 'Hamuul', 'Jaina', 'Cairne') },
    'test',
  )
  assert.equal(
    (await prisma.guild.findUniqueOrThrow({ where: { id: 1 } })).motd,
    'Raid Thursday. Bring flasks.',
  )
  // An empty one clears it.
  await ingest(
    {
      guild,
      bank: {},
      roster: { ...roster(at + 20, 'Hamuul', 'Jaina', 'Cairne'), motd: '' },
    },
    'test',
  )
  assert.equal(
    (await prisma.guild.findUniqueOrThrow({ where: { id: 1 } })).motd,
    '',
  )
})
