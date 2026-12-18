// The guild is made to change its name in game. An upload under the new
// name is taken, and the site's name follows, when its roster is still
// mostly the members held; another guild's upload is refused as before.
// Runs against a scratch database.
// Run with: npm run test:site
import assert from 'node:assert/strict'
import { execSync } from 'node:child_process'
import { mkdtempSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { before, test } from 'node:test'

import type * as Db from '../src/db'
import type * as Ingest from '../src/server/ingest.server'

process.env.DATABASE_URL = `file:${join(mkdtempSync(join(tmpdir(), 'guildhall-')), 'test.db')}`
delete process.env.DISCORD_WEBHOOK_URL

let prisma: typeof Db.prisma
let ingest: typeof Ingest.ingest
let summarize: typeof Ingest.summarize

const DAY = 24 * 60 * 60
const T0 = Math.floor(Date.now() / 1000) - 40 * DAY
const upload = (
  name: string,
  at: number,
  members: Array<string>,
  realm = 'Testrealm',
) =>
  ingest(
    {
      guild: { name, realm, faction: 'Horde' },
      bank: {},
      roster: {
        capturedAt: at,
        capturedBy: 'Officer',
        members: members.map((member) => ({
          name: member,
          rank: 'Member',
          rankIndex: 3,
          level: 30,
          classToken: 'MAGE',
          zone: '',
          note: '',
          online: false,
          lastOnlineHours: 1,
        })),
      },
    },
    'test',
  )
const guildName = async () =>
  (await prisma.guild.findUnique({ where: { id: 1 } }))?.name
const siteName = async () =>
  (await prisma.siteSettings.findUnique({ where: { id: 1 } }))?.name

before(async () => {
  execSync('npx prisma migrate deploy', { stdio: 'ignore' })
  ;({ prisma } = await import('../src/db'))
  ;({ ingest, summarize } = await import('../src/server/ingest.server'))
  await upload('Old Name', T0, ['Hamuul', 'Jaina', 'Cairne', 'Rexxar'])
  await prisma.siteSettings.create({ data: { id: 1, name: 'Old Name' } })
})

test('another guild is still refused', async () => {
  await assert.rejects(
    upload('Alt Guild', T0 + DAY, ['Stranger', 'Other', 'Hamuul', 'Else']),
    /This site is for Old Name/,
    'one member in common is an alt, not a rename',
  )
  await assert.rejects(
    upload('New Name', T0 - DAY, ['Hamuul', 'Jaina', 'Cairne', 'Rexxar']),
    /This site is for Old Name/,
    'nor is an older roster a rename',
  )
  await assert.rejects(
    upload(
      'New Name',
      T0 + DAY,
      ['Hamuul', 'Jaina', 'Cairne', 'Rexxar'],
      'Elsewhere',
    ),
    /This site is for Old Name/,
    'the same members on another realm are another guild',
  )
  assert.equal(await guildName(), 'Old Name')
})

test('the same members under a new name are the guild renamed', async () => {
  const result = await upload('New Name', T0 + DAY, [
    'Hamuul',
    'Jaina',
    'Cairne',
    'Newcomer',
  ])
  assert.equal(result.renamedFrom, 'Old Name')
  assert.equal(result.roster, 'updated')
  assert.deepEqual(result.left, ['Rexxar'])
  assert.deepEqual(result.joined, ['Newcomer'])
  assert.match(
    summarize(result),
    /^guild renamed from Old Name, roster updated/,
  )
  assert.equal(await guildName(), 'New Name')
  assert.equal(await siteName(), 'New Name', 'the public name follows')

  // From then on the new name is the guild's, and the old one is not.
  const next = await upload('New Name', T0 + 2 * DAY, ['Hamuul', 'Jaina'])
  assert.equal(next.renamedFrom, undefined)
  await assert.rejects(
    upload('Old Name', T0 + 3 * DAY, ['Stranger']),
    /This site is for New Name/,
  )
})

test('a public name officers wrote themselves is left alone', async () => {
  await prisma.siteSettings.update({
    where: { id: 1 },
    data: { name: 'The Fine Folk' },
  })
  const result = await upload('Third Name', T0 + 4 * DAY, ['Hamuul', 'Jaina'])
  assert.equal(result.renamedFrom, 'New Name')
  assert.equal(await guildName(), 'Third Name')
  assert.equal(await siteName(), 'The Fine Folk')
})

test('a name set by hand ahead of the rename still takes uploads under the old one', async () => {
  // What saveGameName does on the Settings page.
  await prisma.guild.update({ where: { id: 1 }, data: { name: 'Chosen Name' } })
  const early = await upload('Third Name', T0 + 5 * DAY, ['Hamuul', 'Jaina'])
  assert.equal(early.roster, 'updated', 'the game has not changed yet')
  assert.equal(await guildName(), 'Third Name')
  const after = await upload('Chosen Name', T0 + 6 * DAY, ['Hamuul', 'Jaina'])
  assert.equal(after.renamedFrom, 'Third Name')
  assert.equal(await guildName(), 'Chosen Name')
})
