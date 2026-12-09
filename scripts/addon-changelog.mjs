// The addon's changelog (addon/CHANGELOG.md), one section
// per version:
//
//   ## 0.8.1 - 2026-12-10
//
//   - What changed, in words for the players who install it.
//
// `node scripts/addon-changelog.mjs 0.8.1` prints that version's notes, which
// the release workflow sends to CurseForge, and fails when there are none:
// a version is not released without saying what changed.
import { readFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = join(dirname(fileURLToPath(import.meta.url)), '..')
export const CHANGELOG = join(root, 'addon', 'CHANGELOG.md')

/** Every version in the file, newest first as written: { version, date, notes }. */
export function changelog(text = readFileSync(CHANGELOG, 'utf8')) {
  return text
    .split(/^## +/m)
    .slice(1)
    .map((section) => {
      const [heading, ...body] = section.split('\n')
      const [, version = '', date = ''] =
        /^(\d+\.\d+\.\d+)(?: +- +(\d{4}-\d{2}-\d{2}))?\s*$/.exec(heading) ?? []
      return { version, date, notes: body.join('\n').trim() }
    })
}

/** One version's notes; '' when the file has none for it. */
export const notesFor = (version, text) =>
  changelog(text).find((entry) => entry.version === version)?.notes ?? ''

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const version = process.argv[2] ?? ''
  const notes = notesFor(version)
  if (!notes) {
    console.error(
      `No notes for version ${version || '(none given)'} in addon/CHANGELOG.md. Add a "## ${version} - <date>" section saying what changed.`,
    )
    process.exit(1)
  }
  console.log(notes)
}
