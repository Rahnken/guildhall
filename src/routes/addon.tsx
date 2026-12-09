import { Link, createFileRoute } from '@tanstack/react-router'

import { Card } from '../components/ui'
import { ADDON_VERSION } from '../lib/addonVersion'
import { ADDON_COMMAND, ADDON_FOLDER } from '../lib/wow/addon'

/**
 * How to get the addon. Open to anyone with the link, signed in or not, so
 * it can be handed out in Discord: it says nothing about the guild's members.
 */
export const Route = createFileRoute('/addon')({ component: Addon })

const code = 'rounded bg-stone-800 px-1 py-0.5 text-sky-300'

const FOLDERS = [
  {
    system: 'Windows',
    path: 'C:\\Program Files (x86)\\World of Warcraft\\_forever_\\Interface\\AddOns',
    how: 'Paste this into the address bar of a File Explorer window.',
  },
  {
    system: 'Mac',
    path: '/Applications/World of Warcraft/_forever_/Interface/AddOns',
    how: 'In Finder, press Cmd+Shift+G and paste this.',
  },
]

function Addon() {
  const { site } = Route.useRouteContext()
  const officer = site.viewer?.officer === true
  return (
    <div className="mx-auto max-w-3xl space-y-4">
      <Card title={`The ${site.name} addon`}>
        <p className="text-sm text-stone-300">
          A small addon that reads your professions and recipes in game, so the
          guild’s site knows who can make what without anyone typing it in. It
          tells guildmates who have the addon what the character you are playing
          can make, and sends nothing anywhere else. Type{' '}
          <code className="text-sky-300">/gh share off</code> in game to stop
          that. It never records officer notes.
        </p>
        <div className="mt-4 flex flex-wrap items-center gap-3">
          <a
            href={`/${ADDON_FOLDER}.zip`}
            download
            className="rounded bg-amber-500 px-4 py-2 font-medium text-(--on-amber) hover:bg-amber-400"
          >
            Download the addon
          </a>
          <span className="text-sm text-stone-400">
            Version {ADDON_VERSION} · works on Windows and Mac
          </span>
        </div>
      </Card>

      <Card title="Install it">
        <ol className="list-decimal space-y-3 pl-5 text-sm text-stone-300">
          <li>
            Close the game, then download the addon with the button above. You
            get a file called <code className={code}>{ADDON_FOLDER}.zip</code>.
          </li>
          <li>
            Open your game’s AddOns folder:
            <ul className="mt-2 space-y-2">
              {FOLDERS.map((f) => (
                <li key={f.system}>
                  <span className="font-medium text-stone-200">
                    {f.system}:
                  </span>{' '}
                  <code className={`${code} break-all`}>{f.path}</code>
                  <span className="block text-xs text-stone-500">{f.how}</span>
                </li>
              ))}
            </ul>
            <span className="mt-2 block text-xs text-stone-500">
              Installed the game somewhere else? In the Battle.net app, click
              the cog next to Play and choose “Show in Explorer” (or “Reveal in
              Finder”), then open <code>_forever_</code>, <code>Interface</code>
              , <code>AddOns</code>.
            </span>
          </li>
          <li>
            Unzip the download and move the{' '}
            <code className={code}>{ADDON_FOLDER}</code> folder into AddOns. The
            folder must sit directly inside AddOns, not inside another folder.
          </li>
          <li>
            Start the game. On the character screen, press AddOns and make sure{' '}
            <span className="text-stone-100">Mankrik’s Fluffers Guildhall</span>{' '}
            is ticked. In game, typing{' '}
            <code className={code}>{ADDON_COMMAND}</code> should answer in chat.
          </li>
        </ol>
      </Card>

      <Card title="Use it">
        <ol className="list-decimal space-y-2 pl-5 text-sm text-stone-300">
          <li>
            Open each of your profession windows once on each character. A “Save
            professions” button appears when there is something new: press it.
            (It reloads your interface, which is how the game saves.)
          </li>
          <li>
            On the{' '}
            <Link to="/characters" className="text-sky-300 hover:underline">
              My characters
            </Link>{' '}
            page (your name, top right), under “Your professions”, choose the
            file the game saved:{' '}
            <code className={`${code} break-all`}>
              WTF/Account/&lt;your account&gt;/SavedVariables/{ADDON_FOLDER}
              .lua
            </code>{' '}
            in the <code>_forever_</code> folder.
          </li>
          <li>
            Do the same whenever you learn recipes or level a profession. The
            button tells you when.
          </li>
        </ol>
        {officer && (
          <p className="mt-3 text-sm text-stone-400">
            Officers: open the guild roster and the bank tabs too, and upload on
            the{' '}
            <Link to="/sync" className="text-sky-300 hover:underline">
              Sync
            </Link>{' '}
            page instead, which sends everything in one go. On raid night,{' '}
            <code className={code}>{ADDON_COMMAND} raid</code> takes the roster
            from the Events page.
          </p>
        )}
      </Card>

      <Card title="Update it">
        <p className="text-sm text-stone-300">
          Download again and replace the{' '}
          <code className={code}>{ADDON_FOLDER}</code> folder with the new one,
          then restart the game. Nothing you saved is lost: that lives in a
          different folder. The site tells you when an upload came from an old
          version.
        </p>
      </Card>
    </div>
  )
}
