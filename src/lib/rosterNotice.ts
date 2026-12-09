/**
 * What picked players are told in Discord about a raid's roster: a line each
 * when it is published, and afterwards a line for anyone added, given
 * another role or character, or taken off (src/server/raids.server.ts).
 */
import { GROUP_SIZE, ROLES } from './events'

/** One place on a roster, as a player was told about it. */
export type Place = {
  /** The player when the character is claimed, else the character or guest. */
  key: string
  /** A Discord user id, or null when there is nobody to mention. */
  memberId: string | null
  name: string
  role: string
  /** Counted from 1. */
  group: number
}

export function rosterPlaces(
  slots: Array<{
    position: number
    role: string
    guestName: string
    characterId: number | null
    character: { name: string; memberId: string | null } | null
  }>,
): Array<Place> {
  return slots.map((s) => ({
    key: s.character?.memberId
      ? `m:${s.character.memberId}`
      : s.characterId !== null
        ? `c:${s.characterId}`
        : `g:${s.guestName}`,
    memberId: s.character?.memberId ?? null,
    name: s.character?.name ?? `${s.guestName} (guest)`,
    role: s.role,
    group: Math.floor(s.position / GROUP_SIZE) + 1,
  }))
}

/** Reads back what was stored; anything unreadable counts as nothing told. */
export function readPlaces(stored: string): Array<Place> {
  try {
    const list: unknown = JSON.parse(stored || '[]')
    return Array.isArray(list)
      ? list.filter(
          (p): p is Place =>
            typeof p === 'object' &&
            p !== null &&
            typeof (p as Place).key === 'string' &&
            typeof (p as Place).name === 'string',
        )
      : []
  } catch {
    return []
  }
}

/**
 * Who has news since they were last told. Moving to another group alone is
 * not news; another role or another character is.
 */
export function rosterChanges(told: Array<Place>, now: Array<Place>) {
  const before = new Map(told.map((p) => [p.key, p]))
  const after = new Map(now.map((p) => [p.key, p]))
  return {
    added: now.filter((p) => !before.has(p.key)),
    changed: now.filter((p) => {
      const was = before.get(p.key)
      return was !== undefined && (was.role !== p.role || was.name !== p.name)
    }),
    removed: told.filter((p) => !after.has(p.key)),
  }
}

/** Discord ids only: local development signs in as a member called "dev". */
const mentionable = (id: string | null): id is string => /^\d+$/.test(id ?? '')

const role = (key: string) =>
  ROLES.find((r) => r.key === key)?.label.toLowerCase() ?? key

/** "<@id> · **Name**, healer, group 2", or without the mention. */
const spot = (p: Place) =>
  `${mentionable(p.memberId) ? `<@${p.memberId}> · ` : ''}**${p.name}**, ${role(p.role)}, group ${p.group}`

/** `at` is the start in Unix seconds; Discord shows it in each reader's zone. */
/** "It starts …", in each reader's own time zone; '' with no date yet. */
const starts = (event: { startsAt: Date | null }, lead: string) => {
  if (!event.startsAt) return ''
  const at = Math.floor(event.startsAt.getTime() / 1000)
  return `${lead} <t:${at}:F> (<t:${at}:R>)`
}

export type Notice = { content: string; users: Array<string> }

/** Lines under a heading, split so no message passes Discord's length limit. */
function messages(
  heading: string,
  lines: Array<[Place, string]>,
): Array<Notice> {
  const out: Array<Notice> = []
  let content = heading
  let users: Array<string> = []
  for (const [place, line] of lines) {
    if (content.length + line.length + 1 > 1800) {
      out.push({ content, users })
      content = ''
      users = []
    }
    content += (content ? '\n' : '') + line
    if (mentionable(place.memberId)) users.push(place.memberId)
  }
  out.push({ content, users })
  return out
}

/** The roster is out: everyone picked, with their character, role and group. */
export function publishedNotice(
  event: { title: string; startsAt: Date | null },
  places: Array<Place>,
): Array<Notice> {
  const when = starts(event, ' It starts')
  return messages(
    `**The roster for ${event.title} is out.**${when && `${when}.`}` +
      (places.length === 0 ? '\nNobody is picked yet.' : ''),
    places.map((p) => [p, spot(p)]),
  )
}

/** News for the players whose place changed; none when nothing did. */
export function changedNotice(
  event: { title: string; startsAt: Date | null },
  told: Array<Place>,
  now: Array<Place>,
): Array<Notice> {
  const { added, changed, removed } = rosterChanges(told, now)
  const lines: Array<[Place, string]> = [
    ...added.map((p): [Place, string] => [p, `${spot(p)}: you are in.`]),
    ...changed.map((p): [Place, string] => [
      p,
      `${spot(p)}: your place changed.`,
    ]),
    ...removed.map((p): [Place, string] => [
      p,
      `${mentionable(p.memberId) ? `<@${p.memberId}> · ` : ''}**${p.name}**: off the roster for now.`,
    ]),
  ]
  if (lines.length === 0) return []
  return messages(
    `**Roster change for ${event.title}**${starts(event, ', which starts')}.`,
    lines,
  )
}
