import { Link, createFileRoute } from '@tanstack/react-router'

import { Card } from '../components/ui'
import { ADDON_CHANGELOG } from '../lib/addonChangelog'
import { ADDON_VERSION } from '../lib/addonVersion'
import type { AddonRelease } from '../lib/addonChangelog'
import {
  ADDON_COMMAND,
  ADDON_CURSEFORGE_URL,
  ADDON_FOLDER,
} from '../lib/wow/addon'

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

/** A note with its `code` parts drawn as code. */
const Note = ({ text }: { text: string }) => (
  <>
    {text.split('`').map((part, i) =>
      i % 2 === 1 ? (
        <code key={i} className="text-sky-300">
          {part}
        </code>
      ) : (
        part
      ),
    )}
  </>
)

const releaseDate = (date: string) =>
  new Date(`${date}T12:00:00Z`).toLocaleDateString('en-CA', {
    dateStyle: 'medium',
    timeZone: 'UTC',
  })

function Release({ release }: { release: AddonRelease }) {
  return (
    <li>
      <p className="text-sm font-medium text-stone-100">
        {release.version}{' '}
        <span className="font-normal text-stone-500">
          · {releaseDate(release.date)}
        </span>
      </p>
      <ul className="mt-1 list-disc space-y-1 pl-5 text-sm text-stone-300">
        {release.changes.map((change) => (
          <li key={change}>
            <Note text={change} />
          </li>
        ))}
      </ul>
    </li>
  )
}

/** How many versions are shown before "Earlier versions". */
const RECENT = 3

function Addon() {
  const { site } = Route.useRouteContext()
  const officer = site.viewer?.officer === true
  return (
    <div className="mx-auto max-w-6xl space-y-4">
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
            href={ADDON_CURSEFORGE_URL}
            target="_blank"
            rel="noreferrer"
            className="rounded bg-amber-500 px-4 py-2 font-medium text-(--on-amber) hover:bg-amber-400"
          >
            Get it on CurseForge
          </a>
          <a
            href={`/${ADDON_FOLDER}.zip`}
            download
            className="rounded border border-stone-700 px-4 py-2 text-sm font-medium text-stone-200 hover:bg-stone-800"
          >
            Or download the zip
          </a>
          <span className="text-sm text-stone-400">
            Version {ADDON_VERSION} · works on Windows and Mac
          </span>
        </div>
      </Card>

      <div className="grid items-start gap-4 lg:grid-cols-2">
        <div className="space-y-4">
          <Card title="Install it with CurseForge">
            <p className="text-sm text-stone-300">
              The easy way, and the one that keeps the addon up to date for you.
            </p>
            <ol className="mt-3 list-decimal space-y-2 pl-5 text-sm text-stone-300">
              <li>
                Close the game. If you do not have the CurseForge app, get it
                from{' '}
                <a
                  href="https://www.curseforge.com/download/app"
                  target="_blank"
                  rel="noreferrer"
                  className="text-sky-300 hover:underline"
                >
                  curseforge.com
                </a>{' '}
                and let it find your World of Warcraft install.
              </li>
              <li>
                Open{' '}
                <a
                  href={ADDON_CURSEFORGE_URL}
                  target="_blank"
                  rel="noreferrer"
                  className="text-sky-300 hover:underline"
                >
                  the addon’s CurseForge page
                </a>{' '}
                and press Install. The addon is not in CurseForge’s search, so
                use this link.
              </li>
              <li>
                Start the game. On the character screen, press AddOns and make
                sure{' '}
                <span className="text-stone-100">
                  Mankrik’s Fluffers Guildhall
                </span>{' '}
                is ticked. In game, typing{' '}
                <code className={code}>{ADDON_COMMAND}</code> should answer in
                chat.
              </li>
            </ol>
          </Card>

          <Card title="Or install it by hand">
            <details>
              <summary className="cursor-pointer text-sm text-sky-300 hover:underline">
                Show the steps
              </summary>
              <ol className="mt-3 list-decimal space-y-3 pl-5 text-sm text-stone-300">
                <li>
                  Close the game, then download the zip with the button above.
                  You get a file called{' '}
                  <code className={code}>{ADDON_FOLDER}.zip</code>.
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
                        <span className="block text-xs text-stone-500">
                          {f.how}
                        </span>
                      </li>
                    ))}
                  </ul>
                  <span className="mt-2 block text-xs text-stone-500">
                    Installed the game somewhere else? In the Battle.net app,
                    click the cog next to Play and choose “Show in Explorer” (or
                    “Reveal in Finder”), then open <code>_forever_</code>,{' '}
                    <code>Interface</code>, <code>AddOns</code>.
                  </span>
                </li>
                <li>
                  Unzip the download and move the{' '}
                  <code className={code}>{ADDON_FOLDER}</code> folder into
                  AddOns. The folder must sit directly inside AddOns, not inside
                  another folder.
                </li>
                <li>
                  Start the game and check the addon is ticked on the character
                  screen, as above.
                </li>
              </ol>
            </details>
          </Card>

          <Card title="Update it">
            <p className="text-sm text-stone-300">
              With CurseForge, press Update in the app when it offers one. By
              hand, download the zip again and replace the{' '}
              <code className={code}>{ADDON_FOLDER}</code> folder with the new
              one. Either way, close the game first and start it again
              afterwards: reloading the interface is not enough for a new
              version. Nothing you saved is lost: that lives in a different
              folder. The site tells you when an upload came from an old
              version.
            </p>
            <p className="mt-2 text-xs text-stone-500">
              A new version can take a little while to appear on CurseForge
              after it is here.
            </p>
          </Card>
        </div>
        <div className="space-y-4">
          <Card title="Use it">
            <ol className="list-decimal space-y-2 pl-5 text-sm text-stone-300">
              <li>
                Open each of your profession windows once on each character, so
                the addon can read your recipes.
              </li>
              <li>
                That is all. The addon tells your guildmates’ copies what the
                character you are playing can make, and the site gets it with an
                officer’s next upload. Nothing is sent outside the guild.
              </li>
              <li>
                Open the window again after you learn recipes or level a
                profession.
              </li>
            </ol>
            <p className="mt-3 text-sm text-stone-400">
              It needs an officer with the addon online at the same time as you,
              so it can take a day or so to show up.{' '}
              <code className={code}>{ADDON_COMMAND} share off</code> stops your
              copy telling the guild.
            </p>
            <details className="mt-3 text-sm text-stone-300">
              <summary className="cursor-pointer text-sky-300 hover:underline">
                Not showing up, or want it there now? Upload it yourself
              </summary>
              <ol className="mt-2 list-decimal space-y-2 pl-5">
                <li>
                  Press the “Save professions” button that appears after you
                  open a profession window. (It reloads your interface, which is
                  how the game saves.)
                </li>
                <li>
                  On the{' '}
                  <Link
                    to="/characters"
                    className="text-sky-300 hover:underline"
                  >
                    My characters
                  </Link>{' '}
                  page (your name, top right), under “Your professions”, choose
                  the file the game saved:{' '}
                  <code className={`${code} break-all`}>
                    WTF/Account/&lt;your account&gt;/SavedVariables/
                    {ADDON_FOLDER}
                    .lua
                  </code>{' '}
                  in the <code>_forever_</code> folder.
                </li>
              </ol>
            </details>
            {officer && (
              <p className="mt-3 text-sm text-stone-400">
                Officers: open the guild roster and the bank tabs too, and
                upload on the{' '}
                <Link to="/sync" className="text-sky-300 hover:underline">
                  Sync
                </Link>{' '}
                page, which sends everything in one go, including what your copy
                heard from members. On raid night,{' '}
                <code className={code}>{ADDON_COMMAND} raid</code> takes the
                roster from the Events page.
              </p>
            )}
          </Card>

          <Card title="What’s new">
            <ul className="space-y-3">
              {ADDON_CHANGELOG.slice(0, RECENT).map((release) => (
                <Release key={release.version} release={release} />
              ))}
            </ul>
            {ADDON_CHANGELOG.length > RECENT && (
              <details className="mt-3">
                <summary className="cursor-pointer text-sm text-sky-300 hover:underline">
                  Earlier versions
                </summary>
                <ul className="mt-3 space-y-3">
                  {ADDON_CHANGELOG.slice(RECENT).map((release) => (
                    <Release key={release.version} release={release} />
                  ))}
                </ul>
              </details>
            )}
          </Card>
        </div>
      </div>
    </div>
  )
}
