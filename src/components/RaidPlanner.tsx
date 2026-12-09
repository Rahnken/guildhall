/**
 * The planner board officers pick a raid's roster on: the groups on the
 * left, everyone available on the right. A player is dragged onto a place,
 * onto another player to swap, or back to the right to bench them; every
 * drag can also be done by pressing, for a phone or a keyboard.
 */
import { useRouter } from '@tanstack/react-router'
import { useRef, useState, useSyncExternalStore } from 'react'

import {
  GROUP_SIZE,
  GUEST_NAME_MAX,
  ROLES,
  autoFill,
  isRole,
  movePick,
  placePick,
  raidSize,
} from '../lib/events'
import { classColor, className } from '../lib/format'
import { getLastRoster, saveRoster } from '../server/events.functions'
import { Needs } from './RaidRoster'
import { Button, ErrorText, Input, Select, cx, useAction } from './ui'
import type { KeyboardEvent, ReactNode } from 'react'
import type { Pick, Role } from '../lib/events'
import type { getEvents } from '../server/events.functions'

type Data = Awaited<ReturnType<typeof getEvents>>
type GuildEvent = Data['events'][number]
type GuildCharacter = Data['guild'][number]

/** Someone who could be put on the roster, as the right pane lists them. */
type Candidate = {
  characterId: number
  role: Role
  name: string
  level: number
  classToken: string
  /** Shown under the name: who plays it, or why it is listed. */
  detail: string
}

/** What is being dragged: a placed player, or someone from the right. */
type Dragged =
  { from: number } | { who: { characterId: number; role: Role } } | null

const heading = 'text-xs font-medium uppercase tracking-wide text-stone-500'
const tag = 'rounded bg-stone-800 px-1 text-xs text-stone-400'
const small =
  'rounded border border-stone-700 bg-stone-900 px-1 py-0.5 text-xs text-stone-200 focus:border-amber-500 focus:outline-none'
const ROLE_LETTER: Record<string, string> = {
  tank: 'T',
  healer: 'H',
  damage: 'D',
}
const roleLabel = (key: string) => ROLES.find((r) => r.key === key)?.label

const subscribe = () => () => {}

/** Pressing Enter or Space on something that is not a button. */
const onKey = (act: () => void) => (e: KeyboardEvent) => {
  if (e.key === 'Enter' || e.key === ' ') {
    e.preventDefault()
    act()
  }
}

export function RaidPlanner({
  event,
  guild,
}: {
  event: GuildEvent
  guild: Array<GuildCharacter>
}) {
  const router = useRouter()
  const { busy, error, run, setError } = useAction()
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
  /** Whether what is on the board is what is saved. */
  const [state, setState] = useState<'same' | 'changed' | 'saving' | 'saved'>(
    'same',
  )
  const [hover, setHover] = useState<number | 'bench' | null>(null)
  const [filter, setFilter] = useState({ role: '', classToken: '', search: '' })
  const [guest, setGuest] = useState({ name: '', role: 'damage' })
  // Times are in the reader's own zone, so they wait for the browser.
  const inBrowser = useSyncExternalStore(
    subscribe,
    () => true,
    () => false,
  )
  const dragged = useRef<Dragged>(null)
  // Saves of a published roster go one after another, newest wins.
  const saving = useRef<Promise<void>>(Promise.resolve())
  const latest = useRef(0)

  const published = event.rosterPublished
  const size = raidSize(event)
  const character = (id: number | null) => guild.find((c) => c.id === id)
  const ownerOf = (id: number | null) => character(id)?.owner ?? null
  const signupOf = (owner: number | null | undefined) =>
    owner == null ? undefined : event.signups.find((s) => s.owner === owner)
  /** Whether a player, known by their number, already has a place. */
  const placed = (owner: number | null, among: Array<Pick>) =>
    owner !== null && among.some((p) => ownerOf(p.characterId) === owner)

  const store = (next: Array<Pick>, publish: boolean | null) =>
    saveRoster({ data: { id: event.id, slots: next, published: publish } })

  /** A change to the board. A published roster is saved as it changes. */
  const edit = (next: Array<Pick>) => {
    setPicks(next)
    setSelected(null)
    setProblem('')
    if (!published) return setState('changed')
    const mine = ++latest.current
    setState('saving')
    setError(null)
    saving.current = saving.current.then(async () => {
      // A newer change is waiting behind this one; it carries this one too.
      if (mine !== latest.current) return
      try {
        await store(next, null)
        if (mine !== latest.current) return
        setState('saved')
        await router.invalidate()
      } catch (e) {
        setState('changed')
        setError(e instanceof Error ? e.message : String(e))
      }
    })
  }

  /** Save a draft, publish, or take a published roster back to a draft. */
  const save = (publish: boolean | null) =>
    run(async () => {
      await saving.current
      await store(picks, publish)
      await router.invalidate()
      setState('saved')
    })

  /** Puts someone in the given place, or the selected one, or the first open. */
  const place = (who: Omit<Pick, 'position'>, at: number | null = selected) => {
    const next = placePick(picks, who, at, size, ownerOf)
    if (typeof next === 'string') return setProblem(next)
    edit(next)
  }
  const remove = (position: number) =>
    edit(picks.filter((p) => p.position !== position))
  const move = (from: number, to: number) => {
    if (from !== to) edit(movePick(picks, from, to))
  }

  /** Pressing a place: selects it; with one selected already, swaps the two. */
  const press = (position: number) => {
    if (selected === null) return setSelected(position)
    if (selected === position) return setSelected(null)
    if (!picks.some((p) => p.position === selected))
      // An open place was selected, and now another place is chosen instead.
      return picks.some((p) => p.position === position)
        ? move(position, selected)
        : setSelected(position)
    move(selected, position)
  }

  const dropOn = (position: number) => {
    const d = dragged.current
    dragged.current = null
    setHover(null)
    if (!d) return
    if ('from' in d) move(d.from, position)
    else place({ ...d.who, guestName: '' }, position)
  }
  const dropOnBench = () => {
    const d = dragged.current
    dragged.current = null
    setHover(null)
    if (d && 'from' in d) remove(d.from)
  }

  // ---- The right pane: who could still be placed -------------------------

  const wanted = (c: { classToken: string }, role: string) =>
    (!filter.role || filter.role === role) &&
    (!filter.classToken || filter.classToken === c.classToken)
  const search = filter.search.trim().toLocaleLowerCase()
  const found = (...texts: Array<string>) =>
    !search || texts.some((t) => t.toLocaleLowerCase().includes(search))

  const waiting = (reply: string) =>
    event.signups
      .filter(
        (s) =>
          s.reply === reply && s.offers.length > 0 && !placed(s.owner, picks),
      )
      .map((s) => ({
        signup: s,
        offers: s.offers.flatMap((o): Array<Candidate> =>
          isRole(o.role) &&
          wanted(o, o.role) &&
          found(o.character, s.member, className(o.classToken))
            ? [
                {
                  characterId: o.characterId,
                  role: o.role,
                  name: o.character,
                  level: o.level,
                  classToken: o.classToken,
                  detail: s.member,
                },
              ]
            : [],
        ),
      }))
      .filter((s) => s.offers.length > 0)
  const bench = waiting('going')
  const maybe = waiting('maybe')

  // Everyone else in the guild, once the officer looks for someone: not
  // picked, no other character of a player who is, and not listed above.
  const offered = new Set(
    [...bench, ...maybe].flatMap((s) => s.offers.map((o) => o.characterId)),
  )
  const looking = search.length >= 2 || filter.classToken !== ''
  const OTHERS_SHOWN = 30
  const others = looking
    ? guild.filter(
        (c) =>
          !offered.has(c.id) &&
          !picks.some((p) => p.characterId === c.id) &&
          !placed(c.owner, picks) &&
          (!filter.classToken || filter.classToken === c.classToken) &&
          found(c.name, className(c.classToken)),
      )
    : []
  const otherRole: Role = isRole(filter.role) ? filter.role : 'damage'

  const classes = [...new Set(guild.map((c) => c.classToken))]
    .filter(Boolean)
    .sort((a, b) => className(a).localeCompare(className(b)))

  // ---- The left pane: the groups ----------------------------------------

  const groups = Array.from({ length: Math.ceil(size / GROUP_SIZE) }, (_, g) =>
    Array.from(
      { length: Math.min(GROUP_SIZE, size - g * GROUP_SIZE) },
      (__, i) => g * GROUP_SIZE + i,
    ),
  )
  const mix = new Map<string, number>()
  for (const p of picks) {
    const token = character(p.characterId)?.classToken ?? ''
    mix.set(token, (mix.get(token) ?? 0) + 1)
  }

  /** The roles a placed character can be given: the ones offered come first. */
  const roleChoices = (p: Pick) => {
    const offers =
      signupOf(ownerOf(p.characterId))
        ?.offers.filter((o) => o.characterId === p.characterId)
        .map((o) => o.role) ?? []
    return [
      ...ROLES.filter((r) => offers.includes(r.key)),
      ...ROLES.filter((r) => !offers.includes(r.key)),
    ].map((r) => ({ ...r, offered: offers.includes(r.key) }))
  }

  const placeRow = (position: number) => {
    const pick = picks.find((p) => p.position === position)
    const c = character(pick?.characterId ?? null)
    const name = c?.name ?? pick?.guestName ?? ''
    const reply = signupOf(c?.owner)?.reply ?? null
    const attended = pick
      ? event.slots.find(
          (s) => s.characterId !== null && s.characterId === pick.characterId,
        )?.attended
      : null
    return (
      <li
        key={position}
        draggable={pick !== undefined}
        onDragStart={(e) => {
          dragged.current = { from: position }
          e.dataTransfer.effectAllowed = 'move'
          e.dataTransfer.setData('text/plain', name)
        }}
        onDragEnd={() => {
          dragged.current = null
          setHover(null)
        }}
        onDragOver={(e) => {
          e.preventDefault()
          setHover(position)
        }}
        onDragLeave={() => setHover((h) => (h === position ? null : h))}
        onDrop={(e) => {
          e.preventDefault()
          dropOn(position)
        }}
        className={cx(
          'flex items-center gap-1.5 rounded border px-2 py-1 text-sm',
          selected === position
            ? 'border-amber-500 bg-amber-500/10'
            : hover === position
              ? 'border-sky-500 bg-sky-500/10'
              : 'border-stone-800',
          pick && 'cursor-grab',
        )}
      >
        <div
          role="button"
          tabIndex={0}
          aria-pressed={selected === position}
          aria-label={
            pick
              ? `${name}, ${roleLabel(pick.role)}, place ${position + 1}`
              : `Open place ${position + 1}`
          }
          onClick={() => press(position)}
          onKeyDown={onKey(() => press(position))}
          className="min-w-0 flex-1 rounded focus:outline-none focus-visible:ring-1 focus-visible:ring-amber-500"
        >
          {pick ? (
            <>
              <span
                className="font-medium"
                style={{ color: classColor(c?.classToken ?? '') }}
              >
                {name}
              </span>{' '}
              <span className="text-xs text-stone-500">
                {c ? `${c.level} ${className(c.classToken)}` : 'guest'}
              </span>
              {reply === 'maybe' && (
                <span className={cx(tag, 'ml-1 text-amber-300')}>maybe</span>
              )}
              {reply === 'out' && (
                <span className={cx(tag, 'ml-1 text-red-400')}>
                  can’t make it
                </span>
              )}
              {c && reply === null && (
                <span className={cx(tag, 'ml-1')}>no reply</span>
              )}
              {attended === true && (
                <span className={cx(tag, 'ml-1 text-emerald-300')}>came</span>
              )}
              {attended === false && (
                <span className={cx(tag, 'ml-1 text-red-400')}>no-show</span>
              )}
            </>
          ) : (
            <span className="text-stone-600">Open</span>
          )}
        </div>
        {pick && (
          <>
            <select
              aria-label={`Role of ${name}`}
              value={pick.role}
              className={small}
              onChange={(e) => {
                const role = e.target.value
                if (isRole(role))
                  edit(
                    picks.map((p) =>
                      p.position === position ? { ...p, role } : p,
                    ),
                  )
              }}
            >
              {roleChoices(pick).map((r) => (
                <option key={r.key} value={r.key}>
                  {r.label}
                  {r.offered ? ' ✓' : ''}
                </option>
              ))}
            </select>
            <button
              type="button"
              aria-label={`Take ${name} off the roster`}
              title="Take off the roster"
              onClick={() => remove(position)}
              className="rounded border border-red-900 px-1.5 text-sm font-bold leading-5 text-red-300 hover:bg-red-950"
            >
              ×
            </button>
          </>
        )}
      </li>
    )
  }

  const chip = (who: Candidate, extra?: ReactNode) => (
    <div
      key={`${who.characterId} ${who.role}`}
      role="button"
      tabIndex={0}
      draggable
      title={`${who.detail}. Press to place, or drag onto a place.`}
      onDragStart={(e) => {
        dragged.current = {
          who: { characterId: who.characterId, role: who.role },
        }
        e.dataTransfer.effectAllowed = 'move'
        e.dataTransfer.setData('text/plain', who.name)
      }}
      onDragEnd={() => {
        dragged.current = null
        setHover(null)
      }}
      onClick={() => place({ ...who, guestName: '' })}
      onKeyDown={onKey(() => place({ ...who, guestName: '' }))}
      className="cursor-grab rounded border border-stone-700 px-2 py-0.5 text-sm hover:bg-stone-800 focus:outline-none focus-visible:ring-1 focus-visible:ring-amber-500"
    >
      <span style={{ color: classColor(who.classToken) }}>{who.name}</span>{' '}
      <span className="text-xs text-stone-400">
        {who.level} {className(who.classToken)} · {roleLabel(who.role)}
      </span>
      {extra}
    </div>
  )

  const waitingList = (title: string, list: typeof bench) => (
    <div>
      <h5 className={heading}>
        {title} · {list.length}
      </h5>
      {list.length === 0 ? (
        <p className="text-sm text-stone-600">Nobody</p>
      ) : (
        <ul className="mt-1 space-y-1.5">
          {list.map(({ signup, offers }) => (
            <li key={signup.id}>
              <div className="flex flex-wrap items-center gap-1.5">
                {offers.map((o) => chip(o))}
              </div>
              <p className="text-xs text-stone-500">
                {signup.member}
                {inBrowser &&
                  `, since ${new Date(signup.repliedAt).toLocaleString(
                    undefined,
                    {
                      month: 'short',
                      day: 'numeric',
                      hour: 'numeric',
                      minute: '2-digit',
                    },
                  )}`}
                {signup.note && (
                  <span className="text-stone-400"> · “{signup.note}”</span>
                )}
              </p>
            </li>
          ))}
        </ul>
      )}
    </div>
  )

  return (
    <div className="space-y-3 text-sm">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h4 className={heading}>
          Roster planner ·{' '}
          {published ? (
            <span className="text-emerald-300">published</span>
          ) : (
            'draft, only officers see it'
          )}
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
            onClick={() => {
              if (
                !published ||
                window.confirm('Take everyone off the published roster?')
              )
                edit([])
            }}
          >
            Clear
          </Button>
        </div>
      </div>

      <div className="grid gap-4 lg:grid-cols-5">
        <div className="space-y-3 lg:col-span-3">
          <Needs event={event} roles={picks.map((p) => p.role)} />
          {mix.size > 0 && (
            <p className="flex flex-wrap gap-x-3 gap-y-1 text-xs">
              {[...mix.entries()]
                .sort((a, b) => b[1] - a[1])
                .map(([token, count]) => (
                  <span key={token} style={{ color: classColor(token) }}>
                    {token ? className(token) : 'Guest'} {count}
                  </span>
                ))}
            </p>
          )}
          <div className="grid gap-3 sm:grid-cols-2">
            {groups.map((positions, g) => {
              const inGroup = picks.filter((p) =>
                positions.includes(p.position),
              )
              const open = positions.length - inGroup.length
              return (
                <div key={g}>
                  <h5 className={cx(heading, 'flex justify-between gap-2')}>
                    <span>Group {g + 1}</span>
                    <span className="normal-case tracking-normal">
                      {ROLES.map((r) => {
                        const n = inGroup.filter((p) => p.role === r.key).length
                        return n > 0 ? `${n}${ROLE_LETTER[r.key]} ` : ''
                      })}
                      {open > 0 ? (
                        <span className="text-amber-300">{open} open</span>
                      ) : (
                        <span className="text-emerald-300">full</span>
                      )}
                    </span>
                  </h5>
                  <ul className="mt-1 space-y-1">{positions.map(placeRow)}</ul>
                </div>
              )
            })}
          </div>
          <p className="text-xs text-stone-500">
            Drag a player onto a place, onto another player to swap, or back to
            the right to bench them. Or press: a player on the right goes to the
            selected place, or the first open one; pressing two places swaps
            them. ✓ marks a role the player offered.
          </p>
          {problem && <p className="text-sm text-red-400">{problem}</p>}
        </div>

        <div
          onDragOver={(e) => {
            e.preventDefault()
            setHover('bench')
          }}
          onDragLeave={(e) => {
            if (!e.currentTarget.contains(e.relatedTarget as Node | null))
              setHover((h) => (h === 'bench' ? null : h))
          }}
          onDrop={(e) => {
            e.preventDefault()
            dropOnBench()
          }}
          className={cx(
            'space-y-3 rounded border p-3 lg:col-span-2',
            hover === 'bench' ? 'border-sky-500' : 'border-stone-800',
          )}
        >
          <div className="flex flex-wrap items-center gap-2">
            <Select
              aria-label="Role"
              value={filter.role}
              onChange={(e) => setFilter({ ...filter, role: e.target.value })}
            >
              <option value="">Any role</option>
              {ROLES.map((r) => (
                <option key={r.key} value={r.key}>
                  {r.label}
                </option>
              ))}
            </Select>
            <Select
              aria-label="Class"
              value={filter.classToken}
              onChange={(e) =>
                setFilter({ ...filter, classToken: e.target.value })
              }
            >
              <option value="">Any class</option>
              {classes.map((token) => (
                <option key={token} value={token}>
                  {className(token)}
                </option>
              ))}
            </Select>
            <Input
              aria-label="Search by name"
              type="search"
              value={filter.search}
              placeholder="Search the guild"
              className="min-w-32 flex-1"
              onChange={(e) => setFilter({ ...filter, search: e.target.value })}
            />
          </div>

          {waitingList('Bench', bench)}
          {waitingList('Maybe', maybe)}

          <div>
            <h5 className={heading}>
              Rest of the guild{looking && ` · ${others.length}`}
            </h5>
            {!looking ? (
              <p className="text-sm text-stone-600">
                Search by name, or pick a class, to add someone who has not
                replied.
              </p>
            ) : others.length === 0 ? (
              <p className="text-sm text-stone-600">Nobody matches</p>
            ) : (
              <div className="mt-1 flex flex-wrap gap-1.5">
                {others.slice(0, OTHERS_SHOWN).map((c) => {
                  const reply = signupOf(c.owner)?.reply
                  return chip(
                    {
                      characterId: c.id,
                      role: otherRole,
                      name: c.name,
                      level: c.level,
                      classToken: c.classToken,
                      detail:
                        reply === 'out'
                          ? 'Said they can’t make it'
                          : reply
                            ? 'Replied with another character'
                            : 'Has not replied',
                    },
                    reply === 'out' && (
                      <span className={cx(tag, 'ml-1 text-red-400')}>
                        can’t make it
                      </span>
                    ),
                  )
                })}
                {others.length > OTHERS_SHOWN && (
                  <span className="text-xs text-stone-500">
                    and {others.length - OTHERS_SHOWN} more: narrow the search
                  </span>
                )}
              </div>
            )}
          </div>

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
              className="min-w-32 flex-1"
              onChange={(e) => setGuest({ ...guest, name: e.target.value })}
            />
            <Select
              aria-label="Guest's role"
              value={guest.role}
              onChange={(e) => setGuest({ ...guest, role: e.target.value })}
            >
              {ROLES.map((r) => (
                <option key={r.key} value={r.key}>
                  {r.label}
                </option>
              ))}
            </Select>
            <Button type="submit" variant="ghost" disabled={!guest.name.trim()}>
              Add guest
            </Button>
          </form>
        </div>
      </div>

      <div className="flex flex-wrap items-center gap-2">
        {published ? (
          <>
            <span
              className={cx(
                state === 'changed' ? 'text-red-400' : 'text-emerald-300',
              )}
            >
              {state === 'saving'
                ? 'Saving…'
                : state === 'changed'
                  ? 'Not saved.'
                  : state === 'saved'
                    ? 'Saved.'
                    : 'Changes are saved as you make them.'}
            </span>
            {state === 'changed' && (
              <Button disabled={busy} onClick={() => save(null)}>
                Try again
              </Button>
            )}
            <Button variant="ghost" disabled={busy} onClick={() => save(false)}>
              Back to draft
            </Button>
          </>
        ) : (
          <>
            <Button
              variant="ghost"
              disabled={busy || state !== 'changed'}
              onClick={() => save(null)}
            >
              Save draft
            </Button>
            <Button disabled={busy} onClick={() => save(true)}>
              Publish
            </Button>
            <span
              className={
                state === 'changed' ? 'text-amber-300' : 'text-stone-500'
              }
            >
              {state === 'changed'
                ? 'Changes not saved yet.'
                : state === 'saved'
                  ? 'Draft saved.'
                  : ''}
            </span>
          </>
        )}
      </div>
      <p className="text-xs text-stone-500">
        {published
          ? 'Members see this roster, and the raid’s post in Discord follows it. Players you add, move to another role or take off are told in Discord a couple of minutes after your last change.'
          : 'Members see the roster, and who is on the bench, once it is published. Everyone picked is told in Discord, with their role and group.'}
      </p>
      <ErrorText error={error} />
    </div>
  )
}
