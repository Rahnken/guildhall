/**
 * One event as a card: what it is and when, the replies or the published
 * roster, and the viewer's own answer. Shared by the Events page and each
 * event's own page.
 */
import { Link, useRouter } from '@tanstack/react-router'
import { useState, useSyncExternalStore } from 'react'

import {
  GROUP_SIZE,
  MAX_OFFERS,
  NO_DATE,
  REPLIES,
  ROLES,
  raidSize,
} from '../lib/events'
import { classColor, className } from '../lib/format'
import {
  cancelEvent,
  deleteEvent,
  respondToEvent,
  saveEvent,
  withdrawFromEvent,
} from '../server/events.functions'
import { CopyRosterString, RosterView } from './RaidRoster'
import { Button, Card, ErrorText, Input, Select, cx, useAction } from './ui'
import type { ReactNode } from 'react'
import type { getEvents } from '../server/events.functions'

export type Data = Awaited<ReturnType<typeof getEvents>>
export type GuildEvent = Data['events'][number]
type Signup = GuildEvent['signups'][number]
type Character = Data['characters'][number]
type Template = Data['templates'][number]
type Channel = Data['channels'][number]

/** A channel as officers know it: "#raid-signups", or its id when unnamed. */
export const channelLabel = (c: Channel) => (c.name ? `#${c.name}` : c.id)

const label = 'mb-1 block text-sm font-medium text-stone-300'
const hint = 'mt-1 text-xs text-stone-500'
const badge = 'rounded px-1.5 text-xs'

const subscribe = () => () => {}
/**
 * False on the server and until the browser takes the page over. Times are
 * written in UTC until then, and in the visitor's own time zone after.
 */
const useInBrowser = () =>
  useSyncExternalStore(
    subscribe,
    () => true,
    () => false,
  )

const startText = (date: Date | string | null, inBrowser: boolean) =>
  date === null
    ? NO_DATE
    : new Date(date).toLocaleString(inBrowser ? undefined : 'en-CA', {
        weekday: 'long',
        month: 'long',
        day: 'numeric',
        hour: 'numeric',
        minute: '2-digit',
        timeZoneName: 'short',
        ...(inBrowser ? {} : { timeZone: 'UTC' }),
      })

/** When someone gave their answer, short: "Dec 6, 9:35 PM". */
const repliedText = (date: Date | string, inBrowser: boolean) =>
  new Date(date).toLocaleString(inBrowser ? undefined : 'en-CA', {
    month: 'short',
    day: 'numeric',
    hour: 'numeric',
    minute: '2-digit',
    ...(inBrowser ? {} : { timeZone: 'UTC', timeZoneName: 'short' }),
  })

/** A date as `<input type="datetime-local">` wants it: local, to the minute. */
const toInputValue = (date: Date | string) => {
  const d = new Date(date)
  return new Date(d.getTime() - d.getTimezoneOffset() * 60000)
    .toISOString()
    .slice(0, 16)
}

const SETUP_FIELDS = [
  ...ROLES.map((r) => ({ key: r.count, label: r.plural })),
  { key: 'minLevel', label: 'Minimum level' },
] as const
type SetupText = Record<(typeof SETUP_FIELDS)[number]['key'], string>

const setupText = (from?: {
  tanks: number
  healers: number
  damage: number
  minLevel: number
}): SetupText => ({
  tanks: String(from?.tanks ?? 0),
  healers: String(from?.healers ?? 0),
  damage: String(from?.damage ?? 0),
  minLevel: String(from?.minLevel ?? 0),
})

const setupSummary = (t: { tanks: number; healers: number; damage: number }) =>
  `${t.tanks} tanks, ${t.healers} healers, ${t.damage} damage`

export function EventForm({
  event,
  templates,
  channels,
  onDone,
}: {
  event?: GuildEvent
  templates: Array<Template>
  channels: Array<Channel>
  onDone: () => void
}) {
  const router = useRouter()
  const { busy, error, run } = useAction()
  const [title, setTitle] = useState(event?.title ?? '')
  const [description, setDescription] = useState(event?.description ?? '')
  const [startsAt, setStartsAt] = useState(
    event?.startsAt ? toInputValue(event.startsAt) : '',
  )
  const [undecided, setUndecided] = useState(
    event ? event.startsAt === null : false,
  )
  const [repeats, setRepeats] = useState(event?.repeats ?? false)
  const [postInDiscord, setPostInDiscord] = useState(
    event?.postInDiscord ?? false,
  )
  const [postChannelId, setPostChannelId] = useState(event?.postChannelId ?? '')
  // 'none' for a plain event, 'own' for numbers typed here, or a template id.
  const [from, setFrom] = useState(
    event && raidSize(event) > 0 ? 'own' : 'none',
  )
  const [setup, setSetup] = useState(() => setupText(event))
  const players = SETUP_FIELDS.slice(0, 3).reduce(
    (sum, f) => sum + (Number(setup[f.key]) || 0),
    0,
  )

  const save = () =>
    run(async () => {
      const at = undecided ? null : new Date(startsAt)
      if (at && Number.isNaN(at.getTime()))
        throw new Error('Pick a date and time.')
      await saveEvent({
        data: {
          id: event?.id ?? null,
          title,
          description,
          startsAt: at ? at.toISOString() : null,
          timeZone: Intl.DateTimeFormat().resolvedOptions().timeZone,
          repeats: repeats && !undecided,
          postInDiscord,
          postChannelId,
          raid: from === 'none' ? null : setup,
        },
      })
      await router.invalidate()
      onDone()
    })

  const id = (name: string) => `event-${event?.id ?? 'new'}-${name}`

  return (
    <form
      className="max-w-2xl space-y-4"
      onSubmit={(e) => {
        e.preventDefault()
        void save()
      }}
    >
      <div>
        <label htmlFor={id('title')} className={label}>
          Name
        </label>
        <Input
          id={id('title')}
          value={title}
          maxLength={80}
          required
          placeholder="Raid night"
          onChange={(e) => setTitle(e.target.value)}
          className="w-full"
        />
      </div>
      <div>
        <label htmlFor={id('starts')} className={label}>
          Starts
        </label>
        <Input
          id={id('starts')}
          type="datetime-local"
          value={undecided ? '' : startsAt}
          required={!undecided}
          disabled={undecided}
          onChange={(e) => setStartsAt(e.target.value)}
        />
        <p className={hint}>
          In your own time zone. Everyone else sees it in theirs.
        </p>
        <label className="mt-2 flex items-center gap-2 text-sm text-stone-200">
          <input
            type="checkbox"
            checked={undecided}
            onChange={(e) => setUndecided(e.target.checked)}
          />
          Date not decided yet
        </label>
        <p className={hint}>
          To see who is interested first. The event stays listed until you give
          it a date, and everyone who said going or maybe is then told in
          Discord, if it has a post there.
        </p>
      </div>
      <div>
        <label htmlFor={id('description')} className={label}>
          Details
        </label>
        <textarea
          id={id('description')}
          value={description}
          maxLength={1000}
          rows={4}
          placeholder="Where to meet, what to bring, who is leading"
          onChange={(e) => setDescription(e.target.value)}
          className="w-full rounded border border-stone-700 bg-stone-900 px-2 py-1.5 text-sm text-stone-100 placeholder:text-stone-500 focus:border-amber-500 focus:outline-none"
        />
      </div>
      <div>
        <label htmlFor={id('raid')} className={label}>
          Raid setup
        </label>
        <Select
          id={id('raid')}
          value={from}
          onChange={(e) => {
            const template = templates.find(
              (t) => String(t.id) === e.target.value,
            )
            setFrom(e.target.value)
            if (template) setSetup(setupText(template))
          }}
        >
          <option value="none">Not a raid</option>
          {templates.map((t) => (
            <option key={t.id} value={t.id}>
              {t.name} ({setupSummary(t)})
            </option>
          ))}
          <option value="own">
            {event && raidSize(event) > 0 ? 'This event’s own' : 'Set my own'}
          </option>
        </Select>
        {from !== 'none' && (
          <div className="mt-2 flex flex-wrap items-end gap-3">
            {SETUP_FIELDS.map((f) => (
              <label key={f.key} className="text-xs text-stone-400">
                {f.label}
                <Input
                  type="number"
                  min={0}
                  max={f.key === 'minLevel' ? 100 : 40}
                  value={setup[f.key]}
                  onChange={(e) => {
                    setSetup({ ...setup, [f.key]: e.target.value })
                    setFrom('own')
                  }}
                  className="mt-1 block w-20"
                />
              </label>
            ))}
            <span className="pb-2 text-sm text-stone-400">
              {players} players
            </span>
          </div>
        )}
        <p className={hint}>
          A raid shows how many of each role are still needed. Changing the
          numbers here changes this event only, not the template. Templates are
          on the{' '}
          <Link to="/settings" className="text-sky-300 hover:underline">
            Settings
          </Link>{' '}
          page.
        </p>
      </div>
      <div>
        <label className="flex items-center gap-2 text-sm text-stone-200">
          <input
            type="checkbox"
            checked={repeats && !undecided}
            disabled={undecided}
            onChange={(e) => setRepeats(e.target.checked)}
          />
          Repeats every week
        </label>
        <p className={hint}>
          Next week’s event appears once this one starts, with a fresh list of
          replies and the same raid setup. Untick this to stop it repeating.
        </p>
      </div>
      <div>
        <label className="flex items-center gap-2 text-sm text-stone-200">
          <input
            type="checkbox"
            checked={from !== 'none' || postInDiscord}
            disabled={from !== 'none'}
            onChange={(e) => setPostInDiscord(e.target.checked)}
          />
          Post in Discord
        </label>
        <p className={hint}>
          {from !== 'none'
            ? 'A raid always gets a post, with buttons to reply from Discord.'
            : 'A post with Going, Maybe and Can’t make it buttons. One press is the whole reply; no character is needed.'}
        </p>
        {(from !== 'none' || postInDiscord) && (
          <div className="mt-2">
            <label htmlFor={id('channel')} className="text-xs text-stone-400">
              Channel
            </label>
            <Select
              id={id('channel')}
              value={postChannelId}
              onChange={(e) => setPostChannelId(e.target.value)}
              className="mt-1 block"
            >
              <option value="">
                The usual channel for {from !== 'none' ? 'raids' : 'events'}
              </option>
              {channels.map((c) => (
                <option key={c.id} value={c.id}>
                  {channelLabel(c)}
                </option>
              ))}
            </Select>
            <p className={hint}>
              Channels are added, and the usual ones chosen, on the{' '}
              <Link to="/settings" className="text-sky-300 hover:underline">
                Settings
              </Link>{' '}
              page.
            </p>
          </div>
        )}
      </div>
      <div className="flex items-center gap-2">
        <Button type="submit" disabled={busy}>
          {busy ? 'Saving…' : event ? 'Save changes' : 'Add event'}
        </Button>
        <Button type="button" variant="ghost" onClick={onDone}>
          Cancel
        </Button>
      </div>
      <ErrorText error={error} />
    </form>
  )
}

export function EventCard({
  event,
  characters,
  officer,
  templates,
  channels,
  page,
  children,
}: {
  event: GuildEvent
  characters: Array<Character>
  officer: boolean
  templates: Array<Template>
  channels: Array<Channel>
  /** On the event's own page, rather than in the list of them all. */
  page?: boolean
  /** Shown in place of the replies and the roster: the planner. */
  children?: ReactNode
}) {
  const router = useRouter()
  const raid = raidSize(event) > 0
  const inBrowser = useInBrowser()
  const { busy, error, run } = useAction()
  const [editing, setEditing] = useState(false)
  const act = (fn: () => Promise<unknown>) =>
    run(async () => {
      await fn()
      await router.invalidate()
    })
  const started =
    inBrowser &&
    event.startsAt !== null &&
    new Date(event.startsAt).getTime() < Date.now()

  if (editing)
    return (
      <Card title={`Change “${event.title}”`}>
        <EventForm
          event={event}
          templates={templates}
          channels={channels}
          onDone={() => setEditing(false)}
        />
      </Card>
    )

  return (
    <Card className={cx(event.cancelled && 'opacity-70')}>
      <div className="flex flex-wrap items-start justify-between gap-x-4 gap-y-2">
        <div className="min-w-0">
          <h3 className="flex flex-wrap items-baseline gap-x-2 gap-y-1">
            <span
              className={cx(
                'text-lg font-semibold text-stone-100',
                event.cancelled && 'line-through',
              )}
            >
              {page ? (
                event.title
              ) : (
                <Link
                  to="/events/$id"
                  params={{ id: String(event.id) }}
                  className="hover:underline"
                >
                  {event.title}
                </Link>
              )}
            </span>
            {event.cancelled && (
              <span className={cx(badge, 'bg-red-950 text-red-300')}>
                Cancelled
              </span>
            )}
            {started && !event.cancelled && (
              <span className={cx(badge, 'bg-emerald-500/15 text-emerald-300')}>
                Started
              </span>
            )}
            {event.startsAt === null && !event.cancelled && (
              <span className={cx(badge, 'bg-sky-500/15 text-sky-300')}>
                Gauging interest
              </span>
            )}
            {event.repeats && (
              <span className={cx(badge, 'bg-stone-800 text-stone-300')}>
                Every week
              </span>
            )}
            {raidSize(event) > 0 && (
              <span className={cx(badge, 'bg-amber-500/15 text-amber-300')}>
                Raid · {raidSize(event)} players
                {event.minLevel > 0 && ` · level ${event.minLevel}+`}
              </span>
            )}
          </h3>
          <p className="mt-0.5 text-sm text-sky-300">
            {startText(event.startsAt, inBrowser)}
          </p>
        </div>
        {officer && (
          <div className="flex flex-wrap gap-2">
            {raid && !page && (
              <Link
                to="/events/$id"
                params={{ id: String(event.id) }}
                className="rounded bg-amber-500 px-3 py-1.5 text-sm font-medium text-(--on-amber) hover:bg-amber-400"
              >
                {event.slots.length > 0 ? 'Change roster' : 'Plan roster'}
              </Link>
            )}
            {raid && <CopyRosterString event={event} />}
            <Button
              variant="ghost"
              disabled={busy}
              onClick={() => setEditing(true)}
            >
              Edit
            </Button>
            <Button
              variant="ghost"
              disabled={busy}
              onClick={() =>
                act(() =>
                  cancelEvent({
                    data: { id: event.id, cancelled: !event.cancelled },
                  }),
                )
              }
            >
              {event.cancelled
                ? 'Back on'
                : event.repeats
                  ? 'Cancel this week'
                  : 'Cancel event'}
            </Button>
            <Button
              variant="danger"
              disabled={busy}
              onClick={() => {
                if (
                  window.confirm(
                    `Delete “${event.title}” and its replies?` +
                      (event.repeats ? ' It will stop repeating.' : ''),
                  )
                )
                  void act(async () => {
                    await deleteEvent({ data: { id: event.id } })
                    if (page) await router.navigate({ to: '/events' })
                  })
              }}
            >
              Delete
            </Button>
          </div>
        )}
      </div>
      {event.description && (
        <p className="mt-3 max-w-3xl whitespace-pre-line text-sm text-stone-300">
          {event.description}
        </p>
      )}
      <ErrorText error={error} />
      {children ? (
        <div className="mt-4 border-t border-stone-800 pt-3">{children}</div>
      ) : event.rosterPublished ? (
        <Published event={event} />
      ) : (
        <>
          {officer && event.slots.length > 0 && (
            <p className="mt-3 text-sm text-amber-300">
              A draft roster with {event.slots.length} picked is saved. Members
              see it once it is published.
            </p>
          )}
          <Replies event={event} />
        </>
      )}
      {!event.cancelled && !event.over && (
        <Answer event={event} characters={characters} />
      )}
    </Card>
  )
}

const roleLabel = (key: string) => ROLES.find((r) => r.key === key)?.label

/** One reply: the first choice, then any alternates in order. */
function Who({
  signup,
  withRole,
  maybe,
  player,
}: {
  signup: Signup
  withRole?: boolean
  /** Names the player first, where the list is of people, not characters. */
  player?: boolean
  /** Marks a reply of "maybe" where the list mixes them with "going". */
  maybe?: boolean
}) {
  const [first, ...others] = signup.offers
  const inBrowser = useInBrowser()
  return (
    <li>
      {player && <span className="text-stone-200">{signup.member} · </span>}
      <span
        style={{ color: classColor(first.classToken) }}
        title={`Level ${first.level} ${className(first.classToken)}, played by ${signup.member}, in line since ${repliedText(signup.repliedAt, inBrowser)}`}
      >
        {first.character}
      </span>
      <span className="text-stone-500">
        {' '}
        {first.level}
        {withRole && ` · ${roleLabel(first.role)}`}
      </span>
      {others.map((o) => (
        <span key={`${o.character} ${o.role}`} className="text-stone-500">
          {', or '}
          {/* The same character again only needs its other role named. */}
          {o.character !== first.character && (
            <>
              <span style={{ color: classColor(o.classToken) }}>
                {o.character}
              </span>{' '}
              {o.level}
              {' as '}
            </>
          )}
          {roleLabel(o.role)?.toLowerCase()}
        </span>
      ))}
      {maybe && <span className="text-amber-300"> (maybe)</span>}
      {signup.note && <span className="text-stone-400"> “{signup.note}”</span>}
    </li>
  )
}

function Replies({ event }: { event: GuildEvent }) {
  // A reply whose characters have all left the guild has nothing to show.
  const offering = event.signups.filter((s) => s.offers.length > 0)
  const going = offering.filter((s) => s.reply === 'going')
  const maybe = offering.filter((s) => s.reply === 'maybe')
  const out = event.signups.filter((s) => s.reply === 'out')
  const raid = raidSize(event) > 0

  // Not a raid: a reply needs no character, so people are listed by name.
  if (!raid) {
    const lists = [
      {
        title: 'Going',
        list: event.signups.filter((s) => s.reply === 'going'),
      },
      {
        title: 'Maybe',
        list: event.signups.filter((s) => s.reply === 'maybe'),
      },
    ]
    return (
      <div className="mt-4 space-y-3 border-t border-stone-800 pt-3 text-sm">
        <div className="grid gap-3 sm:grid-cols-2">
          {lists.map(({ title, list }) => (
            <div key={title}>
              <h4 className="text-xs font-medium uppercase tracking-wide text-stone-500">
                {title} · {list.length}
              </h4>
              {list.length === 0 ? (
                <p className="text-stone-600">Nobody yet</p>
              ) : (
                <ul>
                  {list.map((s) =>
                    s.offers.length > 0 ? (
                      <Who key={s.id} signup={s} withRole player />
                    ) : (
                      <li key={s.id}>
                        <span className="text-stone-200">{s.member}</span>
                        {s.note && (
                          <span className="text-stone-400"> “{s.note}”</span>
                        )}
                      </li>
                    ),
                  )}
                </ul>
              )}
            </div>
          ))}
        </div>
        {out.length > 0 && (
          <p className="text-stone-500">
            Can’t make it: {out.map((s) => s.member).join(', ')}
          </p>
        )}
      </div>
    )
  }

  return (
    <div className="mt-4 space-y-3 border-t border-stone-800 pt-3 text-sm">
      <div className="grid gap-3 sm:grid-cols-3">
        {ROLES.map((role) => {
          // Counted in the role of the first choice.
          const inRole = going.filter((s) => s.offers[0].role === role.key)
          const needed = event[role.count]
          return (
            <div key={role.key}>
              <h4 className="text-xs font-medium uppercase tracking-wide text-stone-500">
                {role.plural} · {inRole.length}
                {` of ${needed}`}
              </h4>
              {inRole.length === 0 ? (
                <p className="text-stone-600">Nobody yet</p>
              ) : (
                <ul>
                  {inRole.map((s) => (
                    <Who key={s.id} signup={s} />
                  ))}
                </ul>
              )}
            </div>
          )
        })}
      </div>
      {maybe.length > 0 && (
        <div>
          <h4 className="text-xs font-medium uppercase tracking-wide text-stone-500">
            Maybe · {maybe.length}
          </h4>
          <ul className="flex flex-wrap gap-x-4">
            {maybe.map((s) => (
              <Who key={s.id} signup={s} withRole />
            ))}
          </ul>
        </div>
      )}
      {out.length > 0 && (
        <p className="text-stone-500">
          Can’t make it: {out.map((s) => s.member).join(', ')}
        </p>
      )}
    </div>
  )
}

/** A published roster, the bench behind it, and who can't come. */
function Published({ event }: { event: GuildEvent }) {
  const bench = event.signups.filter(
    (s) => !s.picked && s.reply !== 'out' && s.offers.length > 0,
  )
  const out = event.signups.filter((s) => s.reply === 'out')
  const mine = event.myPlace
  const benched = event.mine && bench.some((s) => s.id === event.mine?.id)
  const subheading =
    'text-xs font-medium uppercase tracking-wide text-stone-500'
  return (
    <div className="mt-4 space-y-3 border-t border-stone-800 pt-3 text-sm">
      {mine ? (
        <p className="text-emerald-300">
          You are in: group {Math.floor(mine.position / GROUP_SIZE) + 1}, as{' '}
          {roleLabel(mine.role)?.toLowerCase()}.
        </p>
      ) : (
        benched && (
          <p className="text-amber-300">
            You are on the bench: not picked for now. The bench is in the order
            people replied.
          </p>
        )
      )}
      <h4 className={subheading}>Roster</h4>
      <RosterView event={event} />
      <div>
        <h4 className={subheading}>Bench · {bench.length}</h4>
        {bench.length === 0 ? (
          <p className="text-stone-600">Nobody</p>
        ) : (
          <ul className="flex flex-wrap gap-x-4">
            {bench.map((s) => (
              <Who key={s.id} signup={s} withRole maybe={s.reply === 'maybe'} />
            ))}
          </ul>
        )}
      </div>
      {out.length > 0 && (
        <p className="text-stone-500">
          Can’t make it: {out.map((s) => s.member).join(', ')}
        </p>
      )}
    </div>
  )
}

type Offer = { characterId: number; role: string }

function Answer({
  event,
  characters,
}: {
  event: GuildEvent
  characters: Array<Character>
}) {
  const router = useRouter()
  const { busy, error, run } = useAction()
  const mine = event.mine
  const allowed = characters.filter((c) => c.level >= event.minLevel)
  // A raid is planned from characters and roles. Anything else only needs
  // to know who is coming; saying which character is up to them.
  const raid = raidSize(event) > 0
  const [offers, setOffers] = useState<Array<Offer>>(() =>
    mine && mine.offers.length > 0
      ? mine.offers
      : raid
        ? allowed
            .slice(0, 1)
            .map((c) => ({ characterId: c.id, role: 'damage' }))
        : [],
  )
  const [note, setNote] = useState(mine?.note ?? '')

  if (raid && characters.length === 0)
    return (
      <p className="mt-3 border-t border-stone-800 pt-3 text-sm text-stone-400">
        To reply, first say which characters are yours on{' '}
        <Link to="/characters" className="text-sky-300 hover:underline">
          My characters
        </Link>
        , or with /claim in Discord.
      </p>
    )

  const act = (fn: () => Promise<unknown>) =>
    run(async () => {
      await fn()
      await router.invalidate()
    })
  const change = (index: number, to: Partial<Offer>) =>
    setOffers(offers.map((o, i) => (i === index ? { ...o, ...to } : o)))

  return (
    <div className="mt-3 border-t border-stone-800 pt-3">
      <div className="space-y-2">
        {offers.map((offer, index) => (
          <div key={index} className="flex flex-wrap items-center gap-2">
            <span className="w-20 text-xs text-stone-500">
              {index === 0 ? 'First choice' : 'Or else'}
            </span>
            <Select
              aria-label="Character"
              value={offer.characterId}
              onChange={(e) =>
                change(index, { characterId: Number(e.target.value) })
              }
            >
              {characters.map((c) => (
                <option
                  key={c.id}
                  value={c.id}
                  disabled={c.level < event.minLevel}
                >
                  {c.name} ({c.level} {className(c.classToken)})
                </option>
              ))}
            </Select>
            <Select
              aria-label="Role"
              value={offer.role}
              onChange={(e) => change(index, { role: e.target.value })}
            >
              {ROLES.map((r) => (
                <option key={r.key} value={r.key}>
                  {r.label}
                </option>
              ))}
            </Select>
            {(offers.length > 1 || !raid) && (
              <Button
                variant="ghost"
                aria-label="Remove this option"
                onClick={() => setOffers(offers.filter((_, i) => i !== index))}
              >
                Remove
              </Button>
            )}
          </div>
        ))}
      </div>
      {raid && allowed.length === 0 && (
        <p className="mt-2 text-sm text-stone-400">
          None of your characters is level {event.minLevel} yet, so you can only
          say you can’t make it.
        </p>
      )}
      <div className="mt-2 flex flex-wrap items-center gap-2">
        {allowed.length > 0 && offers.length < MAX_OFFERS && (
          <Button
            variant="ghost"
            onClick={() =>
              setOffers([
                ...offers,
                { characterId: allowed[0].id, role: 'damage' },
              ])
            }
          >
            {offers.length > 0 ? 'Add another option' : 'Say which character'}
          </Button>
        )}
        <Input
          aria-label="Note"
          value={note}
          maxLength={200}
          placeholder="Note (optional)"
          onChange={(e) => setNote(e.target.value)}
          className="min-w-40 flex-1"
        />
        {REPLIES.map((reply) => (
          <Button
            key={reply.key}
            variant={mine?.reply === reply.key ? 'primary' : 'ghost'}
            aria-pressed={mine?.reply === reply.key}
            disabled={
              busy || (raid && reply.key !== 'out' && offers.length === 0)
            }
            onClick={() =>
              act(() =>
                respondToEvent({
                  data: { id: event.id, reply: reply.key, offers, note },
                }),
              )
            }
          >
            {reply.label}
          </Button>
        ))}
        {mine && (
          <Button
            variant="danger"
            disabled={busy}
            onClick={() =>
              act(() => withdrawFromEvent({ data: { id: event.id } }))
            }
          >
            Remove my reply
          </Button>
        )}
      </div>
      <p className={hint}>
        {mine
          ? 'Your reply is highlighted. Change what you would bring or the note and press a reply again to update it.'
          : raid
            ? 'Pick the character and role you would bring, then press a reply.'
            : 'Press a reply. Saying which character you would bring is optional.'}
        {event.minLevel > 0 &&
          ` Characters below level ${event.minLevel} can’t be picked.`}
      </p>
      <ErrorText error={error} />
    </div>
  )
}
