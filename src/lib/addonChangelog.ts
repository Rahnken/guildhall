/**
 * What changed in each version of the addon, newest first, for the Addon
 * page. Read from the addon's own CHANGELOG.md, which the release workflow
 * also sends to CurseForge (scripts/addon-changelog.mjs), so there is one
 * place to write it. Only for code Vite builds.
 */
import source from '../../addon/CHANGELOG.md?raw'

export type AddonRelease = {
  version: string
  /** yyyy-mm-dd. */
  date: string
  /** One per bullet, with the Markdown backticks left in. */
  changes: Array<string>
}

export const ADDON_CHANGELOG: Array<AddonRelease> = source
  .split(/^## +/m)
  .slice(1)
  .flatMap((section) => {
    const [heading, ...body] = section.split('\n')
    const match = /^(\d+\.\d+\.\d+) +- +(\d{4}-\d{2}-\d{2})\s*$/.exec(heading)
    if (!match) return []
    const changes = body
      .join('\n')
      .split(/^- +/m)
      .map((line) => line.replace(/\s+/g, ' ').trim())
      .filter(Boolean)
    return [{ version: match[1], date: match[2], changes }]
  })
