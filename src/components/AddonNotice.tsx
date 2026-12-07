import { Link } from '@tanstack/react-router'

import { ADDON_VERSION } from '../lib/addonVersion'
import { isOlderVersion } from '../lib/wow/addon'

/**
 * Shown after an upload when the file came from an older addon than the one
 * on the Addon page. `saved` is the version the file names: '' for a file
 * from before the addon said, null when no file has been read yet.
 */
export function AddonNotice({ saved }: { saved: string | null }) {
  if (saved === null || !isOlderVersion(saved, ADDON_VERSION)) return null
  return (
    <p className="mt-2 rounded border border-amber-700/60 bg-amber-500/10 px-3 py-2 text-sm text-amber-200">
      That file was saved by {saved ? `version ${saved}` : 'an older version'}{' '}
      of the addon; version {ADDON_VERSION} is out.{' '}
      <Link to="/addon" className="font-medium underline">
        Get the new one
      </Link>
      . It takes a minute and keeps everything you have saved.
    </p>
  )
}
