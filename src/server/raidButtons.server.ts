/**
 * The buttons on an event's post in Discord. For a raid, Going or Maybe asks
 * which character and which role, privately, and saves the reply. For any
 * other event one press is the whole reply, with no character needed, and
 * saying which character is an optional second step. Alternates and notes
 * are added on the site. Nothing is remembered between presses: each button
 * carries what was chosen so far in its custom id.
 *
 *   raid:<event>:<reply>                      a button on the post
 *   raid:<event>:<reply>:pick                 "change character or role"
 *   raid:<event>:<reply>:c                    the character menu
 *   raid:<event>:<reply>:r:<character>:<role> a role button
 */
import { prisma } from '#/db'
import { REPLIES, ROLES, isOver, isReply, isRole, raidSize } from '#/lib/events'
import { className } from '#/lib/format'
import { IN_GUILD } from './characters.server'
import { config } from './config.server'
import { listedSince } from './events.server'
import { Refused, answerEvent } from './raids.server'
import type { Reply } from '#/lib/events'

type Component = Record<string, unknown>
type Interaction = {
  member?: {
    nick?: string | null
    roles?: Array<string>
    user?: { id: string; username: string; global_name?: string | null }
  }
  data?: { custom_id?: string; values?: Array<string> }
}

const NEW_MESSAGE = 4
const UPDATE_MESSAGE = 7
const EPHEMERAL = 64

/** A private message; `update` rewrites the one the button was on. */
const message = (
  update: boolean,
  content: string,
  components: Array<Component> = [],
) => ({
  type: update ? UPDATE_MESSAGE : NEW_MESSAGE,
  data: {
    content,
    components,
    flags: EPHEMERAL,
    allowed_mentions: { parse: [] },
  },
})

const row = (components: Array<Component>) => ({ type: 1, components })
const replyWord = (reply: Reply) =>
  REPLIES.find((r) => r.key === reply)?.label.toLowerCase() ?? reply

/** Answers a press of one of an event's buttons or menus. */
export async function pressRaidButton(interaction: Interaction) {
  const parts: Array<string | undefined> = (
    interaction.data?.custom_id ?? ''
  ).split(':')
  const [, rawId, reply, stage, pickedId, pickedRole] = parts
  const eventId = Number(rawId)
  // Only the buttons on the post itself make a new message.
  const update = stage !== undefined
  const user = interaction.member?.user
  if (!user || !Number.isInteger(eventId) || !isReply(reply))
    return message(update, 'I can’t do that here.')

  const { memberRoleIds, officerRoleIds } = config.discord
  const roles = interaction.member?.roles ?? []
  if (
    memberRoleIds.length > 0 &&
    !roles.some((r) => memberRoleIds.includes(r) || officerRoleIds.includes(r))
  )
    return message(update, 'Events are for members of the guild.')
  const who = {
    id: user.id,
    name: interaction.member?.nick ?? user.global_name ?? user.username,
  }
  const site = `${config.publicUrl}/events/${eventId}`

  try {
    if (reply === 'out') {
      await answerEvent(who, { eventId, reply, offers: [] })
      return message(update, `Got it: you can’t make it. ${site}`)
    }

    const [event, characters, signup] = await Promise.all([
      prisma.event.findUnique({ where: { id: eventId } }),
      prisma.character.findMany({
        where: { memberId: who.id, ...IN_GUILD },
        orderBy: [{ main: 'desc' }, { name: 'asc' }],
      }),
      prisma.eventSignup.findUnique({
        where: { eventId_memberId: { eventId, memberId: who.id } },
        include: { offers: { orderBy: { position: 'asc' } } },
      }),
    ])
    if (!event) return message(update, 'That event is gone.')
    if (event.cancelled)
      return message(update, 'That event has been cancelled.')
    if (isOver(event, listedSince(new Date())))
      return message(update, 'That event is over.')
    const raid = raidSize(event) > 0
    const kept = (signup?.offers ?? []).flatMap((o) =>
      isRole(o.role) ? [{ characterId: o.characterId, role: o.role }] : [],
    )
    // Not a raid: the press is the whole reply. Whatever character was
    // offered before is kept, and offering one is up to them.
    if (!raid && stage === undefined) {
      await answerEvent(who, { eventId, reply, offers: kept })
      return message(
        update,
        `You are down as **${replyWord(reply)}** for **${event.title}**. To add a note, open ${site}`,
        [
          row([
            {
              type: 2,
              style: 2,
              label:
                kept.length > 0 ? 'Change character' : 'Say which character',
              custom_id: `raid:${eventId}:${reply}:pick`,
            },
          ]),
        ],
      )
    }
    if (characters.length === 0)
      return message(
        update,
        raid
          ? 'I don’t know which characters are yours yet. Type `/claim` and your character’s name, then press the button again.'
          : 'I don’t know which characters are yours yet. Type `/claim` and your character’s name first. Your reply is saved either way.',
      )
    const allowed = characters.filter((c) => c.level >= event.minLevel)
    if (allowed.length === 0)
      return message(
        update,
        `None of your characters is level ${event.minLevel} yet.`,
      )
    const named = (id: number) => characters.find((c) => c.id === id)
    const said = (characterId: number, role: string) =>
      `You are down as **${replyWord(reply)}** for **${event.title}** on **${named(characterId)?.name}** as ${role}.`
    const change = row([
      {
        type: 2,
        style: 2,
        label: 'Change character or role',
        custom_id: `raid:${eventId}:${reply}:pick`,
      },
    ])

    // The role buttons: the last step.
    if (stage === 'r') {
      const characterId = Number(pickedId)
      if (!isRole(pickedRole) || !named(characterId))
        return message(update, 'I can’t do that here.')
      await answerEvent(who, {
        eventId,
        reply,
        offers: [{ characterId, role: pickedRole }],
      })
      return message(
        update,
        `${said(characterId, pickedRole)} To add a second choice or a note, open ${site}`,
        [change],
      )
    }

    // Someone who has replied before keeps what they offered; pressing a
    // different answer only changes the answer.
    const first = signup?.offers.at(0)
    if (
      stage === undefined &&
      signup &&
      first &&
      signup.offers.every((o) => allowed.some((c) => c.id === o.characterId))
    ) {
      await answerEvent(who, {
        eventId,
        reply,
        offers: signup.offers.flatMap((o) =>
          isRole(o.role) ? [{ characterId: o.characterId, role: o.role }] : [],
        ),
      })
      return message(update, said(first.characterId, first.role), [change])
    }

    const chosen =
      stage === 'c'
        ? named(Number(interaction.data?.values?.at(0)))
        : allowed.length === 1
          ? allowed[0]
          : undefined
    if (chosen && chosen.level >= event.minLevel)
      return message(update, `**${chosen.name}** in which role?`, [
        row(
          ROLES.map((role) => ({
            type: 2,
            style: 1,
            label: role.label,
            custom_id: `raid:${eventId}:${reply}:r:${chosen.id}:${role.key}`,
          })),
        ),
      ])

    return message(update, `Which character for **${event.title}**?`, [
      row([
        {
          type: 3,
          custom_id: `raid:${eventId}:${reply}:c`,
          placeholder: 'Pick a character',
          // A menu holds 25 at most.
          options: allowed.slice(0, 25).map((c) => ({
            label: c.name,
            value: String(c.id),
            description: `Level ${c.level} ${className(c.classToken)}`,
          })),
        },
      ]),
    ])
  } catch (error) {
    if (error instanceof Refused) return message(update, error.message)
    throw error
  }
}
