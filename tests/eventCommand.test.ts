// `/event` in Discord: the shortcut to the new-event form on the site, for
// officers (src/server/eventCommand.server.ts).
// Run with: npm run test:site
import assert from 'node:assert/strict'
import { mkdtempSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { test } from 'node:test'

process.env.DATABASE_URL = `file:${join(mkdtempSync(join(tmpdir(), 'guildhall-')), 'test.db')}`
process.env.DISCORD_OFFICER_ROLE_IDS = 'role-officer'
process.env.PUBLIC_URL = 'https://guild.example'

const run = async (roles: Array<string>) => {
  const { newEventCommand } = await import('../src/server/eventCommand.server')
  return newEventCommand({ member: { roles }, data: { name: 'event' } })
}

test('an officer is given the link that opens the new-event form', async () => {
  assert.match(
    await run(['role-member', 'role-officer']),
    /https:\/\/guild\.example\/events\?new=1/,
  )
})

test('anyone else is pointed at /events instead', async () => {
  const reply = await run(['role-member'])
  assert.doesNotMatch(reply, /new=1/)
  assert.match(reply, /`\/events`/)
})

test('the command is one of those registered with Discord', async () => {
  const { COMMANDS } = await import('../src/lib/commands')
  assert.ok(COMMANDS.some((c) => c.name === 'event'))
})
