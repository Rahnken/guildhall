/**
 * `/event` in Discord: the shortcut to the new-event form. Events are made
 * on the site: a date, a time zone, a weekly repeat and a raid setup are
 * awkward to type in Discord.
 */
import type { Interaction } from './claimCommands.server'
import { config } from './config.server'

export function newEventCommand(interaction: Interaction): string {
  const roles = interaction.member?.roles ?? []
  if (!roles.some((r) => config.discord.officerRoleIds.includes(r)))
    return 'Officers plan the events. `/events` shows what is coming up.'
  return [
    `**Plan a new event:** ${config.publicUrl}/events?new=1`,
    'Sign in first if the form is not open when you get there.',
  ].join('\n')
}
