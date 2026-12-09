/** What the Events page, its server functions and `/events` in Discord share. */

export const ROLES = [
  { key: 'tank', label: 'Tank', plural: 'Tanks', count: 'tanks' },
  { key: 'healer', label: 'Healer', plural: 'Healers', count: 'healers' },
  { key: 'damage', label: 'Damage', plural: 'Damage', count: 'damage' },
] as const

export const REPLIES = [
  { key: 'going', label: 'Going' },
  { key: 'maybe', label: 'Maybe' },
  { key: 'out', label: 'Can’t make it' },
] as const

export type Role = (typeof ROLES)[number]['key']
export type Reply = (typeof REPLIES)[number]['key']

export const isRole = (v: unknown): v is Role => ROLES.some((r) => r.key === v)
export const isReply = (v: unknown): v is Reply =>
  REPLIES.some((r) => r.key === v)

/** How many of each role a raid needs; a role's `count` names its field. */
export type RaidSetup = { tanks: number; healers: number; damage: number }

/** The most players one raid can hold. */
export const MAX_RAID_SIZE = 40
/** How many character-and-role offers one reply can carry. */
export const MAX_OFFERS = 5

/** What stands where the time would, for an event with no date yet. */
export const NO_DATE = 'Date to be decided'

/**
 * Whether an event started long enough ago (before `since`) that replies
 * are no longer taken. One with no date yet never is.
 */
export const isOver = (event: { startsAt: Date | null }, since: Date) =>
  event.startsAt !== null && event.startsAt < since

export const raidSize = (setup: RaidSetup): number =>
  setup.tanks + setup.healers + setup.damage

/** Whether an event has a post in Discord: every raid, and any event asked to. */
export const postedInDiscord = (
  event: RaidSetup & { postInDiscord: boolean },
): boolean => raidSize(event) > 0 || event.postInDiscord

/**
 * Reads a raid setup someone typed: whole numbers, none negative, and no
 * more players than a raid holds. Returns what is wrong with it otherwise.
 */
export function readRaidSetup(v: {
  tanks?: unknown
  healers?: unknown
  damage?: unknown
  minLevel?: unknown
}): (RaidSetup & { minLevel: number }) | string {
  const count = (n: unknown) => {
    const value = Number(n ?? 0)
    return Number.isInteger(value) && value >= 0 ? value : null
  }
  const tanks = count(v.tanks)
  const healers = count(v.healers)
  const damage = count(v.damage)
  const minLevel = count(v.minLevel)
  if (tanks === null || healers === null || damage === null)
    return 'Tanks, healers and damage must be whole numbers.'
  if (minLevel === null || minLevel > 100)
    return 'The minimum level must be a whole number.'
  if (tanks + healers + damage > MAX_RAID_SIZE)
    return `A raid holds ${MAX_RAID_SIZE} players at most.`
  return { tanks, healers, damage, minLevel }
}

/** Players in one group of a raid. */
export const GROUP_SIZE = 5
/** The longest name a guest from outside the guild can be given. */
export const GUEST_NAME_MAX = 24

const ROLE_CODES: Record<string, string> = {
  tank: 'T',
  healer: 'H',
  damage: 'D',
}

/**
 * The roster as the addon reads it (addon/MankriksFluffers/Raid.lua):
 *   MF1~<event id>~<title>~<name>=<T|H|D><group>~…
 * It is pasted into the game, so it is kept short, and `~` and `=` cannot
 * appear in a title or a name.
 */
export function rosterString(
  event: { id: number; title: string },
  slots: Array<{ position: number; role: string; name: string }>,
): string {
  const plain = (s: string) => s.replace(/[~=]/g, ' ').trim()
  return [
    'MF1',
    event.id,
    plain(event.title),
    ...slots.map(
      (s) =>
        `${plain(s.name)}=${ROLE_CODES[s.role] ?? 'D'}${Math.floor(s.position / GROUP_SIZE) + 1}`,
    ),
  ].join('~')
}

/** A place in a raid roster as the roster builder holds it. */
export type Pick = {
  position: number
  role: Role
  /** A guild character, or null for a guest named in `guestName`. */
  characterId: number | null
  guestName: string
}

/**
 * A first pass at a roster: everyone who said they are going, in the order
 * they replied, in the role of their first choice, while that role still
 * has room. `placed` says whether a reply's member is on the roster already.
 */
export function autoFill<T extends { reply: string }>(
  setup: RaidSetup,
  picks: Array<Pick>,
  signups: Array<T>,
  first: (signup: T) => { characterId: number; role: Role } | undefined,
  placed: (signup: T, picks: Array<Pick>) => boolean,
): Array<Pick> {
  const filled = [...picks]
  for (const signup of signups) {
    const offer = first(signup)
    if (signup.reply !== 'going' || !offer || placed(signup, filled)) continue
    const role = ROLES.find((r) => r.key === offer.role)
    if (!role) continue
    const inRole = filled.filter((p) => p.role === offer.role).length
    if (inRole >= setup[role.count]) continue
    let position = 0
    while (filled.some((p) => p.position === position)) position++
    if (position >= raidSize(setup)) break
    filled.push({ position, guestName: '', ...offer })
  }
  return filled
}

/**
 * Who plays a picked character, as the planner numbers players; null for a
 * guest or a character nobody has claimed.
 */
type OwnerOf = (characterId: number | null) => number | null

/**
 * Puts someone in a place on the planner board: the one given, or the first
 * open one. Whoever was in that place goes back to the bench, and so does
 * any other place the same character or the same player had, so moving
 * someone and swapping to their other character are both one step. Returns
 * what is wrong when there is no place left.
 */
export function placePick(
  picks: Array<Pick>,
  who: Omit<Pick, 'position'>,
  at: number | null,
  size: number,
  ownerOf: OwnerOf,
): Array<Pick> | string {
  const owner = ownerOf(who.characterId)
  const rest = picks.filter(
    (p) =>
      !(who.characterId !== null && p.characterId === who.characterId) &&
      !(owner !== null && ownerOf(p.characterId) === owner),
  )
  let position = at
  if (position === null) {
    position = 0
    while (rest.some((p) => p.position === position)) position++
  }
  if (position < 0 || position >= size)
    return 'Every place is taken. Take someone off, or pick the place to replace.'
  return [...rest.filter((p) => p.position !== position), { ...who, position }]
}

/** Moves whoever is in one place to another; two filled places swap. */
export function movePick(
  picks: Array<Pick>,
  from: number,
  to: number,
): Array<Pick> {
  return picks.map((p) =>
    p.position === from
      ? { ...p, position: to }
      : p.position === to
        ? { ...p, position: from }
        : p,
  )
}

/** An event stays listed, and open to replies, this long after it starts. */
export const LISTED_HOURS_AFTER_START = 3

export const isTimeZone = (zone: string): boolean => {
  try {
    new Intl.DateTimeFormat('en-US', { timeZone: zone })
    return true
  } catch {
    return false
  }
}

/** How far the zone's clock is ahead of UTC at that moment, in milliseconds. */
function zoneOffset(at: Date, timeZone: string): number {
  const parts = new Intl.DateTimeFormat('en-US', {
    timeZone,
    hourCycle: 'h23',
    year: 'numeric',
    month: 'numeric',
    day: 'numeric',
    hour: 'numeric',
    minute: 'numeric',
    second: 'numeric',
  }).formatToParts(at)
  const part = (type: string) =>
    Number(parts.find((p) => p.type === type)?.value)
  const onTheClock = Date.UTC(
    part('year'),
    part('month') - 1,
    part('day'),
    part('hour'),
    part('minute'),
    part('second'),
  )
  return onTheClock - Math.floor(at.getTime() / 1000) * 1000
}

const WEEK = 7 * 24 * 60 * 60 * 1000

/**
 * The same time of day a week on, by the clock in `timeZone`: 8pm stays 8pm
 * when the clocks change in between, which seven times 24 hours would not.
 */
export function weekLater(at: Date, timeZone: string): Date {
  const plain = new Date(at.getTime() + WEEK)
  if (!isTimeZone(timeZone)) return plain
  return new Date(
    plain.getTime() + zoneOffset(at, timeZone) - zoneOffset(plain, timeZone),
  )
}
