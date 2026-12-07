import { createFileRoute, redirect, useRouter } from '@tanstack/react-router'
import { useState } from 'react'

import { AddonNotice } from '../components/AddonNotice'
import { Card, ErrorText, Table, useAction } from '../components/ui'
import { craftingFromSavedVariables } from '../lib/crafting'
import { when } from '../lib/format'
import { describe, snapshotsFromSavedVariables } from '../lib/snapshot'
import { savedAddonVersion } from '../lib/wow/addon'
import { uploadCrafting } from '../server/crafting.functions'
import { getSyncLog, uploadSnapshot } from '../server/guild.functions'

export const Route = createFileRoute('/sync')({
  beforeLoad: ({ context }) => {
    if (!context.site.viewer?.officer) throw redirect({ to: '/' })
  },
  loader: () => getSyncLog(),
  component: Sync,
})

function Sync() {
  const log = Route.useLoaderData()
  const router = useRouter()
  const { busy, error, run, setError } = useAction()
  const [results, setResults] = useState<Array<string>>([])
  const [addon, setAddon] = useState<string | null>(null)

  // The file is read in the browser. Everything the addon saved is sent:
  // the guild's data, then the professions of the characters played on this
  // account, as `npm run sync` does. The Crafting page's upload sends only
  // the professions.
  const upload = (file: File) =>
    run(async () => {
      setResults([])
      const text = await file.text()
      setAddon(savedAddonVersion(text))
      const snapshots = snapshotsFromSavedVariables(text)
      const crafting = craftingFromSavedVariables(text)
      if (snapshots.length === 0 && crafting.characters.length === 0) {
        setError(
          'Nothing from the addon in that file. Log in with the addon enabled, open the guild roster, then /reload.',
        )
        return
      }
      const lines = []
      for (const snapshot of snapshots) {
        const result = await uploadSnapshot({ data: snapshot })
        lines.push(`Guild: ${describe(snapshot)}. ${result.summary}`)
      }
      if (snapshots.length === 0)
        lines.push('Guild: no roster or bank in that file, so none sent.')
      // After the roster, so characters that just joined are known.
      if (crafting.characters.length > 0) {
        const result = await uploadCrafting({ data: crafting })
        for (const line of result.lines) lines.push(`Professions: ${line}`)
      } else lines.push('Professions: none in that file, so none sent.')
      setResults(lines)
      await router.invalidate()
    })

  return (
    <div className="space-y-4">
      <Card title="Upload from the addon">
        <p className="mb-3 text-sm text-stone-300">
          This sends everything the addon saved: the guild roster, the bank tabs
          you opened, who came to raids, and the professions of the characters
          on your account. Members without this page send just their professions
          from the Crafting page.
        </p>
        <ol className="mb-4 list-decimal space-y-1 pl-5 text-sm text-stone-300">
          <li>
            In game, with the addon on: open the guild roster, each guild bank
            tab you want updated, and each profession window whose recipes
            changed.
          </li>
          <li>
            Type <code className="text-sky-300">/reload</code> (or log out) so
            the game saves the addon’s data.
          </li>
          <li>
            Choose{' '}
            <code className="text-sky-300">
              WTF/Account/&lt;account&gt;/SavedVariables/MankriksFluffers.lua
            </code>{' '}
            from your game folder.
          </li>
        </ol>
        <input
          type="file"
          accept=".lua"
          disabled={busy}
          onChange={(e) => {
            const file = e.target.files?.[0]
            if (file) void upload(file)
            e.target.value = ''
          }}
          className="text-sm text-stone-300 file:mr-3 file:rounded file:border-0 file:bg-sky-500 file:px-3 file:py-1.5 file:font-medium file:text-(--on-sky)"
        />
        {busy && <p className="mt-2 text-sm text-stone-400">Uploading…</p>}
        {results.map((line) => (
          <p key={line} className="mt-2 text-sm text-emerald-300">
            {line}
          </p>
        ))}
        <AddonNotice saved={addon} />
        <ErrorText error={error} />
      </Card>
      <Card title="Recent uploads">
        {log.length === 0 ? (
          <p className="text-sm text-stone-400">None yet.</p>
        ) : (
          <Table head={['When', 'By', 'Result']}>
            {log.map((entry) => (
              <tr key={entry.id}>
                <td className="px-2 py-1.5 text-stone-300">
                  {when(entry.receivedAt)}
                </td>
                <td className="px-2 py-1.5 text-stone-300">
                  {entry.uploadedBy}
                </td>
                <td className="px-2 py-1.5 text-stone-400">{entry.summary}</td>
              </tr>
            ))}
          </Table>
        )}
      </Card>
    </div>
  )
}
