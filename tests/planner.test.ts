// The planner board's moves (src/lib/events.ts), which the page makes by
// drag or by pressing.
// Run with: npm run test:site
import assert from 'node:assert/strict'
import { test } from 'node:test'

import { movePick, placePick } from '../src/lib/events'
import type { Pick } from '../src/lib/events'

// Characters 1 and 2 are the same player's; 3 is another's; 4 is unclaimed.
const ownerOf = (id: number | null) =>
  id === 1 || id === 2 ? 10 : id === 3 ? 11 : null
const pick = (
  position: number,
  characterId: number | null,
  role: Pick['role'] = 'damage',
  guestName = '',
): Pick => ({ position, characterId, role, guestName })
const board = (picks: Array<Pick> | string) => {
  assert.ok(typeof picks !== 'string', String(picks))
  return [...picks]
    .sort((a, b) => a.position - b.position)
    .map((p) => `${p.position}:${p.characterId ?? p.guestName}:${p.role}`)
    .join(' ')
}

test('someone goes to the first open place, or the place named', () => {
  const start = [pick(0, 3), pick(2, 4)]
  assert.equal(
    board(placePick(start, pick(0, 1, 'tank'), null, 5, ownerOf)),
    '0:3:damage 1:1:tank 2:4:damage',
  )
  assert.equal(
    board(placePick(start, pick(0, 1, 'tank'), 4, 5, ownerOf)),
    '0:3:damage 2:4:damage 4:1:tank',
  )
})

test('placing onto a taken place benches whoever was there', () => {
  assert.equal(
    board(placePick([pick(0, 3), pick(1, 4)], pick(0, 1), 1, 5, ownerOf)),
    '0:3:damage 1:1:damage',
  )
})

test('a player holds one place: their other character takes it over', () => {
  // Character 1 is in place 3; the same player's character 2 is put in 0.
  assert.equal(
    board(placePick([pick(3, 1, 'tank')], pick(0, 2, 'healer'), 0, 5, ownerOf)),
    '0:2:healer',
  )
  // Placing the same character again moves it rather than doubling it.
  assert.equal(
    board(placePick([pick(3, 4)], pick(0, 4), null, 5, ownerOf)),
    '0:4:damage',
  )
})

test('guests do not push each other out', () => {
  assert.equal(
    board(
      placePick(
        [pick(0, null, 'damage', 'Zed')],
        pick(0, null, 'healer', 'Yan'),
        null,
        5,
        ownerOf,
      ),
    ),
    '0:Zed:damage 1:Yan:healer',
  )
})

test('a full raid says so, and a place outside it is refused', () => {
  const full = [pick(0, 3), pick(1, 4)]
  assert.equal(typeof placePick(full, pick(0, 1), null, 2, ownerOf), 'string')
  assert.equal(typeof placePick([], pick(0, 1), 7, 2, ownerOf), 'string')
})

test('two filled places swap; a move to an open place leaves the old one open', () => {
  const start = [pick(0, 3, 'tank'), pick(1, 4)]
  assert.equal(board(movePick(start, 0, 1)), '0:4:damage 1:3:tank')
  assert.equal(board(movePick(start, 0, 4)), '1:4:damage 4:3:tank')
})
