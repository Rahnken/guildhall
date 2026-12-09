/**
 * A raid's picked roster as everyone sees it once it is published. Officers
 * pick it on the planner board (RaidPlanner.tsx).
 */
import { useState } from 'react'

import { GROUP_SIZE, ROLES, raidSize, rosterString } from '../lib/events'
import { classColor, className } from '../lib/format'
import { Button, cx } from './ui'
import type { getEvents } from '../server/events.functions'

type Data = Awaited<ReturnType<typeof getEvents>>
type GuildEvent = Data['events'][number]

/** A filled place as it is drawn. */
type Shown = {
  position: number
  role: string
  name: string
  level: number
  classToken: string
  guest: boolean
  /** What the player has said about the event, if anything. */
  reply: string | null
  /** Whether the leader's addon saw them there; null when not known. */
  attended?: boolean | null
}

const heading = 'text-xs font-medium uppercase tracking-wide text-stone-500'
const tag = 'rounded bg-stone-800 px-1 text-xs text-stone-400'
const roleLabel = (key: string) => ROLES.find((r) => r.key === key)?.label

/** How many of each role are picked, against how many the raid needs. */
export function Needs({
  event,
  roles,
}: {
  event: GuildEvent
  roles: Array<string>
}) {
  return (
    <p className="text-sm text-stone-400">
      {ROLES.map((role) => {
        const have = roles.filter((r) => r === role.key).length
        const need = event[role.count]
        return (
          <span
            key={role.key}
            className={cx('mr-4', have === need && 'text-emerald-300')}
          >
            {role.plural} {have} of {need}
          </span>
        )
      })}
    </p>
  )
}

/** The raid's places in groups of five; open ones are shown as open. */
function Groups({
  event,
  filled,
}: {
  event: GuildEvent
  filled: Array<Shown>
}) {
  const size = raidSize(event)
  const groups = Array.from({ length: Math.ceil(size / GROUP_SIZE) }, (_, g) =>
    Array.from(
      { length: Math.min(GROUP_SIZE, size - g * GROUP_SIZE) },
      (__, i) => g * GROUP_SIZE + i,
    ),
  )
  return (
    <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
      {groups.map((positions, g) => (
        <div key={g}>
          <h5 className={heading}>Group {g + 1}</h5>
          <ul className="mt-1 space-y-1">
            {positions.map((position) => {
              const slot = filled.find((s) => s.position === position)
              const body = slot ? (
                <>
                  <span
                    style={{ color: classColor(slot.classToken) }}
                    title={
                      slot.guest
                        ? 'From outside the guild'
                        : `Level ${slot.level} ${className(slot.classToken)}`
                    }
                  >
                    {slot.name}
                  </span>
                  <span className="text-stone-500">
                    {' '}
                    {roleLabel(slot.role)}
                  </span>
                  {slot.guest && <span className={cx(tag, 'ml-1')}>guest</span>}
                  {slot.reply === 'maybe' && (
                    <span className={cx(tag, 'ml-1 text-amber-300')}>
                      maybe
                    </span>
                  )}
                  {!slot.guest && slot.reply === null && (
                    <span className={cx(tag, 'ml-1')}>no reply</span>
                  )}
                  {slot.attended === true && (
                    <span className={cx(tag, 'ml-1 text-emerald-300')}>
                      came
                    </span>
                  )}
                  {slot.attended === false && (
                    <span className={cx(tag, 'ml-1 text-red-400')}>
                      no-show
                    </span>
                  )}
                </>
              ) : (
                <span className="text-stone-600">Open</span>
              )
              return (
                <li key={position} className="text-sm">
                  {body}
                </li>
              )
            })}
          </ul>
        </div>
      ))}
    </div>
  )
}

/** The roster as saved, for everyone who may see it. */
export function RosterView({ event }: { event: GuildEvent }) {
  const filled = event.slots.map((s) => ({
    ...s,
    guest: s.characterId === null,
  }))
  return (
    <div className="space-y-3">
      <Needs event={event} roles={filled.map((s) => s.role)} />
      <Groups event={event} filled={filled} />
      {event.attendanceAt && (
        <p className="text-xs text-stone-500">
          Who came was noted by the raid leader’s addon. Only officers see it.
        </p>
      )}
    </div>
  )
}

/**
 * Copies the roster as the string the addon takes: paste it into the window
 * that /gh raid opens in game.
 */
export function CopyRosterString({ event }: { event: GuildEvent }) {
  const [copied, setCopied] = useState(false)
  if (event.slots.length === 0) return null
  return (
    <Button
      variant="ghost"
      title="For the addon: paste it into the window /gh raid opens in game"
      onClick={() => {
        void navigator.clipboard
          .writeText(rosterString(event, event.slots))
          .then(() => {
            setCopied(true)
            setTimeout(() => setCopied(false), 2000)
          })
      }}
    >
      {copied ? 'Copied' : 'Copy roster string'}
    </Button>
  )
}
