/**
 * The guild data that travels from the game to the site. The companion addon
 * writes it to SavedVariables; the sync script (or the officers' upload page)
 * turns that file into a Snapshot and sends it to the server, which checks it
 * again with parseSnapshot before storing anything.
 */
import { PROFESSIONS } from './crafting'
import { savedData } from './wow/addon'

export type RosterMember = {
  name: string
  rank: string
  rankIndex: number
  level: number
  classToken: string
  zone: string
  note: string
  online: boolean
  lastOnlineHours: number | null
}

export type BankTabSnapshot = {
  index: number
  name: string
  /** Unix seconds. */
  scannedAt: number
  items: Array<{ slot: number; itemId: number; name: string; count: number }>
}

export type Snapshot = {
  guild: { name: string; realm: string; faction: string }
  /** Null when the addon has only seen the bank so far. */
  roster: {
    /** Unix seconds. */
    capturedAt: number
    capturedBy: string
    members: Array<RosterMember>
    /** The guild's message of the day; null from an addon that does not send it. */
    motd: string | null
  } | null
  bank: {
    /** Copper. */
    money: number | null
    tabCount: number | null
    tabs: Array<BankTabSnapshot>
  }
  /** Who the addon saw in the group at each raid it had a roster for. */
  raids: Array<RaidAttendance>
  /** The game's guild profession list; null when the addon has not read it. */
  professions: GuildProfessions | null
  /** Recipe lists heard on the guild's addon channel. */
  heard: Array<HeardRecipes>
}

/**
 * Every guild character's professions and levels, as the game lists them
 * for any member. It is always the whole list: a character missing under a
 * profession in `listed` does not have that profession.
 */
export type GuildProfessions = {
  /** Unix seconds. */
  capturedAt: number
  capturedBy: string
  /** The professions the list covered. */
  listed: Array<string>
  members: Array<{ name: string; profession: string; skill: number }>
}

/**
 * One character's profession as the uploader's addon heard it on the guild's
 * addon channel: from OneForAll (recipes only), or from that character's own
 * copy of this addon (the level as well).
 */
export type HeardRecipes = {
  name: string
  profession: string
  /**
   * Unix seconds. From OneForAll, when the uploader's addon heard the list;
   * from this addon, when the sender's copy read the profession.
   */
  heardAt: number
  from: 'oneforall' | 'guildhall'
  spellIds: Array<number>
  /** Recipes the game named by the item they make. Only from this addon. */
  itemIds: Array<number>
  /** 0 when not given: OneForAll sends no level. */
  skill: number
  max: number
}

export type RaidAttendance = {
  /** The event's id on the site, from the roster string. */
  eventId: number
  /** Unix seconds: when someone was last noted. */
  recordedAt: number
  seen: Array<string>
}

const MAX_MEMBERS = 2000
const MAX_TABS = 20
const MAX_ITEMS = 200
const MAX_RAIDS = 50
const MAX_SEEN = 200
const MAX_PROFESSION_ROWS = 8000
const MAX_HEARD = 4000
const MAX_RECIPES = 1500

type Loose = Record<string, unknown>

const record = (v: unknown): Loose =>
  typeof v === 'object' && v !== null && !Array.isArray(v) ? (v as Loose) : {}

/** A Lua list arrives as an array, or as an object when it has gaps. */
const list = (v: unknown): Array<unknown> =>
  Array.isArray(v) ? v : Object.values(record(v))

const text = (v: unknown, max = 200): string =>
  typeof v === 'string' ? v.trim().slice(0, max) : ''

const whole = (v: unknown): number | null =>
  typeof v === 'number' && Number.isFinite(v) && v >= 0 ? Math.floor(v) : null

/** Checks untrusted input and returns a clean Snapshot, or throws. */
export function parseSnapshot(input: unknown): Snapshot {
  const raw = record(input)
  const guild = record(raw.guild)
  const name = text(guild.name)
  const realm = text(guild.realm)
  // The realm can be blank: the Forever client does not always report one.
  if (!name) throw new Error('Snapshot has no guild name')

  let roster: Snapshot['roster'] = null
  const rawRoster = record(raw.roster)
  const capturedAt = whole(rawRoster.capturedAt)
  if (capturedAt) {
    const seen = new Set<string>()
    const members: Array<RosterMember> = []
    for (const entry of list(rawRoster.members).slice(0, MAX_MEMBERS)) {
      const m = record(entry)
      const memberName = text(m.name, 60)
      if (!memberName || seen.has(memberName)) continue
      seen.add(memberName)
      members.push({
        name: memberName,
        rank: text(m.rank, 60),
        rankIndex: whole(m.rankIndex) ?? 0,
        level: whole(m.level) ?? 0,
        classToken: text(m.classToken, 30).toUpperCase(),
        zone: text(m.zone, 80),
        note: text(m.note, 120),
        online: m.online === true,
        lastOnlineHours: m.online === true ? null : whole(m.lastOnlineHours),
      })
    }
    if (members.length === 0) throw new Error('Snapshot roster is empty')
    roster = {
      capturedAt,
      capturedBy: text(rawRoster.capturedBy, 60),
      members,
      motd:
        typeof rawRoster.motd === 'string' ? text(rawRoster.motd, 500) : null,
    }
  }

  const rawBank = record(raw.bank)
  const tabs: Array<BankTabSnapshot> = []
  for (const entry of list(rawBank.tabs).slice(0, MAX_TABS)) {
    const t = record(entry)
    const index = whole(t.index)
    const scannedAt = whole(t.scannedAt)
    if (!index || !scannedAt) continue
    const items = []
    for (const rawItem of list(t.items).slice(0, MAX_ITEMS)) {
      const item = record(rawItem)
      const slot = whole(item.slot)
      const itemId = whole(item.itemId)
      if (!slot || !itemId) continue
      items.push({
        slot,
        itemId,
        name: text(item.name, 120) || `Item ${itemId}`,
        count: whole(item.count) || 1,
      })
    }
    tabs.push({
      index,
      name: text(t.name, 60) || `Tab ${index}`,
      scannedAt,
      items,
    })
  }

  let professions: Snapshot['professions'] = null
  const rawProfessions = record(raw.professions)
  const professionsAt = whole(rawProfessions.capturedAt)
  if (professionsAt) {
    const listed = [
      ...new Set(list(rawProfessions.listed).map((n) => text(n, 30))),
    ].filter((n) => PROFESSIONS.includes(n))
    const seen = new Set<string>()
    const members: GuildProfessions['members'] = []
    for (const entry of list(rawProfessions.members).slice(
      0,
      MAX_PROFESSION_ROWS,
    )) {
      const m = record(entry)
      const memberName = text(m.name, 60)
      const profession = text(m.profession, 30)
      const key = `${memberName}\t${profession}`
      if (!memberName || !listed.includes(profession) || seen.has(key)) continue
      seen.add(key)
      members.push({ name: memberName, profession, skill: whole(m.skill) ?? 0 })
    }
    if (listed.length > 0)
      professions = {
        capturedAt: professionsAt,
        capturedBy: text(rawProfessions.capturedBy, 60),
        listed,
        members,
      }
  }

  const heard: Array<HeardRecipes> = []
  for (const entry of list(raw.heard).slice(0, MAX_HEARD)) {
    const h = record(entry)
    const heardName = text(h.name, 60)
    const profession = text(h.profession, 30)
    const heardAt = whole(h.heardAt)
    if (!heardName || !PROFESSIONS.includes(profession) || !heardAt) continue
    if (h.from !== 'oneforall' && h.from !== 'guildhall') continue
    const ids = (value: unknown) => [
      ...new Set(
        list(value)
          .slice(0, MAX_RECIPES)
          .flatMap((id) => whole(id) || []),
      ),
    ]
    const ours = h.from === 'guildhall'
    heard.push({
      name: heardName,
      profession,
      heardAt,
      from: h.from,
      spellIds: ids(h.spellIds),
      itemIds: ours ? ids(h.itemIds) : [],
      skill: ours ? Math.min(whole(h.skill) ?? 0, 9999) : 0,
      max: ours ? Math.min(whole(h.max) ?? 0, 9999) : 0,
    })
  }

  if (!roster && tabs.length === 0 && !professions && heard.length === 0)
    throw new Error('Snapshot has no roster, bank tabs or professions')

  const raids: Array<RaidAttendance> = []
  for (const entry of list(raw.raids).slice(0, MAX_RAIDS)) {
    const r = record(entry)
    const eventId = whole(r.eventId)
    const recordedAt = whole(r.recordedAt)
    if (!eventId || !recordedAt) continue
    const seen = list(r.seen)
      .slice(0, MAX_SEEN)
      .map((n) => text(n, 60))
      .filter(Boolean)
    raids.push({ eventId, recordedAt, seen })
  }

  return {
    guild: { name, realm, faction: text(guild.faction, 20) },
    roster,
    bank: {
      money: whole(rawBank.money),
      tabCount: whole(rawBank.tabCount),
      tabs,
    },
    raids,
    professions,
    heard,
  }
}

/**
 * Reads the addon's SavedVariables file (MankriksFluffers.lua). One snapshot per
 * guild the account has characters in, most recently captured first; guilds
 * with nothing usable are left out.
 */
export function snapshotsFromSavedVariables(source: string): Array<Snapshot> {
  const db = savedData(source)
  const found: Array<Snapshot> = []
  for (const entry of Object.values(record(db.guilds))) {
    const g = record(entry)
    const bank = record(g.bank)
    try {
      found.push(
        parseSnapshot({
          guild: { name: g.name, realm: g.realm, faction: g.faction },
          roster: {
            capturedAt: g.rosterAt,
            capturedBy: g.rosterBy,
            motd: g.motd,
            members: list(g.roster).map((raw) => {
              const m = record(raw)
              return { ...m, classToken: m.class }
            }),
          },
          bank: {
            money: bank.money,
            tabCount: bank.tabCount,
            tabs: list(bank.tabs).map((raw) => {
              const t = record(raw)
              return {
                ...t,
                items: list(t.items).map((rawItem) => {
                  const item = record(rawItem)
                  return { ...item, itemId: item.id }
                }),
              }
            }),
          },
          professions: {
            capturedAt: record(g.professions).at,
            capturedBy: record(g.professions).by,
            listed: list(record(g.professions).listed),
            members: list(record(g.professions).members),
          },
          // Saved as heard["Name"]["Alchemy"] = { from, at, recipes = { ids } },
          // and from this addon's copies also { skill, max, items = { ids } }.
          heard: Object.entries(record(g.heard)).flatMap(([name, byName]) =>
            Object.entries(record(byName)).map(([profession, rawHeard]) => {
              const h = record(rawHeard)
              return {
                name,
                profession,
                heardAt: h.at,
                from: h.from,
                spellIds: list(h.recipes),
                itemIds: list(h.items),
                skill: h.skill,
                max: h.max,
              }
            }),
          ),
          // seen is a set in Lua: { ["Rahn Ken"] = true }.
          raids: list(g.raids).map((raw) => {
            const r = record(raw)
            return {
              eventId: r.id,
              recordedAt: r.at,
              seen: Object.keys(record(r.seen)),
            }
          }),
        }),
      )
    } catch {
      // A guild record with nothing captured yet.
    }
  }
  return found.sort((a, b) => latest(b) - latest(a))
}

/** When a snapshot's newest piece of data was captured, in Unix seconds. */
export const latest = (s: Snapshot): number =>
  Math.max(
    s.roster?.capturedAt ?? 0,
    s.professions?.capturedAt ?? 0,
    ...s.bank.tabs.map((t) => t.scannedAt),
    ...s.heard.map((h) => h.heardAt),
  )

export const describe = (s: Snapshot): string =>
  `${s.guild.name}${s.guild.realm ? ` (${s.guild.realm})` : ''}: ` +
  (s.roster ? `${s.roster.members.length} members` : 'no roster') +
  `, ${s.bank.tabs.length} bank tab${s.bank.tabs.length === 1 ? '' : 's'}` +
  (s.raids.length > 0
    ? `, attendance for ${s.raids.length} raid${s.raids.length === 1 ? '' : 's'}`
    : '') +
  (s.professions
    ? `, ${s.professions.members.length} guild profession entries`
    : '') +
  (s.heard.length > 0
    ? `, recipes heard from ${new Set(s.heard.map((h) => h.name)).size} character${new Set(s.heard.map((h) => h.name)).size === 1 ? '' : 's'}`
    : '')
