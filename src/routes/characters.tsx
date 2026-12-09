import {
  Link,
  createFileRoute,
  redirect,
  useRouter,
} from '@tanstack/react-router'
import { useMemo, useState } from 'react'

import { MyProfessions } from '../components/MyProfessions'
import { Card, ErrorText, Input, Table, useAction } from '../components/ui'
import { classColor, className } from '../lib/format'
import { getMyRecipes } from '../server/crafting.functions'
import {
  claimCharacter,
  getMyCharactersPage,
  releaseCharacter,
  setMain,
} from '../server/guild.functions'

export const Route = createFileRoute('/characters')({
  beforeLoad: ({ context }) => {
    if (!context.site.viewer) throw redirect({ to: '/' })
  },
  loader: async () => {
    const [page, professions] = await Promise.all([
      getMyCharactersPage(),
      getMyRecipes(),
    ])
    return { ...page, professions }
  },
  component: Characters,
})

const day = (date: Date | string) =>
  new Date(date).toLocaleDateString(undefined, {
    day: 'numeric',
    month: 'short',
  })

/** More matches than this and the search asks for more of the name. */
const SHOWN = 8

function Characters() {
  const { mine, unclaimed, claims, professions } = Route.useLoaderData()
  const officer = Route.useRouteContext().site.viewer?.officer === true
  const router = useRouter()
  const { busy, error, run } = useAction()
  const act =
    (change: (input: { data: { id: number } }) => Promise<void>) =>
    (id: number) =>
      run(async () => {
        await change({ data: { id } })
        await router.invalidate()
      })
  const claim = act(claimCharacter)
  const release = act(releaseCharacter)
  const makeMain = act(setMain)

  const [query, setQuery] = useState('')
  const found = useMemo(() => {
    const q = query.trim().toLocaleLowerCase()
    return q
      ? unclaimed.filter((c) => c.name.toLocaleLowerCase().includes(q))
      : []
  }, [unclaimed, query])

  return (
    <div className="mx-auto max-w-3xl space-y-4">
      <Card title="My characters">
        {mine.length === 0 ? (
          <p className="text-sm text-stone-300">
            You have not said which characters are yours yet. Find them below,
            or type <code className="text-sky-300">/claim</code> in Discord.
            Raid signups and crafting requests use them.
          </p>
        ) : (
          <Table head={['Name', 'Level', 'Class', 'Rank', '', '']}>
            {mine.map((c) => (
              <tr key={c.id}>
                <td
                  className="px-2 py-1.5 font-medium"
                  style={{ color: classColor(c.classToken) }}
                >
                  {c.name}
                </td>
                <td className="px-2 py-1.5">{c.level}</td>
                <td className="px-2 py-1.5 text-stone-300">
                  {className(c.classToken)}
                </td>
                <td className="px-2 py-1.5 text-stone-300">
                  {c.keptUntil ? (
                    <span
                      className="text-amber-300"
                      title="Not on the last roster upload. If it comes back, everything about it is as it was."
                    >
                      Left the guild · kept until {day(c.keptUntil)}
                    </span>
                  ) : (
                    c.rank
                  )}
                </td>
                <td className="px-2 py-1.5">
                  {c.main ? (
                    <span className="text-xs text-emerald-400">Main</span>
                  ) : (
                    <RowAction disabled={busy} onClick={() => makeMain(c.id)}>
                      Make main
                    </RowAction>
                  )}
                </td>
                <td className="px-2 py-1.5 text-right">
                  <RowAction disabled={busy} onClick={() => release(c.id)}>
                    Not mine
                  </RowAction>
                </td>
              </tr>
            ))}
          </Table>
        )}

        <h3 className="mb-1 mt-5 text-xs font-semibold uppercase tracking-wide text-stone-400">
          Add a character
        </h3>
        <Input
          placeholder="Type part of its name"
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          className="w-full sm:w-72"
          aria-label="Find a character to add"
        />
        {query.trim() && (
          <ul className="mt-2 space-y-1 text-sm">
            {found.slice(0, SHOWN).map((c) => (
              <li key={c.id} className="flex items-center gap-3">
                <span
                  className="font-medium"
                  style={{ color: classColor(c.classToken) }}
                >
                  {c.name}
                </span>
                <span className="text-xs text-stone-500">
                  level {c.level} {className(c.classToken)}
                </span>
                <RowAction disabled={busy} onClick={() => claim(c.id)}>
                  This is mine
                </RowAction>
              </li>
            ))}
            {found.length > SHOWN && (
              <li className="text-xs text-stone-500">
                {found.length - SHOWN} more match: type more of the name.
              </li>
            )}
            {found.length === 0 && (
              <li className="text-xs text-stone-500">
                No unclaimed character matches. It may be claimed already (the{' '}
                <Link to="/roster" className="text-sky-300 hover:underline">
                  roster
                </Link>{' '}
                shows by whom), or not on the roster yet.
              </li>
            )}
          </ul>
        )}
        <p className="mt-3 text-xs text-stone-500">
          Claims are taken on trust and posted to the guild’s updates channel.
          In Discord, <code>/claim</code>, <code>/unclaim</code> and{' '}
          <code>/main</code> do the same.
        </p>
        <ErrorText error={error} />
      </Card>

      <MyProfessions mine={professions} officer={officer} />

      {officer && <Claims claims={claims} busy={busy} onRemove={release} />}
    </div>
  )
}

/** Officers: everyone else's claims, to remove one that is wrong. */
function Claims(props: {
  claims: Array<{
    id: number
    name: string
    classToken: string
    player: string
  }>
  busy: boolean
  onRemove: (id: number) => void
}) {
  const [query, setQuery] = useState('')
  const q = query.trim().toLocaleLowerCase()
  const shown = props.claims.filter(
    (c) =>
      !q ||
      c.name.toLocaleLowerCase().includes(q) ||
      c.player.toLocaleLowerCase().includes(q),
  )
  return (
    <Card title={`Other players’ claims · ${props.claims.length}`}>
      <Input
        placeholder="Search character or player"
        value={query}
        onChange={(e) => setQuery(e.target.value)}
        className="mb-3 w-full sm:w-72"
        aria-label="Search claims"
      />
      {shown.length === 0 ? (
        <p className="text-sm text-stone-400">
          {props.claims.length === 0
            ? 'Nobody else has claimed a character yet.'
            : 'No claim matches that.'}
        </p>
      ) : (
        <Table head={['Character', 'Player', '']}>
          {shown.map((c) => (
            <tr key={c.id}>
              <td
                className="px-2 py-1.5 font-medium"
                style={{ color: classColor(c.classToken) }}
              >
                {c.name}
              </td>
              <td className="px-2 py-1.5 text-stone-200">{c.player}</td>
              <td className="px-2 py-1.5 text-right">
                <RowAction
                  disabled={props.busy}
                  onClick={() => props.onRemove(c.id)}
                >
                  Remove claim
                </RowAction>
              </td>
            </tr>
          ))}
        </Table>
      )}
    </Card>
  )
}

function RowAction(props: {
  disabled: boolean
  onClick: () => void
  children: string
}) {
  return (
    <button
      type="button"
      {...props}
      className="text-xs text-sky-300 hover:underline disabled:opacity-50"
    />
  )
}
