// Runs the companion addon against a fake game client (tests/addon.test.lua)
// in a Lua interpreter, since the real client is not available outside the game.
// Run with: npm run test:addon
import { readFileSync } from 'node:fs'
import { createRequire } from 'node:module'

const { lua, lauxlib, lualib, to_luastring } = createRequire(import.meta.url)(
  'fengari',
)

const read = (path) =>
  readFileSync(new URL(path, import.meta.url), 'utf8').replace(/\r\n/g, '\n')

// The game loads an addon file as a function called with its name and a
// shared table; the test file marks where those calls go. RecipeIds.lua is
// left out: the test supplies its own short lists in ADDON_TABLE.
const load = (file) =>
  `(function(...)\n${read(`../addon/MankriksFluffers/${file}`)}\nend)("MankriksFluffers", ADDON_TABLE);`
const test = read('./addon.test.lua').replace(
  'ADDON_SOURCE()',
  () =>
    `${load('MankriksFluffers.lua')}\n${load('Style.lua')}\n${load('Tabs.lua')}\n${load('GuildProfessions.lua')}\n${load('Share.lua')}\n${load('Icons.lua')}\n${load('Raid.lua')}\n${load('Loot.lua')}\n${load('DeathRoll.lua')}\n${load('Button.lua')}\n${load('Window.lua')}`,
)

// Every version says what changed: the release sends these notes to
// CurseForge, and the website's Addon page shows them.
const { changelog, notesFor } = await import('../scripts/addon-changelog.mjs')
const version = /^## Version: *(.+)$/m
  .exec(read('../addon/MankriksFluffers/MankriksFluffers.toc'))?.[1]
  .trim()
if (!notesFor(version)) {
  console.error(
    `Addon test failed: CHANGELOG.md has no notes for version ${version}, the one in the .toc.`,
  )
  process.exit(1)
}
if (changelog()[0].version !== version) {
  console.error(
    `Addon test failed: CHANGELOG.md starts with ${changelog()[0].version}, but the .toc says ${version}. The newest version goes first.`,
  )
  process.exit(1)
}
if (
  changelog().some((entry) => !entry.version || !entry.date || !entry.notes)
) {
  console.error(
    'Addon test failed: a CHANGELOG.md section is not "## x.y.z - yyyy-mm-dd" followed by notes.',
  )
  process.exit(1)
}

const state = lauxlib.luaL_newstate()
lualib.luaL_openlibs(state)
if (lauxlib.luaL_dostring(state, to_luastring(test)) !== 0) {
  console.error(`Addon test failed: ${lua.lua_tojsstring(state, -1)}`)
  process.exit(1)
}
