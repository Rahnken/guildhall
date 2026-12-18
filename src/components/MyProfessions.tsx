import { Link, useRouter } from '@tanstack/react-router'
import { useState } from 'react'

import { craftingFromSavedVariables } from '../lib/crafting'
import { ADDON_NAME } from '../lib/addonVersion'
import { when } from '../lib/format'
import { savedAddonVersion } from '../lib/wow/addon'
import { uploadCrafting } from '../server/crafting.functions'
import { AddonNotice } from './AddonNotice'
import { Card, ErrorText, Table, useAction } from './ui'
import type { getMyRecipes } from '../server/crafting.functions'

const GATHERING = ['Fishing', 'Herbalism', 'Mining', 'Skinning']

/**
 * What the site knows of the viewer's own characters' professions, and where
 * they upload their addon file to bring it up to date.
 */
export function MyProfessions({
  mine,
  officer,
}: {
  mine: Awaited<ReturnType<typeof getMyRecipes>>
  officer: boolean
}) {
  const router = useRouter()
  const { busy, error, run, setError } = useAction()
  const [lines, setLines] = useState<Array<string>>([])
  const [addon, setAddon] = useState<string | null>(null)

  // The file is read in the browser; only the professions in it are sent.
  const upload = (file: File) =>
    run(async () => {
      setLines([])
      const text = await file.text()
      setAddon(savedAddonVersion(text))
      const crafting = craftingFromSavedVariables(text)
      if (crafting.characters.length === 0) {
        setError(
          'No professions in that file. Log in with the addon on, open each profession, then /reload.',
        )
        return
      }
      const result = await uploadCrafting({ data: crafting })
      setLines(result.lines)
      await router.invalidate()
    })

  return (
    <Card title="Your professions">
      {mine.length > 0 && (
        <div className="mb-4">
          <Table head={['Character', 'Profession', 'Skill', 'Recipes', 'Seen']}>
            {mine.map((p) => (
              <tr key={`${p.character} ${p.profession}`}>
                <td className="px-2 py-1.5 text-stone-200">{p.character}</td>
                <td className="px-2 py-1.5 text-stone-300">{p.profession}</td>
                <td className="px-2 py-1.5 text-stone-300">
                  {p.skill > 0 ? p.skill : 'not known'}
                  {p.maxSkill > 0 && ` / ${p.maxSkill}`}
                </td>
                <td className="px-2 py-1.5 text-stone-400">
                  {p.recipes.length > 0 ? (
                    <details>
                      <summary className="cursor-pointer">
                        {p.recipes.length}
                      </summary>
                      {p.recipes.join(', ')}
                    </details>
                  ) : GATHERING.includes(p.profession) ? (
                    ''
                  ) : (
                    'open it in game to save them'
                  )}
                </td>
                <td className="px-2 py-1.5 text-stone-400">
                  {when(p.scannedAt)}
                </td>
              </tr>
            ))}
          </Table>
        </div>
      )}
      <p className="mb-2 text-sm text-stone-300">
        The {ADDON_NAME} addon reads what your characters can make, so nobody
        has to type it in:
      </p>
      <ol className="mb-4 list-decimal space-y-1 pl-5 text-sm text-stone-300">
        <li>
          <Link
            to="/addon"
            className="font-medium text-sky-300 hover:underline"
          >
            Get the addon
          </Link>
          : the Addon page has the download and how to install it. You only do
          this once, and again when the site says there is a new version.
        </li>
        <li>
          In game, with the addon on, open each profession window once on each
          character.
        </li>
        <li>
          Type <code className="text-sky-300">/reload</code> (or log out) so the
          game saves the addon’s data.
        </li>
        <li>
          Choose{' '}
          <code className="text-sky-300">
            WTF/Account/&lt;account&gt;/SavedVariables/MankriksFluffers.lua
          </code>{' '}
          from your game folder. Characters in it that nobody has claimed become
          yours.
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
      <p className="mt-2 text-xs text-stone-500">
        This sends your professions and nothing else in the file. The guild
        roster and bank are sent by officers
        {officer ? (
          <>
            {' '}
            on the{' '}
            <Link to="/sync" className="text-sky-300 hover:underline">
              Sync
            </Link>{' '}
            page, where one upload sends both.
          </>
        ) : (
          '.'
        )}
      </p>
      {busy && <p className="mt-2 text-sm text-stone-400">Uploading…</p>}
      {lines.map((line) => (
        <p key={line} className="mt-2 text-sm text-emerald-300">
          {line}
        </p>
      ))}
      <AddonNotice saved={addon} />
      <ErrorText error={error} />
    </Card>
  )
}
