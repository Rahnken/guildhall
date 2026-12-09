// Telling picked players about a roster in Discord
// (src/server/raids.server.ts), with Discord stood in for. Runs against a
// scratch database.
// Run with: npm run test:site
import assert from 'node:assert/strict'
import { execSync } from 'node:child_process'
import { mkdtempSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { before, test } from 'node:test'

import type * as Db from '../src/db'
import type * as Raids from '../src/server/raids.server'

process.env.DATABASE_URL = `file:${join(mkdtempSync(join(tmpdir(), 'guildhall-')), 'test.db')}`
process.env.DISCORD_BOT_TOKEN = 'test-token'
process.env.PUBLIC_URL = 'https://guild.example'
delete process.env.DISCORD_WEBHOOK_URL

let prisma: typeof Db.prisma
let raids: typeof Raids

/** Every new message the bot sent, oldest first. */
const sent: Array<{ content: string; users: Array<string> }> = []
globalThis.fetch = (async (_url: unknown, init?: RequestInit) => {
  const body = JSON.parse(String(init?.body ?? '{}')) as {
    content?: string
    allowed_mentions?: { users?: Array<string> }
  }
  if (init?.method === 'POST' && body.content)
    sent.push({
      content: body.content,
      users: body.allowed_mentions?.users ?? [],
    })
  return new Response(JSON.stringify({ id: '900' }), { status: 200 })
}) as typeof fetch

const HOUR = 60 * 60 * 1000
let eventId = 0
const ids: Record<string, number> = {}
const put = async (...places: Array<[number, string, string]>) => {
  await prisma.rosterSlot.deleteMany({ where: { eventId } })
  await prisma.rosterSlot.createMany({
    data: places.map(([position, name, role]) => ({
      eventId,
      position,
      role,
      characterId: ids[name],
    })),
  })
}
const stored = async () =>
  prisma.event.findUniqueOrThrow({ where: { id: eventId } })

before(async () => {
  execSync('npx prisma migrate deploy', { stdio: 'ignore' })
  ;({ prisma } = await import('../src/db'))
  raids = await import('../src/server/raids.server')
  for (const [name, id] of [
    ['Cairne', '111'],
    ['Hamuul', '222'],
    ['Thrall', '333'],
  ]) {
    await prisma.member.create({ data: { id, name: `Player ${id}` } })
    ids[name] = (
      await prisma.character.create({ data: { name, memberId: id, level: 60 } })
    ).id
  }
  eventId = (
    await prisma.event.create({
      data: {
        title: 'Barrow Deeps',
        startsAt: new Date(Date.now() + 48 * HOUR),
        tanks: 1,
        healers: 1,
        damage: 3,
        rosterPublishedAt: new Date(),
        discordChannelId: '500',
        discordMessageId: '600',
      },
    })
  ).id
})

test('publishing tells each picked player their place, and remembers it', async () => {
  await put([0, 'Cairne', 'tank'], [1, 'Hamuul', 'healer'])
  await raids.announceRoster(eventId)
  assert.equal(sent.length, 1)
  assert.match(sent[0].content, /roster for Barrow Deeps is out/)
  assert.match(sent[0].content, /<@111> · \*\*Cairne\*\*, tank, group 1/)
  assert.match(sent[0].content, /<@222> · \*\*Hamuul\*\*, healer, group 1/)
  assert.deepEqual(sent[0].users, ['111', '222'])
  assert.match((await stored()).rosterTold, /Cairne/)
})

test('a changed roster waits until it has been left alone, then tells only those it touches', async () => {
  sent.length = 0
  const changedAt = new Date(Date.now() - 60_000)
  await put([0, 'Cairne', 'tank'], [1, 'Thrall', 'healer'])
  await prisma.event.update({
    where: { id: eventId },
    data: { rosterChangedAt: changedAt },
  })
  // One minute is too soon.
  await raids.raidTick(new Date())
  assert.equal(sent.length, 0)

  await raids.raidTick(new Date(Date.now() + 5 * 60_000))
  assert.equal(sent.length, 1)
  assert.match(sent[0].content, /Roster change for Barrow Deeps/)
  assert.match(
    sent[0].content,
    /<@333> · \*\*Thrall\*\*, healer, group 1: you are in/,
  )
  assert.match(
    sent[0].content,
    /<@222> · \*\*Hamuul\*\*: off the roster for now/,
  )
  assert.doesNotMatch(sent[0].content, /Cairne/)
  assert.deepEqual(sent[0].users, ['333', '222'])
  assert.equal((await stored()).rosterChangedAt, null)

  // Nothing new: nothing more is said.
  await raids.raidTick(new Date(Date.now() + 20 * 60_000))
  assert.equal(sent.length, 1)
})

test('a change undone before anyone was told is never mentioned', async () => {
  sent.length = 0
  await put([0, 'Cairne', 'tank'])
  await put([0, 'Cairne', 'tank'], [1, 'Thrall', 'healer'])
  await prisma.event.update({
    where: { id: eventId },
    data: { rosterChangedAt: new Date(Date.now() - 10 * 60_000) },
  })
  await raids.raidTick(new Date(Date.now() + 40 * 60_000))
  assert.equal(sent.length, 0)
  assert.equal((await stored()).rosterChangedAt, null)
})

test('someone who drops out themselves is not told they are off', async () => {
  sent.length = 0
  await raids.withdrawAnswer({ id: '333', name: 'Player 333' }, eventId)
  // Officers hear of it at once; the player gets no "off the roster" line.
  assert.ok(sent.every((m) => !m.content.includes('off the roster')))
  assert.doesNotMatch((await stored()).rosterTold, /Thrall/)
})
