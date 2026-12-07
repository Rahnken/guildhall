/**
 * The version of the addon this site was built with, which is the one its
 * download holds. Read from the addon's own .toc file, so there is one place
 * to change it. Only for code Vite builds: the sync script cannot import it.
 */
import toc from '../../addon/MankriksFluffers/MankriksFluffers.toc?raw'

export const ADDON_VERSION = /^## Version: *(.+)$/m.exec(toc)?.[1].trim() ?? ''
