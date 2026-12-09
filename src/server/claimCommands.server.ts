/**
 * The Discord commands that say which characters are whose: /claim,
 * /unclaim, /main and /characters, and the name suggestions shown while one
 * is typed. src/server/characters.server.ts does the work.
 */
import { prisma } from '#/db'
import {
  ClaimRefused,
  characterNamed,
  charactersOf,
  claim,
  makeMain,
  release,
  suggestNames,
} from './characters.server'
import { config } from './config.server'

/** A slash command, or a name being typed into one, as Discord sends it. */
export type Interaction = {
  member?: {
    nick?: string | null
    roles?: Array<string>
    user?: { id: string; username: string; global_name?: string | null }
  }
  data?: {
    name?: string
    options?: Array<{
      name: string
      value?: string | number | boolean
      focused?: boolean
    }>
  }
}

const stamp = (date: Date | null) =>
  date ? `<t:${Math.floor(date.getTime() / 1000)}:R>` : 'never'

/** Who ran the command, as a player; null when Discord did not say. */
function playerOf(interaction: Interaction) {
  const user = interaction.member?.user
  if (!user) return null
  return {
    id: user.id,
    name: interaction.member?.nick ?? user.global_name ?? user.username,
  }
}

/** Claiming is for the guild's members, as signing in to the site is. */
function isGuildMember(interaction: Interaction) {
  const { memberRoleIds, officerRoleIds } = config.discord
  const roles = interaction.member?.roles ?? []
  return (
    memberRoleIds.length === 0 ||
    roles.some((r) => memberRoleIds.includes(r) || officerRoleIds.includes(r))
  )
}

/** Names to suggest while a character option is being typed. */
export async function suggest(
  interaction: Interaction,
): Promise<Array<string>> {
  const player = playerOf(interaction)
  const typed = interaction.data?.options?.find((o) => o.focused)?.value
  if (!player || !isGuildMember(interaction)) return []
  return suggestNames(
    typeof typed === 'string' ? typed : '',
    interaction.data?.name === 'claim'
      ? { unclaimed: true }
      : { of: player.id },
  )
}

/** /claim, /unclaim, /main and /characters. */
export async function claimCommand(
  interaction: Interaction,
  command: 'claim' | 'unclaim' | 'main' | 'characters',
  name: string,
): Promise<string> {
  const player = playerOf(interaction)
  if (!player) return 'I can’t tell who you are here.'
  if (!isGuildMember(interaction)) return 'This is for members of the guild.'

  const mine = async () => {
    const list = await charactersOf(player.id)
    return list.length === 0
      ? 'You have no characters claimed. Use `/claim` with a character’s name.'
      : `**Your characters:** ${list.map((c) => `${c.name}${c.main ? ' (main)' : ''}${c.leftAt ? ' (left the guild)' : ''}`).join(', ')}\nManage them at ${config.publicUrl}/characters`
  }
  if (command === 'characters') return mine()

  const character = await characterNamed(name)
  if (!character) {
    const guild = await prisma.guild.findUnique({ where: { id: 1 } })
    return `Nobody on the guild roster is called “${name}”. The roster was updated ${stamp(guild?.rosterAt ?? null)}; a character that has just joined shows up after the next update.`
  }
  try {
    if (command === 'claim') {
      const result = await claim(player, character.id)
      const said = result.fresh
        ? `**${result.name}** is now yours${result.main ? ', and your main' : ''}.`
        : `${result.name} is already yours.`
      return `${said}\n${await mine()}`
    }
    if (command === 'unclaim') {
      // Officers remove other people's claims on the site, not here.
      const released = await release(player, character.id, false)
      return `${released} is no longer yours.\n${await mine()}`
    }
    const main = await makeMain(player, character.id)
    return `**${main}** is now your main.\n${await mine()}`
  } catch (error) {
    if (error instanceof ClaimRefused) return error.message
    throw error
  }
}
