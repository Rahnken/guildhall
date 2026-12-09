/**
 * Which characters are whose. A player (a Discord account) has any number
 * of characters and a character has at most one player. Nothing can prove a
 * claim, so it is taken on trust: it is posted to the updates channel and
 * officers can remove it. The site's pages and the Discord commands both
 * come through here.
 */
import { prisma } from '#/db'
import { postToChannel } from './discord.server'

export type Player = { id: string; name: string }

/** The filter for characters in the guild now, not ones kept after leaving. */
export const IN_GUILD = { leftAt: null } as const
/** How long a character that has left the roster is kept. */
export const KEEP_LEAVERS_DAYS = 30

/** A refusal to show the player as it is. */
export class ClaimRefused extends Error {}

/** Lower case that also folds letters such as Ð, which SQLite's own does not. */
const fold = (text: string) => text.trim().toLocaleLowerCase()

/** The player's characters, main first, with any kept after leaving. */
export const charactersOf = (playerId: string) =>
  prisma.character.findMany({
    where: { memberId: playerId },
    orderBy: [{ main: 'desc' }, { name: 'asc' }],
  })

/**
 * The character with exactly this name, whatever its capitals. One kept
 * after leaving is found too, so its owner can still give it up.
 */
export async function characterNamed(name: string) {
  const wanted = fold(name)
  if (!wanted) return null
  const all = await prisma.character.findMany()
  return all.find((c) => fold(c.name) === wanted) ?? null
}

/**
 * Up to 25 character names containing the text, those starting with it
 * first: what Discord shows as suggestions while a name is typed.
 */
export async function suggestNames(
  typed: string,
  which: { unclaimed: true } | { of: string },
): Promise<Array<string>> {
  const wanted = fold(typed)
  const rows = await prisma.character.findMany({
    where:
      'of' in which ? { memberId: which.of } : { memberId: null, ...IN_GUILD },
    select: { name: true },
    orderBy: { name: 'asc' },
  })
  const names = rows
    .map((c) => c.name)
    .filter((name) => fold(name).includes(wanted))
  return [
    ...names.filter((name) => fold(name).startsWith(wanted)),
    ...names.filter((name) => !fold(name).startsWith(wanted)),
  ].slice(0, 25)
}

/**
 * Says a character is the player's. Their first becomes their main. Returns
 * false when it was theirs already.
 */
export async function claim(
  player: Player,
  characterId: number,
): Promise<{ name: string; fresh: boolean; main: boolean }> {
  const result = await prisma.$transaction(async (tx) => {
    await tx.member.upsert({
      where: { id: player.id },
      create: player,
      update: { name: player.name },
    })
    const first =
      (await tx.character.count({ where: { memberId: player.id } })) === 0
    // Only succeeds while unclaimed, so two people cannot both get it.
    const { count } = await tx.character.updateMany({
      where: { id: characterId, memberId: null, ...IN_GUILD },
      data: { memberId: player.id, main: first },
    })
    const character = await tx.character.findUnique({
      where: { id: characterId },
      include: { member: true },
    })
    if (!character)
      throw new ClaimRefused('That character is not on the guild roster.')
    if (count === 0 && !character.memberId)
      throw new ClaimRefused(
        `${character.name} has left the guild, so it cannot be claimed.`,
      )
    if (count === 0 && character.memberId !== player.id)
      throw new ClaimRefused(
        `${character.name} is already claimed by ${character.member?.name ?? 'someone'}. Ask an officer if that is wrong.`,
      )
    return { name: character.name, fresh: count > 0, main: character.main }
  })
  if (result.fresh)
    await postToChannel(`**Claimed:** ${player.name} claimed ${result.name}`)
  return result
}

/**
 * Gives a character up; an officer can do it to anyone's. If it was the
 * player's main, another of theirs takes over, so they are never left with
 * alts and no main.
 */
export async function release(
  player: Player,
  characterId: number,
  officer: boolean,
): Promise<string> {
  return prisma.$transaction(async (tx) => {
    const character = await tx.character.findUnique({
      where: { id: characterId },
    })
    if (!character?.memberId || (!officer && character.memberId !== player.id))
      throw new ClaimRefused('That character is not yours.')
    await tx.character.update({
      where: { id: characterId },
      data: { memberId: null, main: false },
    })
    if (character.main) {
      const next = await tx.character.findFirst({
        where: { memberId: character.memberId, ...IN_GUILD },
        orderBy: [{ level: 'desc' }, { name: 'asc' }],
      })
      if (next)
        await tx.character.update({
          where: { id: next.id },
          data: { main: true },
        })
    }
    return character.name
  })
}

/** Makes one of the player's characters their main; the rest are alts. */
export async function makeMain(
  player: Player,
  characterId: number,
): Promise<string> {
  return prisma.$transaction(async (tx) => {
    const character = await tx.character.findUnique({
      where: { id: characterId },
    })
    if (!character || character.memberId !== player.id)
      throw new ClaimRefused('That character is not yours.')
    await tx.character.updateMany({
      where: { memberId: player.id },
      data: { main: false },
    })
    await tx.character.update({
      where: { id: characterId },
      data: { main: true },
    })
    return character.name
  })
}
