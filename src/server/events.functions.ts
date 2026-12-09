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
import { rosterPlaces } from '#/lib/rosterNotice'
import { IN_GUILD } from './characters.server'
import { config } from './config.server'
import {
  eventById,
  eventsFor,
  listedEvents,
  raidTemplates,
  signupChannels,
} from './events.server'
import {
  Refused,
  announceRoster,
  answerEvent,
  raidSettings,
  readChannel,
  removeRaidPost,
  announceDate,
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

/** The Events page: everything still to come or only just started. */
export const getEvents = createServerFn({ method: 'GET' }).handler(async () =>
  eventsFor(requireMember(), await listedEvents()),
)

/**
 * One event's own page, in the shape of the Events page with that event
 * alone; `events` is empty when there is no such event. An event that is
 * over can still be read here.
 */
export const getEvent = createServerFn({ method: 'GET' })
  .validator(eventId)
  .handler(async ({ data }) => {
    const viewer = requireMember()
    const event = await eventById(data.id)
    return eventsFor(viewer, event ? [event] : [])
  })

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

/** A Discord channel id someone pasted, or '' for none. */
function readChannelId(v: unknown): string {
  const id = text(v, 30)
  if (id && !/^\d{15,25}$/.test(id))
    throw new Error(
      'The channel id is a long number: right-click the channel in Discord and choose Copy Channel ID.',
    )
  return id
}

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
    // No date at all is an event to see who is interested first.
    const startsAt =
      d.startsAt == null
        ? null
        : new Date(typeof d.startsAt === 'string' ? d.startsAt : '')
    if (startsAt && Number.isNaN(startsAt.getTime()))
      throw new Error('Pick a date and time, or say it is not decided yet.')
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
      // There is no "a week later" without a date.
      repeats: d.repeats === true && startsAt !== null,
      postInDiscord: d.postInDiscord === true,
      postChannelId: readChannelId(d.postChannelId),
    }
  })
  .handler(async ({ data }) => {
    const viewer = requireOfficer()
    const { id, ...fields } = data
    if (
      fields.postChannelId &&
      !(await prisma.signupChannel.findUnique({
        where: { id: fields.postChannelId },
      }))
    )
      throw new Error('Pick one of the channels on the Settings page.')
    if (id === null) {
      if (fields.startsAt && fields.startsAt < new Date())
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
        ...(before.startsAt?.getTime() === fields.startsAt?.getTime()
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
    // The date is decided: those who were interested are told.
    if (before.startsAt === null && fields.startsAt) void announceDate(id)
    else void syncRaidPost(id)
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
    const before = await prisma.rosterSlot.findMany({
      where: { eventId: event.id },
      include: { character: true },
    })
    const came = new Map(
      before.map((slot) => [slot.characterId, slot.attended]),
    )
    const wasPublished = event.rosterPublishedAt !== null
    const staysPublished = wasPublished && data.published !== false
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
      prisma.event.update({
        where: { id: event.id },
        data: {
          ...(data.published === null
            ? {}
            : {
                rosterPublishedAt: data.published
                  ? (event.rosterPublishedAt ?? new Date())
                  : null,
              }),
          // A change to a published roster: the players it touches are
          // told once the board has been left alone for a few minutes
          // (raidTick). A roster published before players were told one
          // by one starts from how it stood.
          ...(staysPublished
            ? {
                rosterChangedAt: new Date(),
                ...(event.rosterTold === ''
                  ? { rosterTold: JSON.stringify(rosterPlaces(before)) }
                  : {}),
              }
            : { rosterChangedAt: null }),
        },
      }),
    ])
    // Publishing tells everyone picked, a line each.
    if (data.published === true && !wasPublished) void announceRoster(event.id)
    else void syncRaidPost(event.id)
  })

/** Where events are posted in Discord, and whether the bot is set up to. */
export const getRaidSettings = createServerFn({ method: 'GET' }).handler(
  async () => {
    requireOfficer()
    const [settings, channels] = await Promise.all([
      raidSettings(),
      signupChannels(),
    ])
    return {
      channelId: settings.channelId,
      eventChannelId: settings.eventChannelId,
      reminderMinutes: settings.reminderMinutes,
      channels,
      botReady: config.discord.botToken !== '',
    }
  },
)

export const saveRaidSettings = createServerFn({ method: 'POST' })
  .validator((data: unknown) => {
    const d = record(data)
    const reminderMinutes = Number(d.reminderMinutes ?? 0)
    if (
      !Number.isInteger(reminderMinutes) ||
      reminderMinutes < 0 ||
      reminderMinutes > 24 * 60
    )
      throw new Error('The reminder is a whole number of minutes, up to a day.')
    return {
      channelId: readChannelId(d.channelId),
      eventChannelId: readChannelId(d.eventChannelId),
      reminderMinutes,
    }
  })
  .handler(async ({ data }) => {
    requireOfficer()
    const listed = new Set((await signupChannels()).map((c) => c.id))
    for (const id of [data.channelId, data.eventChannelId])
      if (id && !listed.has(id))
        throw new Error('Add the channel to the list first.')
    await prisma.raidSettings.upsert({
      where: { id: 1 },
      create: { id: 1, ...data },
      update: data,
    })
  })

/**
 * Puts a Discord channel on the list events can be posted in. The bot looks
 * it up first, so a voice channel or one it cannot see is refused here
 * rather than failing quietly at the first post.
 */
export const addSignupChannel = createServerFn({ method: 'POST' })
  .validator((data: unknown) => {
    const id = readChannelId(record(data).id)
    if (!id) throw new Error('Paste the channel’s id.')
    return { id }
  })
  .handler(async ({ data }) => {
    requireOfficer()
    let name: string
    try {
      name = await readChannel(data.id)
    } catch (error) {
      // Words meant for the officer who asked.
      if (error instanceof Refused) throw new Error(error.message)
      throw error
    }
    await prisma.signupChannel.upsert({
      where: { id: data.id },
      create: { id: data.id, name },
      update: { name },
    })
    // The first channel added is where everything goes until told otherwise.
    const settings = await raidSettings()
    if (!settings.channelId)
      await prisma.raidSettings.upsert({
        where: { id: 1 },
        create: { id: 1, channelId: data.id },
        update: { channelId: data.id },
      })
    return { name }
  })

/**
 * Takes a channel off the list. Events that were to be posted there go back
 * to the usual channel for their kind; posts already made stay where they are.
 */
export const removeSignupChannel = createServerFn({ method: 'POST' })
  .validator((data: unknown) => ({ id: text(record(data).id, 30) }))
  .handler(async ({ data }) => {
    requireOfficer()
    await prisma.$transaction([
      prisma.signupChannel.deleteMany({ where: { id: data.id } }),
      prisma.raidSettings.updateMany({
        where: { channelId: data.id },
        data: { channelId: '' },
      }),
      prisma.raidSettings.updateMany({
        where: { eventChannelId: data.id },
        data: { eventChannelId: '' },
      }),
      prisma.event.updateMany({
        where: { postChannelId: data.id },
        data: { postChannelId: '' },
      }),
    ])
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
