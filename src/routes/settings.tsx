import { createFileRoute, redirect, useRouter } from '@tanstack/react-router'
import { useState } from 'react'

import { Button, Card, ErrorText, Input, useAction } from '../components/ui'
import { themeCss } from '../lib/theme'
import { ROLES, raidSize } from '../lib/events'
import {
  deleteRaidTemplate,
  getRaidSettings,
  getRaidTemplates,
  saveRaidSettings,
  saveRaidTemplate,
} from '../server/events.functions'
import { saveSettings } from '../server/guild.functions'

export const Route = createFileRoute('/settings')({
  beforeLoad: ({ context }) => {
    if (!context.site.viewer?.officer) throw redirect({ to: '/' })
  },
  loader: async () => {
    const [templates, raids] = await Promise.all([
      getRaidTemplates(),
      getRaidSettings(),
    ])
    return { templates, raids }
  },
  component: Settings,
})

type Template = Awaited<ReturnType<typeof getRaidTemplates>>[number]

const label = 'mb-1 block text-sm font-medium text-stone-300'
const hint = 'mt-1 text-xs text-stone-500'

/** The three parts of a tabard and what each one colours on the site. */
const TABARD = [
  { key: 'background', part: 'Background', used: 'Page and panels' },
  { key: 'emblem', part: 'Emblem', used: 'Buttons and selection' },
  { key: 'border', part: 'Border', used: 'Links' },
] as const

/** The site's own colours, shown in the pickers until one is chosen. */
const DEFAULTS = { background: '#1c1917', emblem: '#f59e0b', border: '#7dd3fc' }

function Settings() {
  const { site } = Route.useRouteContext()
  const router = useRouter()
  const { busy, error, run } = useAction()
  const [name, setName] = useState(site.name)
  const [description, setDescription] = useState(site.description)
  const [inviteUrl, setInviteUrl] = useState(site.inviteUrl)
  const [colors, setColors] = useState(site.colors)
  const [saved, setSaved] = useState(false)

  const edit =
    <T,>(set: (value: T) => void) =>
    (value: T) => {
      set(value)
      setSaved(false)
    }

  const save = () =>
    run(async () => {
      await saveSettings({ data: { name, description, inviteUrl, colors } })
      // The header and the public page read these on every navigation.
      await router.invalidate()
      setSaved(true)
    })

  return (
    <div className="grid items-start gap-4 lg:grid-cols-2">
      <Card title="Public page and colours">
        {/* Shows unsaved colour picks straight away; saving makes them stick. */}
        <style dangerouslySetInnerHTML={{ __html: themeCss(colors) }} />
        <p className="mb-4 text-sm text-stone-400">
          Anyone can see these without signing in.
        </p>
        <form
          className="space-y-4"
          onSubmit={(e) => {
            e.preventDefault()
            void save()
          }}
        >
          <div>
            <label htmlFor="name" className={label}>
              Guild name
            </label>
            <Input
              id="name"
              value={name}
              maxLength={60}
              onChange={(e) => edit(setName)(e.target.value)}
              className="w-full"
            />
          </div>
          <div>
            <label htmlFor="description" className={label}>
              Description
            </label>
            <textarea
              id="description"
              value={description}
              maxLength={2000}
              rows={7}
              onChange={(e) => edit(setDescription)(e.target.value)}
              className="w-full rounded border border-stone-700 bg-stone-900 px-2 py-1.5 text-sm text-stone-100 focus:border-sky-500 focus:outline-none"
            />
            <p className={hint}>Line breaks are kept.</p>
          </div>
          <div>
            <label htmlFor="invite" className={label}>
              Discord invite link
            </label>
            <Input
              id="invite"
              value={inviteUrl}
              placeholder="https://discord.gg/…"
              onChange={(e) => edit(setInviteUrl)(e.target.value)}
              className="w-full"
            />
            <p className={hint}>
              “Request to join” goes here. Leave it empty to hide the button.
            </p>
          </div>
          <fieldset>
            <legend className={label}>Colours, from the guild tabard</legend>
            <div className="flex flex-wrap gap-x-6 gap-y-3">
              {TABARD.map(({ key, part, used }) => (
                <div key={key} className="text-sm">
                  <label className="flex items-center gap-2 text-stone-200">
                    <input
                      type="color"
                      // The picker needs some colour; this is the site's own.
                      value={colors[key] || DEFAULTS[key]}
                      onChange={(e) =>
                        edit(setColors)({ ...colors, [key]: e.target.value })
                      }
                      className="size-8 cursor-pointer rounded border border-stone-700 bg-transparent"
                    />
                    {part}
                  </label>
                  <p className={hint}>
                    {used}
                    {colors[key] && (
                      <>
                        {' · '}
                        <button
                          type="button"
                          className="text-sky-300 hover:underline"
                          onClick={() =>
                            edit(setColors)({ ...colors, [key]: '' })
                          }
                        >
                          use the site’s own
                        </button>
                      </>
                    )}
                  </p>
                </div>
              ))}
            </div>
            <p className={hint}>
              In game, <code className="text-sky-300">/gh status</code> prints
              your tabard’s three colours to copy here. Brightness is adjusted
              so text stays readable; the page shows your picks before you save.
            </p>
          </fieldset>
          <div className="flex items-center gap-3">
            <Button
              type="submit"
              disabled={busy}
              className="!bg-sky-500 !text-(--on-sky) hover:!bg-sky-400"
            >
              {busy ? 'Saving…' : 'Save'}
            </Button>
            {saved && <span className="text-sm text-emerald-300">Saved.</span>}
          </div>
          <ErrorText error={error} />
        </form>
      </Card>
      <div className="space-y-4">
        <RaidsInDiscord />
        <RaidTemplates />
      </div>
    </div>
  )
}

const NUMBERS = [
  ...ROLES.map((r) => ({ key: r.count, label: r.plural })),
  { key: 'minLevel', label: 'Minimum level' },
] as const

function RaidTemplates() {
  const { templates } = Route.useLoaderData()
  return (
    <Card title="Raid templates">
      <p className="mb-4 text-sm text-stone-400">
        The raid setups offered when adding an event: how many tanks, healers
        and damage the group needs, and the lowest level that can sign up (0 for
        any). Changing or deleting one leaves events already added as they are.
      </p>
      <div className="space-y-3">
        {templates.map((t) => (
          <TemplateRow key={t.id} template={t} />
        ))}
        <TemplateRow key={`new-${templates.length}`} />
      </div>
    </Card>
  )
}

function RaidsInDiscord() {
  const { raids } = Route.useLoaderData()
  const router = useRouter()
  const { busy, error, run } = useAction()
  const [channelId, setChannelId] = useState(raids.channelId)
  const [minutes, setMinutes] = useState(String(raids.reminderMinutes))
  const [saved, setSaved] = useState(false)
  return (
    <Card title="Raids in Discord">
      <p className="mb-4 text-sm text-stone-400">
        Each raid gets one post in this channel, kept up to date, with buttons
        to reply from Discord. The roster being published, someone picked
        dropping out, and the reminder are said under it.
      </p>
      {!raids.botReady && (
        <p className="mb-4 text-sm text-amber-300">
          Nothing is posted yet: the site has no bot token (DISCORD_BOT_TOKEN).
          The README’s Discord setup says how to add it.
        </p>
      )}
      <form
        className="space-y-4"
        onSubmit={(e) => {
          e.preventDefault()
          void run(async () => {
            await saveRaidSettings({
              data: { channelId, reminderMinutes: Number(minutes) },
            })
            await router.invalidate()
            setSaved(true)
          })
        }}
      >
        <div>
          <label htmlFor="raid-channel" className={label}>
            Raids channel id
          </label>
          <Input
            id="raid-channel"
            value={channelId}
            inputMode="numeric"
            placeholder="123456789012345678"
            onChange={(e) => {
              setChannelId(e.target.value.trim())
              setSaved(false)
            }}
            className="w-full"
          />
          <p className={hint}>
            In Discord, right-click the channel and choose Copy Channel ID (turn
            on Developer Mode under Advanced settings to see it). The bot must
            be allowed to see the channel and send messages there. Leave it
            empty to post nothing.
          </p>
        </div>
        <div>
          <label htmlFor="raid-reminder" className={label}>
            Reminder, minutes before the raid
          </label>
          <Input
            id="raid-reminder"
            type="number"
            min={0}
            max={1440}
            value={minutes}
            onChange={(e) => {
              setMinutes(e.target.value)
              setSaved(false)
            }}
            className="w-28"
          />
          <p className={hint}>
            Mentions the picked roster, or everyone going when no roster is
            published. 0 sends no reminder.
          </p>
        </div>
        <div className="flex items-center gap-3">
          <Button type="submit" disabled={busy}>
            {busy ? 'Saving…' : 'Save'}
          </Button>
          {saved && <span className="text-sm text-emerald-300">Saved.</span>}
        </div>
        <ErrorText error={error} />
      </form>
    </Card>
  )
}

/** One template to change, or with none given, the row that adds one. */
function TemplateRow({ template }: { template?: Template }) {
  const router = useRouter()
  const { busy, error, run } = useAction()
  const [name, setName] = useState(template?.name ?? '')
  const [numbers, setNumbers] = useState({
    tanks: String(template?.tanks ?? 0),
    healers: String(template?.healers ?? 0),
    damage: String(template?.damage ?? 0),
    minLevel: String(template?.minLevel ?? 0),
  })
  const changed =
    !template ||
    name !== template.name ||
    NUMBERS.some((n) => numbers[n.key] !== String(template[n.key]))
  const players = raidSize({
    tanks: Number(numbers.tanks) || 0,
    healers: Number(numbers.healers) || 0,
    damage: Number(numbers.damage) || 0,
  })
  const act = (fn: () => Promise<unknown>) =>
    run(async () => {
      await fn()
      await router.invalidate()
    })

  return (
    <form
      className="border-t border-stone-800 pt-3"
      onSubmit={(e) => {
        e.preventDefault()
        void act(() =>
          saveRaidTemplate({
            data: { id: template?.id ?? null, name, ...numbers },
          }),
        )
      }}
    >
      <div className="flex flex-wrap items-end gap-3">
        <label className="text-xs text-stone-400">
          {template ? 'Name' : 'New template'}
          <Input
            value={name}
            maxLength={40}
            required
            placeholder="25 players"
            onChange={(e) => setName(e.target.value)}
            className="mt-1 block w-40"
          />
        </label>
        {NUMBERS.map((n) => (
          <label key={n.key} className="text-xs text-stone-400">
            {n.label}
            <Input
              type="number"
              min={0}
              max={n.key === 'minLevel' ? 100 : 40}
              value={numbers[n.key]}
              onChange={(e) =>
                setNumbers({ ...numbers, [n.key]: e.target.value })
              }
              className="mt-1 block w-20"
            />
          </label>
        ))}
        <span className="pb-2 text-sm text-stone-400">{players} players</span>
        <Button type="submit" disabled={busy || !changed}>
          {template ? 'Save' : 'Add'}
        </Button>
        {template && (
          <Button
            type="button"
            variant="danger"
            disabled={busy}
            onClick={() => {
              if (window.confirm(`Delete the “${template.name}” template?`))
                void act(() =>
                  deleteRaidTemplate({ data: { id: template.id } }),
                )
            }}
          >
            Delete
          </Button>
        )}
      </div>
      <ErrorText error={error} />
    </form>
  )
}
