/**
 * The Events page: officers set events up, some of them raids with a setup
 * of roles to fill, and members answer with the characters and roles they
 * could bring, in order of preference.
 */
import { createServerFn } from '@tanstack/react-start'

import { prisma } from '#/db'
import {
  GUEST_NAME_MAX,
  MAX_OFFERS,
  isReply,
  isRole,
  isTimeZone,
  raidSize,
  readRaidSetup,
} from '#/lib/events'
import { IN_GUILD } from './characters.server'
import { config } from './config.server'
import { listedEvents } from './events.server'
import {
  announceRoster,
  answerEvent,
  raidSettings,
  removeRaidPost,
  syncRaidPost,
  withdrawAnswer,
} from './raids.server'
import { requireMember, requireOfficer } from './session.server'

type Loose = Record<string, unknown>
const record = (v: unknown): Loose =>
  typeof v === 'object' && v !== null ? (v as Loose) : {}
const text = (v: unknown, max: number): string =>
  typeof v === 'string' ? v.trim().replace(/\s+/g, ' ').slice(0, max) : ''

const eventId = (data: unknown) => {
  const id = Number(record(data).id)
  if (!Number.isInteger(id)) throw new Error('Which event?')
  return { id }
}

/** Listed events with everyone's replies, and what the viewer can answer with. */
export const getEvents = createServerFn({ method: 'GET' }).handler(async () => {
  const viewer = requireMember()
  const [events, characters, templates] = await Promise.all([
    listedEvents(),
    prisma.character.findMany({
      where: { memberId: viewer.id, ...IN_GUILD },
      orderBy: [{ main: 'desc' }, { name: 'asc' }],
    }),
    viewer.officer ? raidTemplates() : [],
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
  return {
    officer: viewer.officer,
    templates,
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
        repeats: event.repeats,
        cancelled: event.cancelled,
        createdBy: event.createdBy,
        tanks: event.tanks,
        healers: event.healers,
        damage: event.damage,
        minLevel: event.minLevel,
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
})

const raidTemplates = () =>
  prisma.raidTemplate.findMany({ orderBy: [{ id: 'asc' }] })

/** The raid setups officers can start an event from. */
export const getRaidTemplates = createServerFn({ method: 'GET' }).handler(
  () => {
    requireOfficer()
    return raidTemplates()
  },
)

/** Adds a raid template, or changes one when given its id. Officers only. */
export const saveRaidTemplate = createServerFn({ method: 'POST' })
  .validator((data: unknown) => {
    const d = record(data)
    const name = text(d.name, 40)
    if (!name) throw new Error('The template needs a name.')
    const setup = readRaidSetup(d)
    if (typeof setup === 'string') throw new Error(setup)
    if (raidSize(setup) === 0)
      throw new Error('A raid needs at least one player.')
    return { id: d.id == null ? null : Number(d.id), name, ...setup }
  })
  .handler(async ({ data }) => {
    requireOfficer()
    const { id, ...fields } = data
    if (id === null) {
      await prisma.raidTemplate.create({ data: fields })
      return
    }
    const { count } = await prisma.raidTemplate.updateMany({
      where: { id },
      data: fields,
    })
    if (count === 0) throw new Error('That template is gone.')
  })

/** Removes a raid template. Events made from it keep their setup. */
export const deleteRaidTemplate = createServerFn({ method: 'POST' })
  .validator(eventId)
  .handler(async ({ data }) => {
    requireOfficer()
    await prisma.raidTemplate.deleteMany({ where: { id: data.id } })
  })

/** Creates an event, or changes one when given its id. Officers only. */
export const saveEvent = createServerFn({ method: 'POST' })
  .validator((data: unknown) => {
    const d = record(data)
    const title = text(d.title, 80)
    if (!title) throw new Error('The event needs a name.')
    const description =
      typeof d.description === 'string'
        ? d.description.trim().replace(/\r\n/g, '\n').slice(0, 1000)
        : ''
    const startsAt = new Date(typeof d.startsAt === 'string' ? d.startsAt : '')
    if (Number.isNaN(startsAt.getTime()))
      throw new Error('Pick a date and time.')
    const timeZone = text(d.timeZone, 60)
    // No setup, or one with nobody in it, makes a plain event.
    const setup = readRaidSetup(record(d.raid))
    if (typeof setup === 'string') throw new Error(setup)
    return {
      ...(raidSize(setup) > 0
        ? setup
        : { tanks: 0, healers: 0, damage: 0, minLevel: 0 }),
      id: d.id == null ? null : Number(d.id),
      title,
      description,
      startsAt,
      timeZone: isTimeZone(timeZone) ? timeZone : 'UTC',
      repeats: d.repeats === true,
    }
  })
  .handler(async ({ data }) => {
    const viewer = requireOfficer()
    const { id, ...fields } = data
    if (id === null) {
      if (fields.startsAt < new Date())
        throw new Error('That time has already passed.')
      const event = await prisma.event.create({
        data: { ...fields, createdBy: viewer.name },
      })
      void syncRaidPost(event.id)
      return { id: event.id }
    }
    const before = await prisma.event.findUnique({ where: { id } })
    if (!before) throw new Error('That event is gone.')
    await prisma.event.update({
      where: { id },
      data: {
        ...fields,
        // A new time gets its own reminder.
        ...(before.startsAt.getTime() === fields.startsAt.getTime()
          ? {}
          : { reminderSentAt: null }),
      },
    })
    // A smaller raid, or no raid at all, has no room for the last places.
    await prisma.rosterSlot.deleteMany({
      where: { eventId: id, position: { gte: raidSize(fields) } },
    })
    if (raidSize(fields) === 0)
      await prisma.event.updateMany({
        where: { id },
        data: { rosterPublishedAt: null },
      })
    void syncRaidPost(id)
    return { id }
  })

/** Calls an event off, or back on. Replies are kept either way. */
export const cancelEvent = createServerFn({ method: 'POST' })
  .validator((data: unknown) => ({
    ...eventId(data),
    cancelled: record(data).cancelled !== false,
  }))
  .handler(async ({ data }) => {
    requireOfficer()
    const { count } = await prisma.event.updateMany({
      where: { id: data.id },
      data: { cancelled: data.cancelled },
    })
    if (count === 0) throw new Error('That event is gone.')
    void syncRaidPost(data.id)
  })

/** Removes an event and its replies. A weekly one stops repeating. */
export const deleteEvent = createServerFn({ method: 'POST' })
  .validator(eventId)
  .handler(async ({ data }) => {
    requireOfficer()
    const event = await prisma.event.findUnique({ where: { id: data.id } })
    await prisma.event.deleteMany({ where: { id: data.id } })
    if (event) void removeRaidPost(event)
  })

/**
 * A member's answer to an event; answering again replaces it. Going and
 * maybe come with what they could bring, first choice first.
 */
export const respondToEvent = createServerFn({ method: 'POST' })
  .validator((data: unknown) => {
    const d = record(data)
    if (!isReply(d.reply)) throw new Error('Going, maybe, or can’t make it?')
    const offers = (Array.isArray(d.offers) ? d.offers : []).map((v) => {
      const { characterId, role } = record(v)
      if (!Number.isInteger(characterId)) throw new Error('Pick a character.')
      if (!isRole(role)) throw new Error('Pick a role.')
      return { characterId: characterId as number, role }
    })
    if (d.reply !== 'out') {
      if (offers.length === 0) throw new Error('Pick a character and a role.')
      if (offers.length > MAX_OFFERS)
        throw new Error(`${MAX_OFFERS} options at most.`)
      const seen = new Set(offers.map((o) => `${o.characterId} ${o.role}`))
      if (seen.size < offers.length)
        throw new Error('The same character and role is listed twice.')
    }
    return {
      ...eventId(data),
      reply: d.reply,
      // Not coming needs no character.
      offers: d.reply === 'out' ? [] : offers,
      note: text(d.note, 200),
    }
  })
  .handler(async ({ data }) => {
    const { id, ...answer } = data
    await answerEvent(requireMember(), { eventId: id, ...answer })
  })

/** Takes the viewer's answer back, as if they had never replied. */
export const withdrawFromEvent = createServerFn({ method: 'POST' })
  .validator(eventId)
  .handler(({ data }) => withdrawAnswer(requireMember(), data.id))

/**
 * Replaces a raid's roster with the places an officer picked, and can
 * publish it or take it back to a draft at the same time.
 */
export const saveRoster = createServerFn({ method: 'POST' })
  .validator((data: unknown) => {
    const d = record(data)
    const slots = (Array.isArray(d.slots) ? d.slots : []).map((v) => {
      const { position, role, characterId, guestName } = record(v)
      if (!Number.isInteger(position) || !isRole(role))
        throw new Error('That roster cannot be read.')
      const guest = text(guestName, GUEST_NAME_MAX)
      if (characterId == null && !guest)
        throw new Error('A guest needs a name.')
      if (characterId != null && !Number.isInteger(characterId))
        throw new Error('That roster cannot be read.')
      return {
        position: position as number,
        role,
        characterId: characterId == null ? null : (characterId as number),
        guestName: characterId == null ? guest : '',
      }
    })
    return {
      ...eventId(data),
      slots,
      published: typeof d.published === 'boolean' ? d.published : null,
    }
  })
  .handler(async ({ data }) => {
    requireOfficer()
    const event = await prisma.event.findUnique({ where: { id: data.id } })
    if (!event) throw new Error('That event is gone.')
    const size = raidSize(event)
    if (size === 0) throw new Error('That event is not a raid.')

    const positions = new Set(data.slots.map((s) => s.position))
    if (
      positions.size < data.slots.length ||
      data.slots.some((s) => s.position < 0 || s.position >= size)
    )
      throw new Error('Two picks are in the same place, or outside the raid.')
    const ids = data.slots.flatMap((s) => s.characterId ?? [])
    const characters = await prisma.character.findMany({
      where: { id: { in: ids }, ...IN_GUILD },
    })
    if (characters.length < new Set(ids).size)
      throw new Error(
        'Someone picked has left the guild. Reload and try again.',
      )
    if (new Set(ids).size < ids.length)
      throw new Error('The same character is picked twice.')
    const members = characters.flatMap((c) => c.memberId ?? [])
    if (new Set(members).size < members.length)
      throw new Error('Two characters of the same player are picked.')

    // Who came is kept for anyone still on the roster after the change.
    const came = new Map(
      (await prisma.rosterSlot.findMany({ where: { eventId: event.id } })).map(
        (slot) => [slot.characterId, slot.attended],
      ),
    )
    await prisma.$transaction([
      prisma.rosterSlot.deleteMany({ where: { eventId: event.id } }),
      prisma.rosterSlot.createMany({
        data: data.slots.map((slot) => ({
          ...slot,
          eventId: event.id,
          attended:
            slot.characterId === null
              ? null
              : (came.get(slot.characterId) ?? null),
        })),
      }),
      ...(data.published === null
        ? []
        : [
            prisma.event.update({
              where: { id: event.id },
              data: {
                rosterPublishedAt: data.published
                  ? (event.rosterPublishedAt ?? new Date())
                  : null,
              },
            }),
          ]),
    ])
    // Only the first publishing tells everyone picked; later changes just
    // show in the post.
    if (data.published === true && event.rosterPublishedAt === null)
      void announceRoster(event.id)
    else void syncRaidPost(event.id)
  })

/** Where raids are posted in Discord, and whether the bot is set up to. */
export const getRaidSettings = createServerFn({ method: 'GET' }).handler(
  async () => {
    requireOfficer()
    const { channelId, reminderMinutes } = await raidSettings()
    return {
      channelId,
      reminderMinutes,
      botReady: config.discord.botToken !== '',
    }
  },
)

export const saveRaidSettings = createServerFn({ method: 'POST' })
  .validator((data: unknown) => {
    const d = record(data)
    const channelId = text(d.channelId, 30)
    if (channelId && !/^\d{15,25}$/.test(channelId))
      throw new Error(
        'The channel id is a long number: right-click the channel in Discord and choose Copy Channel ID.',
      )
    const reminderMinutes = Number(d.reminderMinutes ?? 0)
    if (
      !Number.isInteger(reminderMinutes) ||
      reminderMinutes < 0 ||
      reminderMinutes > 24 * 60
    )
      throw new Error('The reminder is a whole number of minutes, up to a day.')
    return { channelId, reminderMinutes }
  })
  .handler(async ({ data }) => {
    requireOfficer()
    await prisma.raidSettings.upsert({
      where: { id: 1 },
      create: { id: 1, ...data },
      update: data,
    })
  })

/**
 * Last week's roster of a weekly raid, for the builder to start from:
 * everyone on it who is still in the guild and has not said they can't
 * make it this week, and the guests. Nothing is saved.
 */
export const getLastRoster = createServerFn({ method: 'POST' })
  .validator(eventId)
  .handler(async ({ data }) => {
    requireOfficer()
    const event = await prisma.event.findUnique({
      where: { id: data.id },
      include: { signups: { where: { reply: 'out' } } },
    })
    if (!event) throw new Error('That event is gone.')
    if (event.previousId === null)
      throw new Error('There is no earlier week to copy from.')
    const out = new Set(event.signups.map((s) => s.memberId))
    const slots = await prisma.rosterSlot.findMany({
      where: { eventId: event.previousId, position: { lt: raidSize(event) } },
      include: { character: true },
      orderBy: { position: 'asc' },
    })
    return slots
      .filter((s) => !s.character?.memberId || !out.has(s.character.memberId))
      .map((s) => ({
        position: s.position,
        role: s.role,
        characterId: s.characterId,
        guestName: s.guestName,
      }))
  })
