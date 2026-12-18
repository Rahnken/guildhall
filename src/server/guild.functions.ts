import { createServerFn } from '@tanstack/react-start'

import { prisma } from '#/db'
import { cleanColor } from '#/lib/theme'
import {
  IN_GUILD,
  KEEP_LEAVERS_DAYS,
  claim,
  makeMain,
  release,
} from './characters.server'
import { config } from './config.server'
import { recipeBySpell, recipeIcon } from './crafting.server'
import { listedEvents } from './events.server'
import { IngestRefused, ingest, summarize } from './ingest.server'
import { getViewer, requireMember, requireOfficer } from './session.server'

/** What every page needs: the guild's public details and who is signed in. */
export const getSite = createServerFn({ method: 'GET' }).handler(async () => {
  // Officers' saved settings win; the environment only fills in before then.
  const saved = await prisma.siteSettings.findUnique({ where: { id: 1 } })
  return {
    name: saved?.name ?? config.guildName,
    description: saved?.description ?? config.tagline,
    inviteUrl: saved?.inviteUrl ?? config.inviteUrl,
    colors: {
      background: saved?.colorBackground ?? '',
      border: saved?.colorBorder ?? '',
      emblem: saved?.colorEmblem ?? '',
    },
    viewer: getViewer(),
    /** Local development only: sign-in skips Discord, as either role. */
    devLogin: config.devLogin,
  }
})

const INVITE = /^https:\/\/(discord\.gg|discord\.com\/invite)\/[\w-]+$/

/** The Settings page: what the public page says about the guild. */
export const saveSettings = createServerFn({ method: 'POST' })
  .validator((data: unknown) => {
    const input = (data ?? {}) as Record<string, unknown>
    const text = (v: unknown) => (typeof v === 'string' ? v.trim() : '')
    const name = text(input.name)
    const description = text(input.description).replace(/\r\n/g, '\n')
    const inviteUrl = text(input.inviteUrl)
    if (!name) throw new Error('The guild needs a name.')
    if (name.length > 60) throw new Error('Keep the name under 60 characters.')
    if (description.length > 2000)
      throw new Error('Keep the description under 2,000 characters.')
    if (inviteUrl && !INVITE.test(inviteUrl))
      throw new Error(
        'The invite must be a Discord invite link, like https://discord.gg/abc123.',
      )
    const colors = (input.colors ?? {}) as Record<string, unknown>
    return {
      name,
      description,
      inviteUrl,
      // Anything that is not "#rrggbb" becomes "", the site's own colour.
      colorBackground: cleanColor(colors.background),
      colorBorder: cleanColor(colors.border),
      colorEmblem: cleanColor(colors.emblem),
    }
  })
  .handler(async ({ data }) => {
    requireOfficer()
    await prisma.siteSettings.upsert({
      where: { id: 1 },
      create: { id: 1, ...data },
      update: data,
    })
  })

/** The guild's name in game, which uploads are checked against; '' before the first upload. */
export const getGameName = createServerFn({ method: 'GET' }).handler(
  async () => {
    requireOfficer()
    const guild = await prisma.guild.findUnique({ where: { id: 1 } })
    return guild?.name ?? ''
  },
)

/**
 * Sets the guild's name in game by hand, for a rename the site did not
 * notice by itself (ingest.server.ts). The public name follows unless
 * officers had written their own.
 */
export const saveGameName = createServerFn({ method: 'POST' })
  .validator((data: unknown) => {
    const input = (data ?? {}) as Record<string, unknown>
    const name = typeof input.name === 'string' ? input.name.trim() : ''
    if (!name) throw new Error('Type the guild’s name as it is in game.')
    if (name.length > 60) throw new Error('Keep the name under 60 characters.')
    return { name }
  })
  .handler(async ({ data }) => {
    requireOfficer()
    await prisma.$transaction(async (tx) => {
      const guild = await tx.guild.findUnique({ where: { id: 1 } })
      if (guild && guild.name !== data.name)
        await tx.siteSettings.updateMany({
          where: { id: 1, name: guild.name },
          data: { name: data.name },
        })
      await tx.guild.upsert({
        where: { id: 1 },
        create: { id: 1, name: data.name, realm: '' },
        update: { name: data.name },
      })
    })
  })

export const getOverview = createServerFn({ method: 'GET' }).handler(
  async () => {
    const viewer = requireMember()
    const [guild, characters, tabs, waiting, events] = await Promise.all([
      prisma.guild.findUnique({ where: { id: 1 } }),
      prisma.character.findMany({
        where: IN_GUILD,
        select: { name: true, level: true, classToken: true, online: true },
        orderBy: [{ level: 'desc' }, { name: 'asc' }],
      }),
      prisma.bankTab.count(),
      // Crafting requests nobody has taken yet, newest first.
      prisma.craftRequest.findMany({
        where: { status: 'open' },
        orderBy: { createdAt: 'desc' },
        include: { requester: true },
      }),
      listedEvents(),
    ])
    const next = events.find(
      (e) => !e.cancelled && e.startsAt && e.startsAt > new Date(),
    )
    const byClass = new Map<string, number>()
    for (const c of characters)
      byClass.set(c.classToken, (byClass.get(c.classToken) ?? 0) + 1)
    return {
      rosterAt: guild?.rosterAt ?? null,
      /** The guild's message of the day in game; empty when there is none. */
      motd: guild?.motd ?? '',
      /** The next thing planned, if anything is. */
      nextEvent: next?.startsAt
        ? {
            id: next.id,
            title: next.title,
            startsAt: next.startsAt,
            going: next.signups.filter((s) => s.reply === 'going').length,
            /** The viewer's own answer: going, maybe, out, or null. */
            reply:
              next.signups.find((s) => s.memberId === viewer.id)?.reply ?? null,
          }
        : null,
      /** The server's clock, so "12 min ago" reads the same on both sides. */
      now: Date.now(),
      members: characters.length,
      /** Who was online when the roster was saved, highest level first. */
      online: characters.filter((c) => c.online),
      classes: [...byClass]
        .map(([classToken, count]) => ({ classToken, count }))
        .sort((a, b) => b.count - a.count),
      top: characters.slice(0, 10),
      bankTabs: tabs,
      openRequests: waiting.length,
      /** The newest few, for the home page. */
      requests: waiting.slice(0, 8).flatMap((request) => {
        const recipe = recipeBySpell.get(request.spellId)
        return recipe
          ? {
              id: request.id,
              name: recipe.name,
              profession: recipe.profession,
              icon: recipeIcon(recipe),
              quantity: request.quantity,
              requester: request.requester.name,
            }
          : []
      }),
    }
  },
)

export const getRoster = createServerFn({ method: 'GET' }).handler(async () => {
  const viewer = requireMember()
  const [guild, rows] = await Promise.all([
    prisma.guild.findUnique({ where: { id: 1 } }),
    prisma.character.findMany({
      where: IN_GUILD,
      orderBy: [{ rankIndex: 'asc' }, { level: 'desc' }, { name: 'asc' }],
      include: { member: true },
    }),
  ])
  const mains = new Map<string, string>()
  for (const c of rows) if (c.memberId && c.main) mains.set(c.memberId, c.name)
  const characters = rows.map(({ member, memberId, ...c }) => ({
    ...c,
    /** Who claimed it, by their Discord name. */
    player: member?.name ?? null,
    mine: memberId === viewer.id,
    /** The player's main, when this character is one of their alts. */
    altOf: memberId && !c.main ? (mains.get(memberId) ?? null) : null,
  }))
  // `now` is the server's clock, so the page's first render agrees with it.
  return {
    rosterAt: guild?.rosterAt ?? null,
    now: new Date(),
    characters,
  }
})

const characterId = (data: unknown) => {
  const id = (data as { id?: unknown } | null)?.id
  if (typeof id !== 'number' || !Number.isInteger(id))
    throw new Error('Which character?')
  return { id }
}

/** Says a character is yours; see characters.server.ts. */
export const claimCharacter = createServerFn({ method: 'POST' })
  .validator(characterId)
  .handler(async ({ data }) => {
    const viewer = requireMember()
    await claim({ id: viewer.id, name: viewer.name }, data.id)
  })

/** Gives a character up. Officers can do this to anyone's claim. */
export const releaseCharacter = createServerFn({ method: 'POST' })
  .validator(characterId)
  .handler(async ({ data }) => {
    const viewer = requireMember()
    await release({ id: viewer.id, name: viewer.name }, data.id, viewer.officer)
  })

/** Makes one of your characters your main; the rest become alts. */
export const setMain = createServerFn({ method: 'POST' })
  .validator(characterId)
  .handler(async ({ data }) => {
    const viewer = requireMember()
    await makeMain({ id: viewer.id, name: viewer.name }, data.id)
  })

/**
 * The "My characters" page: the viewer's characters, the unclaimed ones
 * they could add, and for officers every claim, to remove a wrong one.
 */
export const getMyCharactersPage = createServerFn({ method: 'GET' }).handler(
  async () => {
    const viewer = requireMember()
    const rows = await prisma.character.findMany({
      orderBy: { name: 'asc' },
      include: { member: true },
    })
    const brief = (c: (typeof rows)[number]) => ({
      id: c.id,
      name: c.name,
      level: c.level,
      classToken: c.classToken,
      rank: c.rank,
      main: c.main,
      /** Set for a character kept after leaving the guild. */
      leftAt: c.leftAt,
      /** When it will be forgotten. */
      keptUntil: c.leftAt
        ? new Date(c.leftAt.getTime() + KEEP_LEAVERS_DAYS * 24 * 60 * 60 * 1000)
        : null,
    })
    return {
      mine: rows
        .filter((c) => c.memberId === viewer.id)
        .sort((a, b) => Number(b.main) - Number(a.main))
        .map(brief),
      unclaimed: rows.filter((c) => !c.memberId && !c.leftAt).map(brief),
      claims: viewer.officer
        ? rows
            .filter((c) => c.memberId && c.memberId !== viewer.id)
            .map((c) => ({ ...brief(c), player: c.member?.name ?? '' }))
        : [],
    }
  },
)

export const getBank = createServerFn({ method: 'GET' }).handler(async () => {
  requireMember()
  const [guild, tabs] = await Promise.all([
    prisma.guild.findUnique({ where: { id: 1 } }),
    prisma.bankTab.findMany({
      orderBy: { index: 'asc' },
      include: { items: { orderBy: { slot: 'asc' } } },
    }),
  ])
  return {
    copper: guild?.bankCopper != null ? Number(guild.bankCopper) : null,
    tabs,
  }
})

export const getSyncLog = createServerFn({ method: 'GET' }).handler(
  async () => {
    requireOfficer()
    return prisma.syncLog.findMany({ orderBy: { id: 'desc' }, take: 20 })
  },
)

/** The officers' upload page: same path as the sync script, signed in instead. */
export const uploadSnapshot = createServerFn({ method: 'POST' })
  .validator((data: unknown) => data)
  .handler(async ({ data }) => {
    const viewer = requireOfficer()
    try {
      return {
        ok: true as const,
        summary: summarize(await ingest(data, viewer.name)),
      }
    } catch (error) {
      if (error instanceof IngestRefused)
        return { ok: false as const, summary: error.message }
      throw error
    }
  })
