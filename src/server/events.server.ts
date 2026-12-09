/**
 * Events, as the page and the `/events` slash command both read them.
 *
 * A weekly event is one row at a time. Once it has started, a copy a week
 * later is made and takes over the `repeats` flag, so replies belong to one
 * week only (and so does the picked roster), the raid setup carries on, editing the next occurrence changes the ones after it, and
 * unticking "repeats" ends the series. There is no scheduler: the copy is
 * made the next time anyone looks.
 */
import { prisma } from '#/db'
import {
  LISTED_HOURS_AFTER_START,
  isOver,
  raidSize,
  weekLater,
} from '#/lib/events'
import { IN_GUILD } from './characters.server'
import type { Prisma } from '#/generated/prisma/client.js'

/** Makes next week's copy of every weekly event that has started. */
async function rollOver(now: Date): Promise<void> {
  const started = await prisma.event.findMany({
    where: { repeats: true, startsAt: { lt: now } },
  })
  for (const event of started) {
    if (!event.startsAt) continue
    let next = weekLater(event.startsAt, event.timeZone)
    while (next < now) next = weekLater(next, event.timeZone)
    await prisma.$transaction(async (tx) => {
      // Two people looking at once must not make two copies.
      const { count } = await tx.event.updateMany({
        where: { id: event.id, repeats: true },
        data: { repeats: false },
      })
      if (count === 0) return
      await tx.event.create({
        data: {
          title: event.title,
          description: event.description,
          startsAt: next,
          timeZone: event.timeZone,
          repeats: true,
          createdBy: event.createdBy,
          tanks: event.tanks,
          healers: event.healers,
          damage: event.damage,
          minLevel: event.minLevel,
          postInDiscord: event.postInDiscord,
          postChannelId: event.postChannelId,
          previousId: event.id,
        },
      })
    })
  }
}

/** The earliest start an event can have and still be listed. */
export const listedSince = (now: Date) =>
  new Date(now.getTime() - LISTED_HOURS_AFTER_START * 60 * 60 * 1000)

/** An event's replies, in the order they were given, and its roster. */
const withReplies = {
  signups: {
    include: {
      member: true,
      offers: {
        include: { character: true },
        orderBy: { position: 'asc' },
      },
    },
    // First come, first served.
    orderBy: [{ queuedAt: 'asc' }, { id: 'asc' }],
  },
  slots: { include: { character: true }, orderBy: { position: 'asc' } },
} satisfies Prisma.EventInclude

/**
 * Events still to come or only just started, soonest first, with replies.
 * Those with no date yet come last, and stay until they get one.
 */
export async function listedEvents(now = new Date()) {
  await rollOver(now)
  return prisma.event.findMany({
    where: {
      OR: [{ startsAt: null }, { startsAt: { gte: listedSince(now) } }],
    },
    orderBy: [{ startsAt: { sort: 'asc', nulls: 'last' } }, { id: 'asc' }],
    include: withReplies,
  })
}

/** One event by its id, listed or long over; null when there is none. */
export const eventById = (id: number) =>
  prisma.event.findUnique({ where: { id }, include: withReplies })

/** The Discord channels events can be posted in, by name. */
export const signupChannels = () =>
  prisma.signupChannel.findMany({ orderBy: [{ name: 'asc' }, { id: 'asc' }] })

/** The raid setups officers can start an event from. */
export const raidTemplates = () =>
  prisma.raidTemplate.findMany({ orderBy: [{ id: 'asc' }] })

type Listed = Awaited<ReturnType<typeof listedEvents>>

/**
 * Events with everyone's replies, and what the viewer can answer with: what
 * the Events page and each event's own page are drawn from.
 */
export async function eventsFor(
  viewer: { id: string; officer: boolean },
  events: Listed,
) {
  const [characters, templates, channels] = await Promise.all([
    prisma.character.findMany({
      where: { memberId: viewer.id, ...IN_GUILD },
      orderBy: [{ main: 'desc' }, { name: 'asc' }],
    }),
    viewer.officer ? raidTemplates() : [],
    viewer.officer ? signupChannels() : [],
  ])
  // Officers pick rosters from the whole guild. Members are numbered rather
  // than named by their Discord id, which the page has no use for.
  const guild =
    viewer.officer && events.some((e) => raidSize(e) > 0)
      ? await prisma.character.findMany({
          where: IN_GUILD,
          orderBy: [{ name: 'asc' }],
          select: {
            id: true,
            name: true,
            level: true,
            classToken: true,
            memberId: true,
          },
        })
      : []
  const owners = new Map<string, number>()
  const owner = (memberId: string | null) => {
    if (memberId === null) return null
    if (!owners.has(memberId)) owners.set(memberId, owners.size)
    return owners.get(memberId) ?? null
  }
  const since = listedSince(new Date())
  return {
    officer: viewer.officer,
    templates,
    /** Where an event's post can go, for the event form. Officers only. */
    channels,
    guild: guild.map(({ memberId, ...c }) => ({
      ...c,
      owner: owner(memberId),
    })),
    characters: characters.map((c) => ({
      id: c.id,
      name: c.name,
      level: c.level,
      classToken: c.classToken,
    })),
    events: events.map((event) => {
      const mine = event.signups.find((s) => s.memberId === viewer.id)
      // A draft roster is the officers' business until they publish it.
      const published = event.rosterPublishedAt !== null
      const slots = viewer.officer || published ? event.slots : []
      const onRoster = new Set(slots.map((s) => s.character?.memberId))
      const myPlace = slots.find((s) => s.character?.memberId === viewer.id)
      return {
        id: event.id,
        title: event.title,
        description: event.description,
        startsAt: event.startsAt,
        /** Long enough ago that replies are no longer taken. */
        over: isOver(event, since),
        repeats: event.repeats,
        cancelled: event.cancelled,
        createdBy: event.createdBy,
        tanks: event.tanks,
        healers: event.healers,
        damage: event.damage,
        minLevel: event.minLevel,
        postInDiscord: event.postInDiscord,
        postChannelId: viewer.officer ? event.postChannelId : '',
        weekly: event.previousId !== null,
        attendanceAt: viewer.officer ? event.attendanceAt : null,
        rosterPublished: published,
        slots: slots.map((slot) => ({
          position: slot.position,
          role: slot.role,
          characterId: slot.characterId,
          guestName: slot.guestName,
          name: slot.character?.name ?? slot.guestName,
          level: slot.character?.level ?? 0,
          classToken: slot.character?.classToken ?? '',
          // Who came is the officers' record.
          attended: viewer.officer ? slot.attended : null,
          // What the player has said, for marking the unconfirmed.
          reply:
            (slot.character?.memberId &&
              event.signups.find((s) => s.memberId === slot.character?.memberId)
                ?.reply) ||
            null,
        })),
        myPlace: myPlace
          ? { position: myPlace.position, role: myPlace.role }
          : null,
        signups: event.signups.map((s) => ({
          id: s.id,
          member: s.member.name,
          owner: viewer.officer ? owner(s.memberId) : null,
          picked: onRoster.has(s.memberId),
          repliedAt: s.queuedAt,
          reply: s.reply,
          note: s.note,
          offers: s.offers.map((o) => ({
            characterId: o.characterId,
            character: o.character.name,
            level: o.character.level,
            classToken: o.character.classToken,
            role: o.role,
          })),
        })),
        mine: mine
          ? {
              id: mine.id,
              reply: mine.reply,
              note: mine.note,
              offers: mine.offers.map((o) => ({
                characterId: o.characterId,
                role: o.role,
              })),
            }
          : null,
      }
    }),
  }
}
