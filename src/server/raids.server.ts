/**
 * Replying to an event, and a raid's life in Discord: one post per raid in
 * the raids channel, edited as replies and the roster change, with buttons to
 * reply from there; a message when the roster is published, when someone
 * picked drops out, and shortly before the raid starts.
 *
 * Everything sent to Discord is best effort. Without a bot token or a raids
 * channel nothing is sent, and a failed call never fails what caused it.
 */
import { prisma } from '#/db'
import {
  GROUP_SIZE,
  NO_DATE,
  ROLES,
  isOver,
  postedInDiscord,
  raidSize,
} from '#/lib/events'
import {
  changedNotice,
  publishedNotice,
  readPlaces,
  rosterPlaces,
} from '#/lib/rosterNotice'
import { IN_GUILD } from './characters.server'
import { config } from './config.server'
import { asBot, botCall } from './discord.server'
import { listedEvents, listedSince } from './events.server'
import type { Reply, Role } from '#/lib/events'

/** Thrown with words meant for the person who asked. */
export class Refused extends Error {}

// ---------------------------------------------------------------------------
// Replies
// ---------------------------------------------------------------------------

export type Answer = {
  eventId: number
  reply: Reply
  /** First choice first; none when the reply is "out". */
  offers: Array<{ characterId: number; role: Role }>
  /** Left as it was when not given. */
  note?: string
}

/** A member's answer to an event; answering again replaces it. */
export async function answerEvent(
  who: { id: string; name: string },
  answer: Answer,
): Promise<void> {
  const offered = answer.reply === 'out' ? [] : answer.offers
  const [event, characters] = await Promise.all([
    prisma.event.findUnique({ where: { id: answer.eventId } }),
    prisma.character.findMany({
      where: { id: { in: offered.map((o) => o.characterId) }, ...IN_GUILD },
    }),
  ])
  if (!event) throw new Refused('That event is gone.')
  if (event.cancelled) throw new Refused('That event has been cancelled.')
  // A raid is planned from characters and roles; anything else only needs
  // to know who is coming.
  if (raidSize(event) > 0 && answer.reply !== 'out' && offered.length === 0)
    throw new Refused('Pick a character and a role.')
  if (isOver(event, listedSince(new Date())))
    throw new Refused('That event is over.')
  for (const offer of offered) {
    const character = characters.find((c) => c.id === offer.characterId)
    if (character?.memberId !== who.id)
      throw new Refused(
        'Answer with a character you have claimed on the roster.',
      )
    if (character.level < event.minLevel)
      throw new Refused(
        `${character.name} is level ${character.level}; this needs level ${event.minLevel}.`,
      )
  }

  await prisma.member.upsert({
    where: { id: who.id },
    create: { id: who.id, name: who.name },
    update: { name: who.name },
  })
  const offers = {
    create: offered.map((offer, position) => ({ ...offer, position })),
  }
  const key = { eventId_memberId: { eventId: event.id, memberId: who.id } }
  const before = await prisma.eventSignup.findUnique({ where: key })
  const fields = {
    reply: answer.reply,
    ...(answer.note === undefined ? {} : { note: answer.note }),
  }
  await prisma.eventSignup.upsert({
    where: key,
    create: { eventId: event.id, memberId: who.id, ...fields, offers },
    update: {
      ...fields,
      offers: { deleteMany: {}, ...offers },
      // A new answer goes to the back of the line: saying "can't make
      // it" early does not hold a place for a later "going".
      ...(before?.reply === answer.reply ? {} : { queuedAt: new Date() }),
    },
  })
  if (answer.reply === 'out') await leaveRoster(event.id, who)
  void syncRaidPost(event.id)
}

/** Takes a member's answer back, as if they had never replied. */
export async function withdrawAnswer(
  who: { id: string; name: string },
  eventId: number,
): Promise<void> {
  await prisma.eventSignup.deleteMany({ where: { eventId, memberId: who.id } })
  await leaveRoster(eventId, who)
  void syncRaidPost(eventId)
}

/**
 * Takes a member off an event's roster, leaving their place open for an
 * officer to fill: nobody is moved up from the bench. Officers are told when
 * the roster was already published.
 */
async function leaveRoster(eventId: number, who: { id: string; name: string }) {
  const places = await prisma.rosterSlot.findMany({
    where: { eventId, character: { memberId: who.id } },
    include: { character: true, event: true },
  })
  if (places.length === 0) return
  await prisma.rosterSlot.deleteMany({
    where: { id: { in: places.map((p) => p.id) } },
  })
  const [place] = places
  if (place.event.rosterPublishedAt === null) return
  // They know they are off: it was their own doing.
  if (place.event.rosterTold !== '')
    await prisma.event.update({
      where: { id: eventId },
      data: {
        rosterTold: JSON.stringify(
          readPlaces(place.event.rosterTold).filter(
            (p) => p.memberId !== who.id,
          ),
        ),
      },
    })
  const role = ROLES.find((r) => r.key === place.role)?.label.toLowerCase()
  const officers = config.discord.officerRoleIds
  void say(
    place.event,
    `${officers.map((id) => `<@&${id}>`).join(' ')} **${place.character?.name}** (${who.name}) dropped out of **${place.event.title}**. A ${role} place is open.`.trim(),
    { roles: officers },
  )
}

// ---------------------------------------------------------------------------
// The post
// ---------------------------------------------------------------------------

/** Where raids are posted and how early the reminder goes; the defaults until officers say. */
export const raidSettings = async () =>
  (await prisma.raidSettings.findUnique({ where: { id: 1 } })) ?? {
    id: 1,
    channelId: '',
    eventChannelId: '',
    reminderMinutes: 60,
  }

/**
 * The channel an event's post belongs in: its own when one was picked, else
 * the usual one for raids or for other events. Empty when none is set.
 */
export function postChannel(
  event: {
    postChannelId: string
    tanks: number
    healers: number
    damage: number
  },
  settings: { channelId: string; eventChannelId: string },
): string {
  if (event.postChannelId) return event.postChannelId
  return raidSize(event) > 0
    ? settings.channelId
    : settings.eventChannelId || settings.channelId
}

/** Thrown-as-text reasons a channel cannot take posts; '' when it can. */
const CHANNEL_KINDS: Record<number, string> = {
  2: 'a voice channel',
  4: 'a category',
  13: 'a stage channel',
  15: 'a forum',
  16: 'a media channel',
}

/**
 * Looks a channel up as the bot before it goes on the list: it must be one
 * the bot can see, and a text channel. Returns its name, or '' when there is
 * no bot token to ask with.
 */
export async function readChannel(id: string): Promise<string> {
  if (!config.discord.botToken) return ''
  const { status, data } = await botCall<{ name?: string; type?: number }>(
    'GET',
    `/channels/${id}`,
  )
  if (status === 403 || status === 404)
    throw new Refused(
      'The bot cannot see that channel. Check the id, and that the bot has View Channel there.',
    )
  if (!data) throw new Refused('Discord could not be reached. Try again.')
  // 0 is a text channel and 5 an announcement channel.
  if (data.type !== 0 && data.type !== 5)
    throw new Refused(
      `That is ${CHANNEL_KINDS[data.type ?? -1] ?? 'not a text channel'}. Pick a text channel.`,
    )
  return data.name ?? ''
}

const loadRaid = (id: number) =>
  prisma.event.findUnique({
    where: { id },
    include: {
      signups: {
        include: {
          member: true,
          offers: {
            include: { character: true },
            orderBy: { position: 'asc' },
          },
        },
        orderBy: [{ queuedAt: 'asc' }, { id: 'asc' }],
      },
      slots: { include: { character: true }, orderBy: { position: 'asc' } },
    },
  })
type Raid = NonNullable<Awaited<ReturnType<typeof loadRaid>>>

const roleLabel = (key: string) =>
  ROLES.find((r) => r.key === key)?.label ?? key

/** Lines for one embed field, which Discord cuts off at 1024 characters. */
function lines(list: Array<string>): string {
  if (list.length === 0) return '—'
  const kept: Array<string> = []
  let length = 0
  for (const line of list) {
    if (length + line.length + 1 > 950) break
    kept.push(line)
    length += line.length + 1
  }
  const more = list.length - kept.length
  return kept.join('\n') + (more > 0 ? `\n…and ${more} more` : '')
}

const BUTTONS: Array<{ reply: Reply; label: string; style: number }> = [
  { reply: 'going', label: 'Going', style: 3 },
  { reply: 'maybe', label: 'Maybe', style: 2 },
  { reply: 'out', label: 'Can’t make it', style: 4 },
]

/** Who is coming to an event that is not a raid: names, and a character if they gave one. */
function plainFields(event: Raid) {
  const who = (s: Raid['signups'][number]) =>
    s.member.name +
    (s.offers.length > 0 ? ` (${s.offers[0].character.name})` : '')
  const going = event.signups.filter((s) => s.reply === 'going')
  const maybe = event.signups.filter((s) => s.reply === 'maybe')
  return [
    {
      name: `Going · ${going.length}`,
      value: lines(going.map(who)),
      inline: true,
    },
    ...(maybe.length > 0
      ? [
          {
            name: `Maybe · ${maybe.length}`,
            value: lines(maybe.map(who)),
            inline: true,
          },
        ]
      : []),
  ]
}

/** What an event's post says and offers; `open` is whether replies are still taken. */
export function raidPost(event: Raid, open: boolean) {
  const raid = raidSize(event) > 0
  const at = event.startsAt && Math.floor(event.startsAt.getTime() / 1000)
  const published = event.rosterPublishedAt !== null
  const offering = event.signups.filter((s) => s.offers.length > 0)
  const going = offering.filter((s) => s.reply === 'going')
  const maybe = offering.filter((s) => s.reply === 'maybe')
  const out = event.signups.filter((s) => s.reply === 'out')
  const picked = new Set(event.slots.map((s) => s.character?.memberId))
  const offer = (s: (typeof offering)[number]) =>
    `${s.offers[0].character.name} (${roleLabel(s.offers[0].role)})`

  const fields: Array<{ name: string; value: string; inline?: boolean }> = []
  if (!raid) fields.push(...plainFields(event))
  else if (published) {
    const groups = Math.ceil(raidSize(event) / GROUP_SIZE)
    for (let g = 0; g < groups; g++) {
      const places = event.slots.filter(
        (s) => Math.floor(s.position / GROUP_SIZE) === g,
      )
      fields.push({
        name: `Group ${g + 1}`,
        value: lines(
          places.map(
            (s) =>
              `${s.character?.name ?? `${s.guestName} (guest)`} · ${roleLabel(s.role)}`,
          ),
        ),
        inline: true,
      })
    }
    const bench = offering.filter(
      (s) => s.reply !== 'out' && !picked.has(s.memberId),
    )
    fields.push({
      name: `Bench · ${bench.length}`,
      value: lines(
        bench.map((s) => offer(s) + (s.reply === 'maybe' ? ' (maybe)' : '')),
      ),
    })
  } else {
    for (const role of ROLES) {
      // A reply counts in the role of its first choice.
      const inRole = going.filter((s) => s.offers[0].role === role.key)
      fields.push({
        name: `${role.plural} · ${inRole.length} of ${event[role.count]}`,
        value: lines(inRole.map((s) => s.offers[0].character.name)),
        inline: true,
      })
    }
    if (maybe.length > 0)
      fields.push({
        name: `Maybe · ${maybe.length}`,
        value: lines(maybe.map(offer)),
      })
  }

  const needs = ROLES.map((role) => {
    const have = event.slots.filter((s) => s.role === role.key).length
    return `${role.plural} ${have}/${event[role.count]}`
  }).join(' · ')
  const description = [
    at
      ? `<t:${at}:F> (<t:${at}:R>)`
      : `**${NO_DATE}.** Reply if you are interested.`,
    event.cancelled ? '**Cancelled.**' : '',
    event.description.slice(0, 1000),
    event.minLevel > 0 ? `Level ${event.minLevel} and up.` : '',
    !raid
      ? 'Press a button below to say if you are coming.'
      : published
        ? `**Roster:** ${needs}`
        : 'Reply below. An officer picks the roster from the replies.',
  ]
    .filter(Boolean)
    .join('\n\n')

  return {
    embeds: [
      {
        title: (raid
          ? `${event.title} · ${raidSize(event)} players`
          : event.title
        ).slice(0, 250),
        url: `${config.publicUrl}/events/${event.id}`,
        description,
        color: event.cancelled ? 0x57534e : 0xf59e0b,
        fields,
        footer:
          out.length > 0 ? { text: `Can’t make it: ${out.length}` } : undefined,
      },
    ],
    components:
      open && !event.cancelled
        ? [
            {
              type: 1,
              components: [
                ...BUTTONS.map((b) => ({
                  type: 2,
                  style: b.style,
                  label: b.label,
                  custom_id: `raid:${event.id}:${b.reply}`,
                })),
                {
                  type: 2,
                  style: 5,
                  label: 'Open on the site',
                  url: `${config.publicUrl}/events/${event.id}`,
                },
              ],
            },
          ]
        : [],
    allowed_mentions: { parse: [] },
  }
}

// One change at a time per raid, so two replies at once cannot both make
// the first post.
const queue = new Map<number, Promise<void>>()

/** Brings a raid's post in Discord up to date, making it if there is none yet. */
export function syncRaidPost(id: number): Promise<void> {
  const next = (queue.get(id) ?? Promise.resolve())
    .then(() => sync(id))
    .catch((error) => console.error('Raid post failed', error))
    .finally(() => {
      if (queue.get(id) === next) queue.delete(id)
    })
  queue.set(id, next)
  return next
}

async function sync(id: number): Promise<void> {
  if (!config.discord.botToken) return
  const event = await loadRaid(id)
  if (!event) return
  if (!postedInDiscord(event)) {
    // No longer a raid, or no longer to be posted.
    if (event.discordMessageId) await removeRaidPost(event)
    return
  }
  const channelId = postChannel(event, await raidSettings())
  if (
    event.discordMessageId &&
    channelId &&
    channelId !== event.discordChannelId
  ) {
    // Moved to another channel: the old post goes, a new one is made below.
    await removeRaidPost(event)
    event.discordMessageId = ''
  }
  const over = isOver(event, listedSince(new Date()))
  const body = raidPost(event, !over)

  if (event.discordMessageId) {
    const { status } = await botCall(
      'PATCH',
      `/channels/${event.discordChannelId}/messages/${event.discordMessageId}`,
      body,
    )
    if (status === 404) {
      // Someone deleted the post in Discord; make a new one below.
      await prisma.event.update({
        where: { id },
        data: { discordChannelId: '', discordMessageId: '' },
      })
    } else {
      if (over && !event.postClosedAt && status < 300)
        await prisma.event.update({
          where: { id },
          data: { postClosedAt: new Date() },
        })
      return
    }
  }
  if (over || !channelId) return
  const message = await asBot<{ id: string }>(
    'POST',
    `/channels/${channelId}/messages`,
    body,
  )
  if (message?.id)
    await prisma.event.update({
      where: { id },
      data: { discordChannelId: channelId, discordMessageId: message.id },
    })
}

/** Deletes a raid's post, for an event that is deleted or no longer a raid. */
export async function removeRaidPost(event: {
  id: number
  discordChannelId: string
  discordMessageId: string
}): Promise<void> {
  if (!event.discordMessageId) return
  await asBot(
    'DELETE',
    `/channels/${event.discordChannelId}/messages/${event.discordMessageId}`,
  )
  await prisma.event.updateMany({
    where: { id: event.id },
    data: { discordChannelId: '', discordMessageId: '' },
  })
}

/**
 * A new message under the raid's post. Editing a post does not notify
 * anyone, so anything people must notice is said this way.
 */
async function say(
  event: { discordChannelId: string; discordMessageId: string },
  content: string,
  notify: { users?: Array<string>; roles?: Array<string> },
): Promise<void> {
  if (!event.discordMessageId) return
  await asBot('POST', `/channels/${event.discordChannelId}/messages`, {
    content: content.slice(0, 1900),
    message_reference: {
      message_id: event.discordMessageId,
      fail_if_not_exists: false,
    },
    allowed_mentions: {
      parse: [],
      users: notify.users?.slice(0, 100) ?? [],
      roles: notify.roles ?? [],
    },
  })
}

/** Discord ids only: local development signs in as a member called "dev". */
const mentions = (ids: Array<string | null | undefined>) =>
  [...new Set(ids)].filter((id): id is string => /^\d+$/.test(id ?? ''))

/**
 * An event that had no date has one now: tells everyone who said they were
 * going or might, so interest turns into a plan.
 */
export async function announceDate(id: number): Promise<void> {
  await syncRaidPost(id)
  const event = await loadRaid(id)
  if (!event?.startsAt || event.cancelled) return
  const users = mentions(
    event.signups.filter((s) => s.reply !== 'out').map((s) => s.memberId),
  )
  const at = Math.floor(event.startsAt.getTime() / 1000)
  await say(
    event,
    `**${event.title}** has a date: <t:${at}:F> (<t:${at}:R>). Change your reply if you cannot make it. ${users.map((u) => `<@${u}>`).join(' ')}`.trim(),
    { users },
  )
}

/**
 * Tells everyone picked that the roster is out, a line each: their
 * character, role and group, and when it starts in their own time zone.
 */
export async function announceRoster(id: number): Promise<void> {
  await syncRaidPost(id)
  const event = await loadRaid(id)
  if (!event) return
  const places = rosterPlaces(event.slots)
  await prisma.event.update({
    where: { id },
    data: { rosterTold: JSON.stringify(places), rosterChangedAt: null },
  })
  for (const notice of publishedNotice(event, places))
    await say(event, notice.content, { users: notice.users })
}

/**
 * A published roster is saved with every change on the planner board, so
 * players are told once it has been left alone this long. Changes that
 * cancel out in the meantime (off and back on, a swap and a swap back) are
 * never mentioned.
 */
export const ROSTER_QUIET_MINUTES = 2

/**
 * Tells the players whose place changed since they were last told: added,
 * given another role or character, or taken off.
 */
export async function announceRosterChanges(id: number): Promise<void> {
  const event = await loadRaid(id)
  if (!event || event.rosterPublishedAt === null) return
  // Claimed first, so a second look cannot send it twice.
  const { count } = await prisma.event.updateMany({
    where: { id, rosterChangedAt: event.rosterChangedAt },
    data: {
      rosterChangedAt: null,
      rosterTold: JSON.stringify(rosterPlaces(event.slots)),
    },
  })
  if (count === 0 || event.cancelled) return
  const notices = changedNotice(
    event,
    readPlaces(event.rosterTold),
    rosterPlaces(event.slots),
  )
  for (const notice of notices)
    await say(event, notice.content, { users: notice.users })
}

let lastTick = 0

/**
 * The regular look at what is due: posts for raids that have none yet (a
 * new week of a weekly raid), reminders, and taking the buttons off posts
 * of raids that are over. Called from the health check Fly makes every 30
 * seconds, so there is no scheduler to run.
 */
export async function raidTick(now = new Date()): Promise<void> {
  if (!config.discord.botToken) return
  if (now.getTime() - lastTick < 60_000) return
  lastTick = now.getTime()
  const settings = await raidSettings()

  // listedEvents also makes next week's copy of a weekly raid.
  const listed = (await listedEvents(now)).filter(postedInDiscord)
  for (const event of listed)
    if (!event.discordMessageId && postChannel(event, settings))
      await syncRaidPost(event.id)

  if (settings.reminderMinutes > 0) {
    const until = new Date(now.getTime() + settings.reminderMinutes * 60_000)
    for (const event of listed) {
      if (event.cancelled || event.reminderSentAt || !event.discordMessageId)
        continue
      if (!event.startsAt) continue
      if (event.startsAt <= now || event.startsAt > until) continue
      // Claimed first, so a second look cannot send it twice.
      const { count } = await prisma.event.updateMany({
        where: { id: event.id, reminderSentAt: null },
        data: { reminderSentAt: now },
      })
      if (count === 0) continue
      const published = event.rosterPublishedAt !== null
      const users = mentions(
        published
          ? event.slots.map((s) => s.character?.memberId)
          : event.signups
              .filter((s) => s.reply === 'going')
              .map((s) => s.memberId),
      )
      const at = Math.floor(event.startsAt.getTime() / 1000)
      await say(
        event,
        `**${event.title}** starts <t:${at}:R>. ${users.map((u) => `<@${u}>`).join(' ')}`.trim(),
        { users },
      )
    }
  }

  const quiet = new Date(now.getTime() - ROSTER_QUIET_MINUTES * 60_000)
  for (const event of listed)
    if (
      event.rosterPublishedAt &&
      event.rosterChangedAt &&
      event.rosterChangedAt <= quiet &&
      !(event.startsAt && event.startsAt <= now)
    )
      await announceRosterChanges(event.id)

  const over = await prisma.event.findMany({
    where: {
      discordMessageId: { not: '' },
      postClosedAt: null,
      startsAt: { lt: listedSince(now) },
    },
    select: { id: true },
  })
  for (const event of over) await syncRaidPost(event.id)
}
