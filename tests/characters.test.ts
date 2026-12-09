// Which characters are whose: claiming on the site and with /claim in
// Discord, which share src/server/characters.server.ts. Runs against a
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
import type * as Commands from '../src/server/claimCommands.server'

process.env.DATABASE_URL = `file:${join(mkdtempSync(join(tmpdir(), 'guildhall-')), 'test.db')}`
process.env.DISCORD_MEMBER_ROLE_IDS = 'role-member'
process.env.DISCORD_OFFICER_ROLE_IDS = 'role-officer'
process.env.PUBLIC_URL = 'https://guild.example'
delete process.env.DISCORD_WEBHOOK_URL

let prisma: typeof Db.prisma
let characters: typeof Characters
let commands: typeof Commands

const ana = { id: '111', name: 'Ana' }
const bo = { id: '222', name: 'Bo' }
const idOf = async (name: string) =>
  (await prisma.character.findUniqueOrThrow({ where: { name } })).id
const mainsOf = async (playerId: string) =>
  (await characters.charactersOf(playerId)).map(
    (c) => `${c.name}${c.main ? '*' : ''}`,
  )

/** A slash command as Discord sends it. */
const command = (
  who: { id: string; name: string },
  name: string,
  character?: string,
  roles = ['role-member'],
) => ({
  member: { nick: who.name, roles, user: { id: who.id, username: who.name } },
  data: {
    name,
    options:
      character === undefined
        ? []
        : [{ name: 'character', value: character, focused: true }],
  },
})

/** Runs a claim command the way the Discord endpoint does. */
const run = (interaction: ReturnType<typeof command>) =>
  commands.claimCommand(
    interaction,
    interaction.data.name as 'claim' | 'unclaim' | 'main' | 'characters',
    String(interaction.data.options.at(0)?.value ?? ''),
  )

before(async () => {
  execSync('npx prisma migrate deploy', { stdio: 'ignore' })
  ;({ prisma } = await import('../src/db'))
  characters = await import('../src/server/characters.server')
  commands = await import('../src/server/claimCommands.server')
  await prisma.guild.create({ data: { id: 1, name: 'Test Guild', realm: 'T' } })
  for (const [name, level] of [
    ['Rahn Ken', 60],
    ['Bank Ke', 20],
    ['Ðr Ðoðm', 44],
    ['Raft Warr', 31],
  ] as const)
    await prisma.character.create({ data: { name, level, classToken: 'MAGE' } })
})

test('the first character claimed is the main; a claimed one cannot be taken', async () => {
  const first = await characters.claim(ana, await idOf('Rahn Ken'))
  assert.deepEqual(first, { name: 'Rahn Ken', fresh: true, main: true })
  const second = await characters.claim(ana, await idOf('Bank Ke'))
  assert.equal(second.main, false)
  assert.equal(
    (await characters.claim(ana, await idOf('Bank Ke'))).fresh,
    false,
    'claiming your own again changes nothing',
  )
  await assert.rejects(
    characters.claim(bo, await idOf('Bank Ke')),
    /already claimed by Ana/,
  )
  assert.deepEqual(await mainsOf(ana.id), ['Rahn Ken*', 'Bank Ke'])
})

test('main moves on request, and to another character when the main is given up', async () => {
  await characters.makeMain(ana, await idOf('Bank Ke'))
  assert.deepEqual(await mainsOf(ana.id), ['Bank Ke*', 'Rahn Ken'])
  await assert.rejects(
    characters.makeMain(bo, await idOf('Bank Ke')),
    /not yours/,
  )
  await assert.rejects(
    characters.release(bo, await idOf('Bank Ke'), false),
    /not yours/,
  )
  await characters.release(ana, await idOf('Bank Ke'), false)
  assert.deepEqual(await mainsOf(ana.id), ['Rahn Ken*'])
  // An officer can remove anyone's claim.
  await characters.release(bo, await idOf('Rahn Ken'), true)
  assert.deepEqual(await mainsOf(ana.id), [])
})

test('/claim finds a name whatever its capitals or letters', async () => {
  const reply = await run(command(ana, 'claim', 'ðr ðoðm'))
  assert.match(reply, /\*\*Ðr Ðoðm\*\* is now yours, and your main\./)
  assert.match(reply, /Your characters:\*\* Ðr Ðoðm \(main\)/)
  assert.match(
    await run(command(bo, 'claim', 'Ðr Ðoðm')),
    /already claimed by Ana/,
  )
  assert.match(
    await run(command(bo, 'claim', 'Nobody Here')),
    /Nobody on the guild roster is called “Nobody Here”/,
  )
})

test('/main, /unclaim and /characters work on your own characters only', async () => {
  await run(command(ana, 'claim', 'raft warr'))
  assert.match(
    await run(command(ana, 'main', 'Raft Warr')),
    /\*\*Raft Warr\*\* is now your main/,
  )
  assert.match(await run(command(bo, 'unclaim', 'Raft Warr')), /not yours/)
  assert.match(
    await run(command(ana, 'characters')),
    /Raft Warr \(main\), Ðr Ðoðm\nManage them at https:\/\/guild\.example\/characters/,
  )
  assert.match(
    await run(command(ana, 'unclaim', 'Raft Warr')),
    /Raft Warr is no longer yours\.\n\*\*Your characters:\*\* Ðr Ðoðm \(main\)/,
  )
  assert.match(await run(command(bo, 'characters')), /no characters claimed/)
})

test('someone without the guild role cannot claim or see suggestions', async () => {
  assert.match(
    await run(command(bo, 'claim', 'Bank Ke', [])),
    /for members of the guild/,
  )
  assert.deepEqual(await commands.suggest(command(bo, 'claim', 'ke', [])), [])
  assert.deepEqual(await mainsOf(bo.id), [])
})

test('suggestions: unclaimed names for /claim, your own for the rest', async () => {
  // Ana has Ðr Ðoðm; the other three are unclaimed.
  assert.deepEqual(await commands.suggest(command(bo, 'claim', 'ke')), [
    'Bank Ke',
    'Rahn Ken',
  ])
  assert.deepEqual(await commands.suggest(command(bo, 'claim', 'ra')), [
    'Raft Warr',
    'Rahn Ken',
  ])
  assert.deepEqual(await commands.suggest(command(bo, 'claim', 'ð')), [])
  assert.deepEqual(await commands.suggest(command(ana, 'main', '')), [
    'Ðr Ðoðm',
  ])
  assert.deepEqual(await commands.suggest(command(bo, 'unclaim', '')), [])
})
