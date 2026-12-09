// What picked players are told in Discord about a roster
// (src/lib/rosterNotice.ts).
// Run with: npm run test:site
import assert from 'node:assert/strict'
import { test } from 'node:test'

import {
  changedNotice,
  publishedNotice,
  readPlaces,
  rosterChanges,
  rosterPlaces,
} from '../src/lib/rosterNotice'

const slot = (
  position: number,
  role: string,
  name: string,
  memberId: string | null,
  characterId: number | null = position + 1,
) => ({
  position,
  role,
  guestName: characterId === null ? name : '',
  characterId,
  character: characterId === null ? null : { name, memberId },
})
const event = { title: 'Barrow Deeps', startsAt: new Date(1_800_000_000_000) }

const first = rosterPlaces([
  slot(0, 'tank', 'Cairne', '111'),
  slot(1, 'healer', 'Hamuul', '222'),
  slot(5, 'damage', 'Jaina', null),
  slot(6, 'damage', 'Zed', null, null),
])

test('publishing gives each player a line: character, role, group, start', () => {
  const [notice, ...more] = publishedNotice(event, first)
  assert.equal(more.length, 0)
  assert.equal(
    notice.content,
    [
      '**The roster for Barrow Deeps is out.** It starts <t:1800000000:F> (<t:1800000000:R>).',
      '<@111> · **Cairne**, tank, group 1',
      '<@222> · **Hamuul**, healer, group 1',
      // Nobody has claimed Jaina, and a guest has no Discord account here.
      '**Jaina**, damage, group 2',
      '**Zed (guest)**, damage, group 2',
    ].join('\n'),
  )
  assert.deepEqual(notice.users, ['111', '222'])
})

test('afterwards only those with news are told', () => {
  const now = rosterPlaces([
    // Cairne only moved group: not news.
    slot(7, 'tank', 'Cairne', '111'),
    // Hamuul has another role.
    slot(1, 'damage', 'Hamuul', '222'),
    // Thrall is new; Jaina and Zed are off.
    slot(2, 'healer', 'Thrall', '333'),
  ])
  const changes = rosterChanges(first, now)
  assert.deepEqual(
    [changes.added, changes.changed, changes.removed].map((l) =>
      l.map((p) => p.name),
    ),
    [['Thrall'], ['Hamuul'], ['Jaina', 'Zed (guest)']],
  )
  const [notice] = changedNotice(event, first, now)
  assert.equal(
    notice.content,
    [
      '**Roster change for Barrow Deeps**, which starts <t:1800000000:F> (<t:1800000000:R>).',
      '<@333> · **Thrall**, healer, group 1: you are in.',
      '<@222> · **Hamuul**, damage, group 1: your place changed.',
      '**Jaina**: off the roster for now.',
      '**Zed (guest)**: off the roster for now.',
    ].join('\n'),
  )
  assert.deepEqual(notice.users, ['333', '222'])
})

test('a player swapped to their other character is told once, as a change', () => {
  const now = rosterPlaces([
    slot(0, 'tank', 'Baine', '111', 40),
    ...[slot(1, 'healer', 'Hamuul', '222')],
  ])
  const changes = rosterChanges(first.slice(0, 2), now)
  assert.deepEqual(changes.added, [])
  assert.deepEqual(changes.removed, [])
  assert.deepEqual(
    changes.changed.map((p) => p.name),
    ['Baine'],
  )
})

test('changes that cancel out say nothing', () => {
  assert.deepEqual(changedNotice(event, first, first), [])
})

test('a 40-player roster is split so no message is too long', () => {
  const places = rosterPlaces(
    Array.from({ length: 40 }, (_, i) =>
      slot(
        i,
        'damage',
        `Character Number ${i}`,
        String(100000000000000000 + i),
      ),
    ),
  )
  const notices = publishedNotice(event, places)
  assert.ok(notices.length > 1)
  assert.ok(notices.every((n) => n.content.length <= 1900))
  assert.equal(notices.flatMap((n) => n.users).length, 40)
})

test('what was told survives being stored, and nonsense reads as nothing', () => {
  assert.deepEqual(readPlaces(JSON.stringify(first)), first)
  assert.deepEqual(readPlaces(''), [])
  assert.deepEqual(readPlaces('{oops'), [])
})
