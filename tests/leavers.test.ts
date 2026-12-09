// A character missing from a roster upload is kept for 30 days, hidden from
// the guild's lists, and is whole again if it comes back. Runs against a
// scratch database.
// Run with: npm run test:site
import assert from 'node:assert/strict'
import { execSync } from 'node:child_process'
import { mkdtempSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { before, test } from 'node:test'

import type * as Db from '../src/db'
import type * as Characters from '../src/server/characters.server'
import type * as Ingest from '../src/server/ingest.server'

process.env.DATABASE_URL = `file:${join(mkdtempSync(join(tmpdir(), 'guildhall-')), 'test.db')}`
delete process.env.DISCORD_WEBHOOK_URL

let prisma: typeof Db.prisma
let characters: typeof Characters
let ingest: typeof Ingest.ingest

const DAY = 24 * 60 * 60
// Recent, so the uploads are not "dated in the future" and events can be ahead.
const T0 = Math.floor(Date.now() / 1000) - 40 * DAY
const guild = { name: 'Test Guild', realm: 'Testrealm', faction: 'Horde' }
const upload = (at: number, ...names: Array<string>) =>
  ingest(
    {
      guild,
      bank: {},
      roster: {
        capturedAt: at,
        capturedBy: 'Officer',
        members: names.map((name) => ({
          name,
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
const ana = { id: '111', name: 'Ana' }
const named = (name: string) =>
  prisma.character.findUnique({
    where: { name },
    include: { professions: true, slots: true, offers: true },
  })

before(async () => {
  execSync('npx prisma migrate deploy', { stdio: 'ignore' })
  ;({ prisma } = await import('../src/db'))
  characters = await import('../src/server/characters.server')
  ;({ ingest } = await import('../src/server/ingest.server'))
})

test('a character missing from the roster is kept, marked, and out of the guild', async () => {
  await upload(T0, 'Hamuul', 'Jaina', 'Cairne')
  const jaina = (await named('Jaina'))!
  await characters.claim(ana, jaina.id)
  await prisma.profession.create({
    data: {
      characterId: jaina.id,
      name: 'Tailoring',
      skill: 140,
      maxSkill: 150,
      scannedAt: new Date(),
    },
  })
  // A place in a raid to come, and one in a raid already past.
  const event = (startsAt: Date) =>
    prisma.event.create({
      data: {
        title: 'Raid',
        startsAt,
        slots: {
          create: { position: 0, characterId: jaina.id, role: 'damage' },
        },
        signups: {
          create: {
            memberId: ana.id,
            reply: 'going',
            offers: {
              create: { position: 0, characterId: jaina.id, role: 'damage' },
            },
          },
        },
      },
    })
  const ahead = await event(new Date(Date.now() + DAY * 1000))
  const past = await event(new Date(Date.now() - DAY * 1000))

  const result = await upload(T0 + DAY, 'Hamuul', 'Cairne')
  assert.deepEqual(result.left, ['Jaina'])
  assert.equal(result.members, 2, 'not counted as a member')
  const kept = (await named('Jaina'))!
  assert.equal(kept.leftAt?.getTime(), (T0 + DAY) * 1000)
  assert.equal(kept.memberId, ana.id, 'the claim is kept')
  assert.equal(kept.professions.length, 1, 'and so are the professions')
  assert.deepEqual(
    kept.slots.map((s) => s.eventId),
    [past.id],
    'the place in the raid to come opens up; the past one stays',
  )
  assert.deepEqual(
    kept.offers.length,
    1,
    'the offer for the raid to come is withdrawn; the past one stays',
  )
  assert.equal(
    await prisma.rosterSlot.count({ where: { eventId: ahead.id } }),
    0,
  )

  // Still gone at the next upload: not announced as leaving twice.
  assert.deepEqual((await upload(T0 + 2 * DAY, 'Hamuul', 'Cairne')).left, [])
})

test('a kept character cannot be claimed or suggested, but its owner still has it', async () => {
  await upload(T0 + 3 * DAY, 'Hamuul')
  const cairne = (await named('Cairne'))!
  await assert.rejects(
    characters.claim({ id: '222', name: 'Bo' }, cairne.id),
    /has left the guild/,
  )
  assert.deepEqual(await characters.suggestNames('', { unclaimed: true }), [
    'Hamuul',
  ])
  assert.deepEqual(
    (await characters.charactersOf(ana.id)).map((c) => [
      c.name,
      c.leftAt !== null,
    ]),
    [['Jaina', true]],
  )
})

test('coming back within 30 days restores it; staying away longer forgets it', async () => {
  const back = await upload(T0 + 20 * DAY, 'Hamuul', 'Jaina')
  assert.deepEqual(back.joined, ['Jaina'], 'announced as joining again')
  const jaina = (await named('Jaina'))!
  assert.equal(jaina.leftAt, null)
  assert.equal(jaina.memberId, ana.id)
  assert.equal(jaina.professions[0].skill, 140)
  // Cairne left at T0 + 3 days: still kept on day 20, gone after day 33.
  assert.ok(await named('Cairne'))
  await upload(T0 + 34 * DAY, 'Hamuul', 'Jaina')
  assert.equal(await named('Cairne'), null)
  assert.equal(await prisma.character.count(), 2)
})
