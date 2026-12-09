// An event with no date yet, there to see who is interested: it stays
// listed, takes replies, gets no reminder, and tells those interested once
// it has a date (src/server/events.server.ts, raids.server.ts).
// Runs against a scratch database, with Discord stood in for.
// Run with: npm run test:site
import assert from 'node:assert/strict'
import { execSync } from 'node:child_process'
import { mkdtempSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { before, test } from 'node:test'

import type * as Db from '../src/db'
import type * as Events from '../src/server/events.server'
import type * as Raids from '../src/server/raids.server'

process.env.DATABASE_URL = `file:${join(mkdtempSync(join(tmpdir(), 'guildhall-')), 'test.db')}`
process.env.DISCORD_BOT_TOKEN = 'test-token'
process.env.PUBLIC_URL = 'https://guild.example'
delete process.env.DISCORD_WEBHOOK_URL

let prisma: typeof Db.prisma
let events: typeof Events
let raids: typeof Raids

/** Every call the bot made to Discord. */
const calls: Array<{ method: string; path: string; body: any }> = []
globalThis.fetch = (url: unknown, init?: RequestInit) => {
  calls.push({
    method: init?.method ?? 'GET',
    path: String(url).replace(/^.*\/api\/v\d+/, ''),
    body: JSON.parse(String(init?.body ?? '{}')),
  })
  return Promise.resolve(
    new Response(JSON.stringify({ id: '900' }), { status: 200 }),
  )
}

const HOUR = 60 * 60 * 1000
const ana = { id: '111', name: 'Ana' }
const bo = { id: '222', name: 'Bo' }
let idea = 0
let dated = 0

before(async () => {
  execSync('npx prisma migrate deploy', { stdio: 'ignore' })
  ;({ prisma } = await import('../src/db'))
  events = await import('../src/server/events.server')
  raids = await import('../src/server/raids.server')
  await prisma.raidSettings.create({
    data: { id: 1, channelId: '777000000000000000', reminderMinutes: 60 },
  })
  idea = (
    await prisma.event.create({
      data: { title: 'Old world tour', startsAt: null, postInDiscord: true },
    })
  ).id
  dated = (
    await prisma.event.create({
      data: {
        title: 'Questing night',
        startsAt: new Date(Date.now() + 48 * HOUR),
      },
    })
  ).id
})

test('an event with no date is listed after the dated ones, however old', async () => {
  await prisma.event.update({
    where: { id: idea },
    data: { createdAt: new Date(Date.now() - 90 * 24 * HOUR) },
  })
  const listed = await events.listedEvents()
  assert.deepEqual(
    listed.map((e) => e.id),
    [dated, idea],
  )
})

test('it takes replies, and its post says the date is to be decided', async () => {
  await raids.answerEvent(ana, {
    eventId: idea,
    reply: 'going',
    note: '',
    offers: [],
  })
  await raids.answerEvent(bo, {
    eventId: idea,
    reply: 'out',
    note: '',
    offers: [],
  })
  await raids.syncRaidPost(idea)
  const post = calls.filter((c) => c.path.includes('/messages')).at(-1)
  assert.match(post?.body.embeds[0].description, /Date to be decided/)
  assert.doesNotMatch(post?.body.embeds[0].description, /<t:/)
  // The buttons are still there to press.
  assert.ok(post?.body.components.length > 0)
})

test('the regular look sends it no reminder and does not close it', async () => {
  calls.length = 0
  await raids.raidTick(new Date(Date.now() + 5 * 60_000))
  const after = await prisma.event.findUniqueOrThrow({ where: { id: idea } })
  assert.equal(after.reminderSentAt, null)
  assert.equal(after.postClosedAt, null)
  assert.equal(
    calls.filter((c) => /starts/.test(c.body.content ?? '')).length,
    0,
  )
})

test('given a date, those going or maybe are told, and nobody else', async () => {
  const startsAt = new Date(Date.now() + 72 * HOUR)
  await prisma.event.update({ where: { id: idea }, data: { startsAt } })
  calls.length = 0
  await raids.announceDate(idea)
  const at = Math.floor(startsAt.getTime() / 1000)
  const edit = calls.find((c) => c.method === 'PATCH')
  assert.match(edit?.body.embeds[0].description, new RegExp(`<t:${at}:F>`))
  const told = calls.find((c) => /has a date/.test(c.body.content ?? ''))
  assert.match(told?.body.content, new RegExp(`<t:${at}:F>`))
  assert.deepEqual(told?.body.allowed_mentions.users, [ana.id])
  assert.doesNotMatch(told.body.content, new RegExp(bo.id))
})
