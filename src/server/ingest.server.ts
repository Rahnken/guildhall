/** Stores an uploaded snapshot and announces what changed. */
import { prisma } from '#/db'
import { parseSnapshot } from '#/lib/snapshot'
import { IN_GUILD, KEEP_LEAVERS_DAYS } from './characters.server'
import { recipeBySpell, recipesMaking } from './crafting.server'
import { postToChannel } from './discord.server'

export type IngestResult = {
  roster: 'updated' | 'unchanged' | 'absent'
  members: number
  joined: Array<string>
  left: Array<string>
  milestones: Array<{ name: string; level: number }>
  bankTabsUpdated: number
  /** Raids whose attendance this upload set or brought up to date. */
  raidsRecorded: number
  /** Professions added, removed or given a newer level by the guild list. */
  professionsUpdated: number
  /** Professions heard from other addons that were newer than what was held. */
  recipeListsHeard: number
  /** The name the guild had before, when this upload showed it has a new one. */
  renamedFrom?: string
}

/** A refusal the uploader should see as-is (wrong guild, bad timestamps). */
export class IngestRefused extends Error {}

const MILESTONE_EVERY = 10
const names = (list: Array<string>) =>
  list.length > 15
    ? `${list.slice(0, 15).join(', ')} and ${list.length - 15} more`
    : list.join(', ')

export async function ingest(
  input: unknown,
  uploadedBy: string,
): Promise<IngestResult> {
  let snapshot
  try {
    snapshot = parseSnapshot(input)
  } catch (error) {
    throw new IngestRefused(
      error instanceof Error ? error.message : 'Bad snapshot',
    )
  }

  const tomorrow = Date.now() / 1000 + 24 * 60 * 60
  if ((snapshot.roster?.capturedAt ?? 0) > tomorrow)
    throw new IngestRefused('Snapshot is dated in the future')

  const result = await prisma.$transaction(async (tx) => {
    const guild = await tx.guild.findUnique({ where: { id: 1 } })
    // An officer's alt in another guild must not replace this guild's roster.
    // The realm only counts when both sides have one: the Forever client
    // sometimes reports none, and the guild's name is then all there is.
    const otherRealm =
      guild?.realm && snapshot.guild.realm
        ? guild.realm !== snapshot.guild.realm
        : false
    // A guild can be made to change its name in game. An upload under
    // another name is this guild renamed when its roster is newer than the
    // one held and still has at least half of the members held; an alt's
    // other guild shares almost nobody. Anything else is refused.
    let renamedFrom: string | undefined
    if (guild && guild.name !== snapshot.guild.name && !otherRealm) {
      const uploaded = snapshot.roster
      const newer =
        uploaded &&
        (!guild.rosterAt ||
          new Date(uploaded.capturedAt * 1000) > guild.rosterAt)
      if (uploaded && newer) {
        const now = new Set(uploaded.members.map((m) => m.name))
        const held = await tx.character.findMany({
          where: IN_GUILD,
          select: { name: true },
        })
        const still = held.filter((c) => now.has(c.name)).length
        if (held.length > 0 && still * 2 >= held.length)
          renamedFrom = guild.name
      }
    }
    if (
      guild &&
      !renamedFrom &&
      (guild.name !== snapshot.guild.name || otherRealm)
    )
      throw new IngestRefused(
        `This site is for ${guild.name} (${guild.realm}), not ${snapshot.guild.name} (${snapshot.guild.realm || 'no realm given'})`,
      )
    if (renamedFrom) {
      // The public name follows, unless officers had written their own.
      await tx.siteSettings.updateMany({
        where: { id: 1, name: renamedFrom },
        data: { name: snapshot.guild.name },
      })
    }

    const out: IngestResult = {
      roster: snapshot.roster ? 'unchanged' : 'absent',
      members: 0,
      joined: [],
      left: [],
      milestones: [],
      bankTabsUpdated: 0,
      raidsRecorded: 0,
      professionsUpdated: 0,
      recipeListsHeard: 0,
      renamedFrom,
    }

    const roster = snapshot.roster
    const rosterAt = roster && new Date(roster.capturedAt * 1000)
    const rosterIsNewer =
      rosterAt !== null && (!guild?.rosterAt || rosterAt > guild.rosterAt)

    if (roster && rosterIsNewer) {
      const before = new Map(
        (await tx.character.findMany()).map((c) => [c.name, c]),
      )
      const firstUpload = before.size === 0
      for (const member of roster.members) {
        const known = before.get(member.name)
        // Someone kept after leaving who is back has joined again, with
        // their claim and recipes as they were.
        if (!known || known.leftAt) {
          if (!firstUpload) out.joined.push(member.name)
        } else if (
          Math.floor(member.level / MILESTONE_EVERY) >
          Math.floor(known.level / MILESTONE_EVERY)
        )
          out.milestones.push({ name: member.name, level: member.level })
        await tx.character.upsert({
          where: { name: member.name },
          create: member,
          update: { ...member, leftAt: null },
        })
      }
      const current = new Set(roster.members.map((m) => m.name))
      out.left = [...before.values()]
        .filter((c) => !c.leftAt && !current.has(c.name))
        .map((c) => c.name)
      if (out.left.length > 0) {
        // Kept, not deleted: a claim and its recipes survive a short
        // absence. Their places in events still to come open up at once.
        const gone = { character: { name: { in: out.left } } }
        const ahead = {
          OR: [{ startsAt: null }, { startsAt: { gt: new Date() } }],
        }
        await tx.character.updateMany({
          where: { name: { in: out.left } },
          data: { leftAt: rosterAt, online: false },
        })
        await tx.rosterSlot.deleteMany({ where: { ...gone, event: ahead } })
        await tx.eventOffer.deleteMany({
          where: { ...gone, signup: { event: ahead } },
        })
      }
      // Forgotten for good once they have been gone long enough.
      await tx.character.deleteMany({
        where: {
          leftAt: {
            lt: new Date(
              rosterAt.getTime() - KEEP_LEAVERS_DAYS * 24 * 60 * 60 * 1000,
            ),
          },
        },
      })
      out.roster = 'updated'
    }

    for (const tab of snapshot.bank.tabs) {
      const scannedAt = new Date(tab.scannedAt * 1000)
      const known = await tx.bankTab.findUnique({ where: { index: tab.index } })
      if (known && known.scannedAt >= scannedAt) continue
      await tx.bankTab.deleteMany({ where: { index: tab.index } })
      await tx.bankTab.create({
        data: {
          index: tab.index,
          name: tab.name,
          scannedAt,
          items: { create: tab.items },
        },
      })
      out.bankTabsUpdated++
    }
    // Tabs the guild no longer has.
    if (snapshot.bank.tabCount !== null && out.bankTabsUpdated > 0)
      await tx.bankTab.deleteMany({
        where: { index: { gt: snapshot.bank.tabCount } },
      })

    // Who came to each raid. Only the roster the site has counts: a place
    // is marked as attended or not, and anyone else seen is ignored.
    for (const raid of snapshot.raids) {
      const recordedAt = new Date(raid.recordedAt * 1000)
      const event = await tx.event.findUnique({
        where: { id: raid.eventId },
        include: { slots: { include: { character: true } } },
      })
      if (!event || event.slots.length === 0) continue
      if (event.attendanceAt && event.attendanceAt >= recordedAt) continue
      const seen = new Set(raid.seen.map((name) => name.toLowerCase()))
      for (const slot of event.slots)
        if (slot.character)
          await tx.rosterSlot.update({
            where: { id: slot.id },
            data: { attended: seen.has(slot.character.name.toLowerCase()) },
          })
      await tx.event.update({
        where: { id: event.id },
        data: { attendanceAt: recordedAt, attendanceBy: uploadedBy },
      })
      out.raidsRecorded++
    }

    // The game's guild profession list: who has what. It is the whole guild
    // at once, so within the professions it covers a character it does not
    // name has dropped that profession. A fact with a newer date (a
    // character's own upload since) is left alone.
    const scan = snapshot.professions
    const scanAt = scan && new Date(scan.capturedAt * 1000)
    const scanIsNewer =
      scanAt !== null && (!guild?.professionsAt || scanAt > guild.professionsAt)
    const characterIds = new Map(
      (
        await tx.character.findMany({
          where: IN_GUILD,
          select: { id: true, name: true },
        })
      ).map((c) => [c.name, c.id]),
    )
    // The Forever client reports every level in that list as 1, whatever it
    // really is. A list like that says who has a profession and nothing
    // about levels: it must not replace a real level with 1.
    const levelsKnown = scan?.members.some((m) => m.skill > 1) ?? false
    if (scan && scanAt && scanIsNewer) {
      const held = await tx.profession.findMany()
      const heldBy = new Map(
        held.map((p) => [`${p.characterId}\t${p.name}`, p]),
      )
      const named = new Set<string>()
      for (const member of scan.members) {
        const characterId = characterIds.get(member.name)
        if (characterId === undefined) continue
        const key = `${characterId}\t${member.profession}`
        named.add(key)
        const known = heldBy.get(key)
        if (!known) {
          await tx.profession.create({
            data: {
              characterId,
              name: member.profession,
              // 0 is "not known".
              skill: levelsKnown ? member.skill : 0,
              maxSkill: 0,
              scannedAt: scanAt,
            },
          })
          out.professionsUpdated++
        } else if (
          levelsKnown &&
          // A level of 0 is a placeholder: no level is known yet.
          (known.scannedAt < scanAt || known.skill === 0) &&
          known.skill !== member.skill
        ) {
          await tx.profession.update({
            where: { id: known.id },
            data: {
              skill: member.skill,
              // The list gives no maximum; keep the one held while it fits.
              maxSkill: known.maxSkill >= member.skill ? known.maxSkill : 0,
              scannedAt: scanAt,
            },
          })
          out.professionsUpdated++
        }
      }
      const dropped = held.filter(
        (p) =>
          scan.listed.includes(p.name) &&
          !named.has(`${p.characterId}\t${p.name}`) &&
          p.scannedAt < scanAt,
      )
      if (dropped.length > 0) {
        await tx.profession.deleteMany({
          where: { id: { in: dropped.map((p) => p.id) } },
        })
        out.professionsUpdated += dropped.length
      }
    }

    // What other addons sent to the guild. OneForAll sends a recipe list and
    // nothing else. A character's own copy of this addon sends the level
    // too, dated by when that copy read it, so it stands beside an upload
    // of the character's own file: the newer of the two wins, level and
    // recipes each by their own date. Neither claims a character.
    for (const list of snapshot.heard) {
      const characterId = characterIds.get(list.name)
      if (characterId === undefined) continue
      const heardAt = new Date(list.heardAt * 1000)
      if (heardAt.getTime() > Date.now() + 24 * 60 * 60 * 1000) continue
      const ours = list.from === 'guildhall'
      const spellIds = [
        ...new Set([
          ...list.spellIds.filter(
            (id) => recipeBySpell.get(id)?.profession === list.profession,
          ),
          ...list.itemIds.flatMap((itemId) =>
            recipesMaking(list.profession, itemId)
              .filter(
                (r) => !r.side || snapshot.guild.faction.startsWith(r.side),
              )
              .map((r) => r.spellId),
          ),
        ]),
      ]
      // Ids the site's recipe list does not have: nothing to show for them.
      const given = list.spellIds.length + list.itemIds.length
      const unreadable = given > 0 && spellIds.length === 0
      const known = await tx.profession.findUnique({
        where: {
          characterId_name: { characterId, name: list.profession },
        },
      })
      // A level of 0 held is a placeholder: no level is known yet.
      const level =
        ours &&
        list.skill > 0 &&
        (!known || known.skill === 0 || known.scannedAt < heardAt)
          ? { skill: list.skill, maxSkill: list.max, scannedAt: heardAt }
          : null
      // No recipes from this addon means none were read (a gathering skill,
      // or a window never opened): that is not a list.
      const recipes =
        !unreadable &&
        (given > 0 || !ours) &&
        !(known?.recipesAt && known.recipesAt >= heardAt)
          ? { recipesSource: list.from, recipesAt: heardAt }
          : null
      if (!level && !recipes) continue
      const saved = known
        ? await tx.profession.update({
            where: { id: known.id },
            data: { ...level, ...recipes },
          })
        : await tx.profession.create({
            data: {
              characterId,
              name: list.profession,
              skill: 0,
              maxSkill: 0,
              scannedAt: heardAt,
              ...level,
              ...recipes,
            },
          })
      if (recipes) {
        await tx.knownRecipe.deleteMany({ where: { professionId: saved.id } })
        if (spellIds.length > 0)
          await tx.knownRecipe.createMany({
            data: spellIds.map((spellId) => ({
              professionId: saved.id,
              spellId,
            })),
          })
      }
      out.recipeListsHeard++
    }

    const facts = {
      name: snapshot.guild.name,
      // A blank realm must not wipe the one already known.
      realm: snapshot.guild.realm || guild?.realm || '',
      faction: snapshot.guild.faction,
      ...(roster && rosterIsNewer
        ? {
            rosterAt,
            rosterBy: roster.capturedBy,
            // An older addon sends none: keep what is held.
            ...(roster.motd !== null ? { motd: roster.motd } : {}),
          }
        : {}),
      ...(out.bankTabsUpdated > 0 && snapshot.bank.money !== null
        ? { bankCopper: BigInt(snapshot.bank.money) }
        : {}),
      ...(scan && scanAt && scanIsNewer
        ? { professionsAt: scanAt, professionsBy: scan.capturedBy }
        : {}),
    }
    await tx.guild.upsert({
      where: { id: 1 },
      create: { id: 1, ...facts },
      update: facts,
    })

    out.members = await tx.character.count({ where: IN_GUILD })
    // Repeat uploads of the same data are not worth a history row.
    if (
      out.roster === 'updated' ||
      out.bankTabsUpdated > 0 ||
      out.raidsRecorded > 0 ||
      out.professionsUpdated > 0 ||
      out.recipeListsHeard > 0 ||
      out.renamedFrom
    )
      await tx.syncLog.create({
        data: { uploadedBy, summary: summarize(out) },
      })
    return out
  })

  await announce(result)
  return result
}

export function summarize(r: IngestResult): string {
  const parts = []
  if (r.renamedFrom) parts.push(`guild renamed from ${r.renamedFrom}`)
  if (r.roster === 'updated') {
    parts.push(`roster updated (${r.members} members)`)
    if (r.joined.length) parts.push(`${r.joined.length} joined`)
    if (r.left.length) parts.push(`${r.left.length} left`)
  } else if (r.roster === 'unchanged') parts.push('roster not newer, kept')
  if (r.bankTabsUpdated)
    parts.push(
      `${r.bankTabsUpdated} bank tab${r.bankTabsUpdated === 1 ? '' : 's'} updated`,
    )
  if (r.raidsRecorded)
    parts.push(
      `attendance recorded for ${r.raidsRecorded} raid${r.raidsRecorded === 1 ? '' : 's'}`,
    )
  if (r.professionsUpdated)
    parts.push(
      `${r.professionsUpdated} profession${r.professionsUpdated === 1 ? '' : 's'} updated from the guild list`,
    )
  if (r.recipeListsHeard)
    parts.push(
      `${r.recipeListsHeard} profession${r.recipeListsHeard === 1 ? '' : 's'} heard from guildmates’ addons`,
    )
  return parts.join(', ') || 'nothing new'
}

async function announce(r: IngestResult) {
  const lines = []
  if (r.renamedFrom)
    lines.push(`**Renamed:** the guild was ${r.renamedFrom} in game.`)
  if (r.joined.length) lines.push(`**Joined:** ${names(r.joined)}`)
  if (r.left.length) lines.push(`**Left:** ${names(r.left)}`)
  if (r.milestones.length)
    lines.push(
      `**Levelled up:** ${names(r.milestones.map((m) => `${m.name} (${m.level})`))}`,
    )
  if (lines.length) await postToChannel(lines.join('\n'))
}
