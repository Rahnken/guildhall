/**
 * The companion addon's names, in one place: its folder, the file the game
 * saves for it, and the table inside that file.
 *
 * The addon was plain Guildhall, then Mankrik's Fluffers Guildhall with a
 * folder and saved file named after the guild, to avoid another addon called
 * Guildhall. Players now see it as Guildhall Companion; the folder and saved
 * file keep the guild's old name so nothing a member captured is lost. A file
 * saved by the first one is still read too.
 */
import { parseSavedVariables } from './luaTable'

/** The addon's folder in Interface/AddOns, and the name of its zip. */
export const ADDON_FOLDER = 'MankriksFluffers'

/**
 * The addon's page on CurseForge, where most members get it: the CurseForge
 * app installs it and keeps it up to date. The project is unlisted, so this
 * link is the way in.
 */
export const ADDON_CURSEFORGE_URL =
  'https://www.curseforge.com/wow/addons/mankriks-fluffers-guildhall'

/** Its slash command in game; /fluffers also works. */
export const ADDON_COMMAND = '/gh'

/** SavedVariables file names, newest name first. */
export const SAVED_FILES = ['MankriksFluffers.lua', 'Guildhall.lua']

/**
 * The addon version that saved a file: '' for one from before the addon
 * wrote its version down (0.5.0 and earlier).
 */
export function savedAddonVersion(source: string): string {
  const version = savedData(source).addonVersion
  return typeof version === 'string' ? version.trim().slice(0, 20) : ''
}

/** Whether version `a` comes before `b`, part by part: 0.9.0 before 0.10.0. */
export function isOlderVersion(a: string, b: string): boolean {
  const parts = (v: string) => v.split('.').map((n) => Number.parseInt(n) || 0)
  const [x, y] = [parts(a), parts(b)]
  for (let i = 0; i < Math.max(x.length, y.length); i++) {
    const [m, n] = [x.at(i) ?? 0, y.at(i) ?? 0]
    if (m !== n) return m < n
  }
  return false
}

/** What the addon saved, from the text of its SavedVariables file. */
export function savedData(source: string): Record<string, unknown> {
  const parsed = parseSavedVariables(source)
  const data = parsed.MankriksFluffersDB ?? parsed.GuildhallDB
  return typeof data === 'object' && data !== null && !Array.isArray(data)
    ? data
    : {}
}
