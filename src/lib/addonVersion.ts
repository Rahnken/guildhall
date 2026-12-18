/**
 * The version of the addon this site was built with, which is the one its
 * download holds. Read from the addon's own .toc file, so there is one place
 * to change it. Only for code Vite builds: the sync script cannot import it.
 */
import toc from '../../addon/MankriksFluffers/MankriksFluffers.toc?raw'

/** The addon's name as players see it: the .toc's Title, colour codes off. */
export const ADDON_NAME =
  /^## Title: *(.+)$/m
    .exec(toc)?.[1]
    .replace(/\|c[0-9a-f]{8}|\|r/gi, '')
    .trim() ?? 'Guildhall Companion'

export const ADDON_VERSION = /^## Version: *(.+)$/m.exec(toc)?.[1].trim() ?? ''
