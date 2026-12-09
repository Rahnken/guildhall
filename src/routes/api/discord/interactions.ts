import { createFileRoute } from '@tanstack/react-router'

import { suggest } from '#/server/claimCommands.server'
import { runCommand } from '#/server/commands.server'
import { config } from '#/server/config.server'
import { isFromDiscord } from '#/server/discord.server'
import { pressRaidButton } from '#/server/raidButtons.server'

const PING = 1
const COMMAND = 2
/** A button or a menu on one of our messages. */
const COMPONENT = 3
/** A character name being typed into a command. */
const AUTOCOMPLETE = 4
const PONG = 1
const SUGGESTIONS = 8
const MESSAGE = 4
/** Only the person who ran the command sees the reply. */
const EPHEMERAL = 64

const reply = (content: string) =>
  Response.json({
    type: MESSAGE,
    data: { content, flags: EPHEMERAL, allowed_mentions: { parse: [] } },
  })

/** Discord posts every slash command and button press here (the app's Interactions Endpoint URL). */
export const Route = createFileRoute('/api/discord/interactions')({
  server: {
    handlers: {
      POST: async ({ request }) => {
        const body = await request.text()
        if (
          !isFromDiscord(
            body,
            request.headers.get('x-signature-ed25519'),
            request.headers.get('x-signature-timestamp'),
          )
        )
          return new Response('Bad signature', { status: 401 })

        const interaction = JSON.parse(body)
        if (interaction.type === PING) return Response.json({ type: PONG })
        if (interaction.guild_id !== config.discord.guildId)
          return reply('These commands only work in the guild’s server.')
        if (interaction.type === COMPONENT) {
          try {
            return Response.json(await pressRaidButton(interaction))
          } catch (error) {
            console.error('Raid button failed', error)
            return reply('Something went wrong saving that.')
          }
        }
        if (interaction.type === AUTOCOMPLETE) {
          const names = await suggest(interaction).catch(() => [])
          return Response.json({
            type: SUGGESTIONS,
            data: { choices: names.map((name) => ({ name, value: name })) },
          })
        }
        if (interaction.type !== COMMAND) return reply('I can’t do that yet.')
        try {
          return reply(await runCommand(interaction))
        } catch (error) {
          console.error('Slash command failed', error)
          return reply('Something went wrong looking that up.')
        }
      },
    },
  },
})
