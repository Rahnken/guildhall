/**
 * A raid's picked roster: the read-only view everyone gets once it is
 * published, and the builder officers pick it with.
 */
import { useRouter } from '@tanstack/react-router'
import { useState } from 'react'

import {
  GROUP_SIZE,
  GUEST_NAME_MAX,
  ROLES,
  autoFill,
  isRole,
  raidSize,
  rosterString,
} from '../lib/events'
import { classColor, className } from '../lib/format'
import { getLastRoster, saveRoster } from '../server/events.functions'
import { Button, ErrorText, Input, Select, cx, useAction } from './ui'
import type { Pick } from '../lib/events'
import type { getEvents } from '../server/events.functions'

type Data = Awaited<ReturnType<typeof getEvents>>
type GuildEvent = Data['events'][number]
type Signup = GuildEvent['signups'][number]
type GuildCharacter = Data['guild'][number]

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
function Needs({ event, roles }: { event: GuildEvent; roles: Array<string> }) {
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
  selected,
  onSelect,
}: {
  event: GuildEvent
  filled: Array<Shown>
  selected?: number | null
  /** Given when places can be clicked, in the builder. */
  onSelect?: (position: number) => void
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
                  {onSelect ? (
                    <button
                      type="button"
                      aria-pressed={selected === position}
                      onClick={() => onSelect(position)}
                      className={cx(
                        'w-full rounded border px-2 py-1 text-left',
                        selected === position
                          ? 'border-amber-500 bg-amber-500/10'
                          : 'border-stone-800 hover:bg-stone-800',
                      )}
                    >
                      {body}
                    </button>
                  ) : (
                    body
                  )}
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

/** Where officers pick who is in, in which role and which group. */
export function RosterBuilder({
  event,
  guild,
  onDone,
}: {
  event: GuildEvent
  guild: Array<GuildCharacter>
  onDone: () => void
}) {
  const router = useRouter()
  const { busy, error, run } = useAction()
  const [picks, setPicks] = useState<Array<Pick>>(() =>
    event.slots.flatMap((s) =>
      isRole(s.role)
        ? [
            {
              position: s.position,
              role: s.role,
              characterId: s.characterId,
              guestName: s.guestName,
            },
          ]
        : [],
    ),
  )
  const [selected, setSelected] = useState<number | null>(null)
  const [problem, setProblem] = useState('')
  const [saved, setSaved] = useState(false)
  const [other, setOther] = useState({ characterId: '', role: 'damage' })
  const [guest, setGuest] = useState({ name: '', role: 'damage' })

  const size = raidSize(event)
  const character = (id: number | null) => guild.find((c) => c.id === id)
  const signupOf = (owner: number | null | undefined) =>
    owner == null ? undefined : event.signups.find((s) => s.owner === owner)
  /** Whether a player, known by their number, already has a place. */
  const placed = (owner: number | null, among: Array<Pick>) =>
    owner !== null &&
    among.some((p) => character(p.characterId)?.owner === owner)
  const edit = (next: Array<Pick>) => {
    setPicks(next)
    setSelected(null)
    setProblem('')
    setSaved(false)
  }

  /** Puts someone in the selected place, or the first open one. */
  const place = (who: Omit<Pick, 'position'>) => {
    const owner = character(who.characterId)?.owner ?? null
    // Moving someone already picked, or swapping to their other character.
    const rest = picks.filter(
      (p) =>
        !(who.characterId !== null && p.characterId === who.characterId) &&
        !(owner !== null && character(p.characterId)?.owner === owner),
    )
    let position = selected
    if (position === null) {
      position = 0
      while (rest.some((p) => p.position === position)) position++
    }
    if (position >= size) {
      setProblem('Every place is taken. Select one to replace who is in it.')
      return
    }
    edit([...rest.filter((p) => p.position !== position), { ...who, position }])
  }

  /** Selects a place; with one selected already, swaps the two. */
  const select = (position: number) => {
    if (selected === null) return setSelected(position)
    if (selected === position) return setSelected(null)
    edit(
      picks.map((p) =>
        p.position === selected
          ? { ...p, position }
          : p.position === position
            ? { ...p, position: selected }
            : p,
      ),
    )
  }

  const filled: Array<Shown> = picks.map((p) => {
    const c = character(p.characterId)
    return {
      position: p.position,
      role: p.role,
      name: c?.name ?? p.guestName,
      level: c?.level ?? 0,
      classToken: c?.classToken ?? '',
      guest: p.characterId === null,
      reply: signupOf(c?.owner)?.reply ?? null,
    }
  })
  const waiting = (reply: string) =>
    event.signups.filter(
      (s) =>
        s.reply === reply && s.offers.length > 0 && !placed(s.owner, picks),
    )
  // Guild characters to add by hand: nobody picked, and no other character
  // of a player who is.
  const others = guild.filter(
    (c) =>
      !picks.some((p) => p.characterId === c.id) && !placed(c.owner, picks),
  )

  const save = (published: boolean | null) =>
    run(async () => {
      await saveRoster({ data: { id: event.id, slots: picks, published } })
      await router.invalidate()
      if (published === null) setSaved(true)
      else onDone()
    })

  const offerButtons = (signup: Signup) => (
    <li key={signup.id} className="flex flex-wrap items-center gap-1.5">
      {signup.offers.map((o) => (
        <Button
          key={`${o.characterId} ${o.role}`}
          variant="ghost"
          className="!px-2 !py-0.5"
          title={`Level ${o.level} ${className(o.classToken)}, played by ${signup.member}`}
          onClick={() =>
            isRole(o.role) &&
            place({ characterId: o.characterId, role: o.role, guestName: '' })
          }
        >
          <span style={{ color: classColor(o.classToken) }}>{o.character}</span>{' '}
          {o.level} · {roleLabel(o.role)}
        </Button>
      ))}
      <span className="text-xs text-stone-500">
        since{' '}
        {new Date(signup.repliedAt).toLocaleString(undefined, {
          month: 'short',
          day: 'numeric',
          hour: 'numeric',
          minute: '2-digit',
        })}
      </span>
      {signup.note && <span className="text-stone-400">“{signup.note}”</span>}
    </li>
  )

  const roleSelect = (value: string, set: (role: string) => void) => (
    <Select
      aria-label="Role"
      value={value}
      onChange={(e) => set(e.target.value)}
    >
      {ROLES.map((r) => (
        <option key={r.key} value={r.key}>
          {r.label}
        </option>
      ))}
    </Select>
  )

  return (
    <div className="mt-4 space-y-4 border-t border-stone-800 pt-3 text-sm">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h4 className={heading}>
          Pick the roster ·{' '}
          {event.rosterPublished ? 'published' : 'draft, only officers see it'}
        </h4>
        <div className="flex flex-wrap gap-2">
          <Button
            variant="ghost"
            disabled={busy}
            title="Everyone going, in the order they replied, in their first choice of role"
            onClick={() =>
              edit(
                autoFill(
                  event,
                  picks,
                  event.signups,
                  (s) => {
                    const first = s.offers.at(0)
                    return first && isRole(first.role)
                      ? { characterId: first.characterId, role: first.role }
                      : undefined
                  },
                  (s, among) => placed(s.owner, among),
                ),
              )
            }
          >
            Auto-fill
          </Button>
          {event.weekly && (
            <Button
              variant="ghost"
              disabled={busy}
              onClick={() =>
                run(async () => {
                  const last = await getLastRoster({ data: { id: event.id } })
                  if (last.length === 0)
                    throw new Error('Last week had no roster to copy.')
                  edit(
                    last.flatMap((s) =>
                      isRole(s.role) ? [{ ...s, role: s.role }] : [],
                    ),
                  )
                })
              }
            >
              Copy last week’s roster
            </Button>
          )}
          <Button
            variant="ghost"
            disabled={busy || picks.length === 0}
            onClick={() => edit([])}
          >
            Clear
          </Button>
        </div>
      </div>

      <Needs event={event} roles={picks.map((p) => p.role)} />
      <Groups
        event={event}
        filled={filled}
        selected={selected}
        onSelect={select}
      />
      <p className="text-xs text-stone-500">
        Press someone below to put them in the first open place. To choose the
        place, select it first; selecting a second place swaps the two.
        {selected !== null && picks.some((p) => p.position === selected) && (
          <>
            {' '}
            <button
              type="button"
              className="text-red-400 hover:underline"
              onClick={() => edit(picks.filter((p) => p.position !== selected))}
            >
              Take the selected player off the roster
            </button>
          </>
        )}
      </p>
      {problem && <p className="text-sm text-red-400">{problem}</p>}

      {(['going', 'maybe'] as const).map((reply) => {
        const list = waiting(reply)
        return (
          <div key={reply}>
            <h5 className={heading}>
              {reply === 'going' ? 'Bench' : 'Maybe'} · {list.length}
            </h5>
            {list.length === 0 ? (
              <p className="text-stone-600">Nobody</p>
            ) : (
              <ul className="mt-1 space-y-1">{list.map(offerButtons)}</ul>
            )}
          </div>
        )
      })}

      <div className="flex flex-wrap items-end gap-x-6 gap-y-3">
        <form
          className="flex flex-wrap items-center gap-2"
          onSubmit={(e) => {
            e.preventDefault()
            if (!other.characterId || !isRole(other.role)) return
            place({
              characterId: Number(other.characterId),
              role: other.role,
              guestName: '',
            })
            setOther({ ...other, characterId: '' })
          }}
        >
          <Select
            aria-label="Someone who has not replied"
            value={other.characterId}
            onChange={(e) =>
              setOther({ ...other, characterId: e.target.value })
            }
          >
            <option value="">Someone who has not replied…</option>
            {others.map((c) => (
              <option key={c.id} value={c.id}>
                {c.name} ({c.level} {className(c.classToken)})
              </option>
            ))}
          </Select>
          {roleSelect(other.role, (role) => setOther({ ...other, role }))}
          <Button type="submit" variant="ghost" disabled={!other.characterId}>
            Add
          </Button>
        </form>
        <form
          className="flex flex-wrap items-center gap-2"
          onSubmit={(e) => {
            e.preventDefault()
            const name = guest.name.trim()
            if (!name || !isRole(guest.role)) return
            place({ characterId: null, role: guest.role, guestName: name })
            setGuest({ ...guest, name: '' })
          }}
        >
          <Input
            aria-label="Guest name"
            value={guest.name}
            maxLength={GUEST_NAME_MAX}
            placeholder="Guest from outside the guild"
            className="w-56"
            onChange={(e) => setGuest({ ...guest, name: e.target.value })}
          />
          {roleSelect(guest.role, (role) => setGuest({ ...guest, role }))}
          <Button type="submit" variant="ghost" disabled={!guest.name.trim()}>
            Add guest
          </Button>
        </form>
      </div>

      <div className="flex flex-wrap items-center gap-2">
        <Button disabled={busy} onClick={() => save(null)}>
          {event.rosterPublished ? 'Save changes' : 'Save draft'}
        </Button>
        <Button variant="ghost" disabled={busy} onClick={() => save(true)}>
          {event.rosterPublished ? 'Save and close' : 'Publish'}
        </Button>
        {event.rosterPublished && (
          <Button variant="ghost" disabled={busy} onClick={() => save(false)}>
            Back to draft
          </Button>
        )}
        <Button variant="ghost" disabled={busy} onClick={onDone}>
          Close
        </Button>
        {saved && <span className="text-emerald-300">Saved.</span>}
      </div>
      <p className="text-xs text-stone-500">
        {event.rosterPublished
          ? 'Members see this roster. Changes show once saved.'
          : 'Members see the roster, and who is on the bench, once it is published.'}
      </p>
      <ErrorText error={error} />
    </div>
  )
}
