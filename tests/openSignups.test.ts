// Replying to an event that is not a raid: one press in Discord, no
// character needed (src/server/raidButtons.server.ts, raids.server.ts).
// Runs against a scratch database, with Discord stood in for.
// Run with: npm run test:site
import assert from 'node:assert/strict'
import { execSync } from 'node:child_process'
import { mkdtempSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { before, test } from 'node:test'

import type * as Db from '../src/db'
import type * as Buttons from '../src/server/raidButtons.server'
import type * as Raids from '../src/server/raids.server'

process.env.DATABASE_URL = `file:${join(mkdtempSync(join(tmpdir(), 'guildhall-')), 'test.db')}`
process.env.DISCORD_BOT_TOKEN = 'test-token'
process.env.DISCORD_MEMBER_ROLE_IDS = 'role-member'
process.env.PUBLIC_URL = 'https://guild.example'
delete process.env.DISCORD_WEBHOOK_URL

let prisma: typeof Db.prisma
let buttons: typeof Buttons
let raids: typeof Raids

/** Every call the bot made to Discord. */
const calls: Array<{ method: string; path: string; body: any }> = []
globalThis.fetch = (url: unknown, init?: RequestInit) => {
  calls.push({
    method: init?.method ?? 'GET',
    path: String(url).replace(/^.*\/api\/v\d+/, ''),
    body: JSON.parse(String(init?.body ?? '{}')),
  })
  // Looking a channel up: 800… is a text channel, 801… a voice channel,
  // and anything else is one the bot cannot see.
  if ((init?.method ?? 'GET') === 'GET') {
    const id = String(url).split('/').pop() ?? ''
    const known: Record<string, object> = {
      '800000000000000000': { name: 'event-signups', type: 0 },
      '801000000000000000': { name: 'Raid voice', type: 2 },
    }
    return Promise.resolve(
      id in known
        ? new Response(JSON.stringify(known[id]), { status: 200 })
        : new Response('{"message": "Missing Access"}', { status: 403 }),
    )
  }
  return Promise.resolve(
    new Response(JSON.stringify({ id: '900' }), { status: 200 }),
  )
}

const press = (
  who: { id: string; name: string },
  custom_id: string,
  values?: Array<string>,
) =>
  buttons.pressRaidButton({
    member: {
      roles: ['role-member'],
      user: { id: who.id, username: who.name },
    },
    data: { custom_id, values },
  })
const ana = { id: '111', name: 'Ana' }
const bo = { id: '222', name: 'Bo' }
let plain = 0
let raid = 0
let cairne = 0
const reply = (eventId: number, memberId: string) =>
  prisma.eventSignup.findUnique({
    where: { eventId_memberId: { eventId, memberId } },
    include: { offers: true },
  })

before(async () => {
  execSync('npx prisma migrate deploy', { stdio: 'ignore' })
  ;({ prisma } = await import('../src/db'))
  buttons = await import('../src/server/raidButtons.server')
  raids = await import('../src/server/raids.server')
  const startsAt = new Date(Date.now() + 48 * 60 * 60 * 1000)
  plain = (
    await prisma.event.create({
      data: {
        title: 'Questing night',
        startsAt,
        postInDiscord: true,
        postChannelId: '777000000000000000',
      },
    })
  ).id
  raid = (
    await prisma.event.create({
      data: {
        title: 'Barrow Deeps',
        startsAt,
        tanks: 1,
        healers: 1,
        damage: 3,
      },
    })
  ).id
  await prisma.member.create({ data: ana })
  cairne = (
    await prisma.character.create({
      data: {
        name: 'Cairne',
        memberId: ana.id,
        level: 60,
        classToken: 'WARRIOR',
      },
    })
  ).id
})

test('one press is the whole reply, with no character claimed', async () => {
  const answer = await press(bo, `raid:${plain}:going`)
  assert.match(
    answer.data.content,
    /You are down as \*\*going\*\* for \*\*Questing night\*\*/,
  )
  assert.match(
    answer.data.content,
    new RegExp(`https://guild.example/events/${plain}`),
  )
  const saved = await reply(plain, bo.id)
  assert.equal(saved?.reply, 'going')
  assert.deepEqual(saved.offers, [])
})

test('saying which character is an optional second step', async () => {
  await press(ana, `raid:${plain}:maybe`)
  assert.deepEqual((await reply(plain, ana.id))?.offers, [])
  // Her only character is offered straight away, then a role.
  const pick = await press(ana, `raid:${plain}:maybe:pick`)
  assert.match(pick.data.content, /\*\*Cairne\*\* in which role\?/)
  await press(ana, `raid:${plain}:maybe:r:${cairne}:tank`)
  const saved = await reply(plain, ana.id)
  assert.equal(saved?.reply, 'maybe')
  assert.deepEqual(
    saved.offers.map((o) => [o.characterId, o.role]),
    [[cairne, 'tank']],
  )
  // Pressing another answer later keeps the character.
  await press(ana, `raid:${plain}:going`)
  assert.equal((await reply(plain, ana.id))?.offers.length, 1)

  // Without a claimed character, the step points at /claim.
  const none = await press(bo, `raid:${plain}:going:pick`)
  assert.match(none.data.content, /\/claim/)
  assert.equal((await reply(plain, bo.id))?.reply, 'going')
})

test('a raid still asks for a character and a role', async () => {
  const none = await press(bo, `raid:${raid}:going`)
  assert.match(none.data.content, /\/claim/)
  assert.equal(await reply(raid, bo.id), null)
  await assert.rejects(
    raids.answerEvent(bo, { eventId: raid, reply: 'going', offers: [] }),
    /Pick a character and a role/,
  )
  const asked = await press(ana, `raid:${raid}:going`)
  assert.match(asked.data.content, /\*\*Cairne\*\* in which role\?/)
})

test('the post goes to the event’s own channel and lists people by name', async () => {
  await raids.syncRaidPost(plain)
  // Made at the first reply, in the event's own channel, then edited.
  const posted = calls.filter((c) => c.body.embeds)
  assert.equal(posted[0].method, 'POST')
  assert.equal(posted[0].path, '/channels/777000000000000000/messages')
  const latest = posted[posted.length - 1]
  assert.equal(latest.method, 'PATCH')
  const embed = latest.body.embeds[0]
  assert.equal(embed.title, 'Questing night')
  assert.equal(embed.url, `https://guild.example/events/${plain}`)
  assert.deepEqual(
    embed.fields.map((f: { name: string; value: string }) => [f.name, f.value]),
    [['Going · 2', 'Bo\nAna (Cairne)']],
  )
  assert.deepEqual(
    latest.body.components[0].components.map((b: { label: string }) => b.label),
    ['Going', 'Maybe', 'Can’t make it', 'Open on the site'],
  )
})

test('an event not asked to be posted gets no post; unticking removes it', async () => {
  calls.length = 0
  await prisma.event.update({
    where: { id: plain },
    data: { postInDiscord: false },
  })
  await raids.syncRaidPost(plain)
  assert.deepEqual(
    calls.map((c) => c.method),
    ['DELETE'],
  )
  assert.equal(
    (await prisma.event.findUniqueOrThrow({ where: { id: plain } }))
      .discordMessageId,
    '',
  )
})

test('a channel is checked before it goes on the list', async () => {
  assert.equal(await raids.readChannel('800000000000000000'), 'event-signups')
  await assert.rejects(
    raids.readChannel('801000000000000000'),
    /That is a voice channel\. Pick a text channel\./,
  )
  await assert.rejects(
    raids.readChannel('802000000000000000'),
    /The bot cannot see that channel/,
  )
})

test('an event goes to its own channel, else the usual one for its kind', () => {
  const settings = { channelId: 'raids', eventChannelId: 'events' }
  const raidSetup = { tanks: 1, healers: 1, damage: 3 }
  const none = { tanks: 0, healers: 0, damage: 0 }
  assert.equal(
    raids.postChannel({ ...raidSetup, postChannelId: '' }, settings),
    'raids',
  )
  assert.equal(
    raids.postChannel({ ...none, postChannelId: '' }, settings),
    'events',
  )
  assert.equal(
    raids.postChannel({ ...none, postChannelId: 'own' }, settings),
    'own',
  )
  assert.equal(
    raids.postChannel({ ...raidSetup, postChannelId: 'own' }, settings),
    'own',
  )
  // With no channel set for events, they share the raids channel.
  assert.equal(
    raids.postChannel(
      { ...none, postChannelId: '' },
      { channelId: 'raids', eventChannelId: '' },
    ),
    'raids',
  )
  assert.equal(
    raids.postChannel(
      { ...none, postChannelId: '' },
      { channelId: '', eventChannelId: '' },
    ),
    '',
  )
})
