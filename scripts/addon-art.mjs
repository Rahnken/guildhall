// Draws the pictures the addon's windows are built from: white shapes the
// addon tints, each cut into nine pieces so it stretches to any size
// without its corners stretching (addon/MankriksFluffers/Style.lua).
//
//   npm run addon:art
//
//   round.tga       a filled square with rounded corners, for windows
//   ring.tga        the line round it
//   roundsmall.tga  the same with tighter corners, for buttons
//   ringsmall.tga   the line round that
//
// The game reads TGA, with sides that are a power of two. These are 32-bit,
// not compressed, 32 pixels square; the corners sit in the outer 8 pixels.
import { writeFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const SIZE = 32
const SAMPLES = 8
const folder = join(
  dirname(fileURLToPath(import.meta.url)),
  '..',
  'addon',
  'MankriksFluffers',
)

// True when a point is inside the square, pulled in by `inset` on every
// side, with corners of this radius.
function inside(x, y, radius, inset) {
  const low = inset
  const high = SIZE - inset
  if (x < low || x > high || y < low || y > high) return false
  const cx = Math.min(Math.max(x, low + radius), high - radius)
  const cy = Math.min(Math.max(y, low + radius), high - radius)
  return (x - cx) ** 2 + (y - cy) ** 2 <= radius ** 2
}

// How much of each pixel the shape covers, 0 to 255.
function draw(covers) {
  const pixels = Buffer.alloc(SIZE * SIZE * 4)
  for (let py = 0; py < SIZE; py++) {
    for (let px = 0; px < SIZE; px++) {
      let hits = 0
      for (let sy = 0; sy < SAMPLES; sy++) {
        for (let sx = 0; sx < SAMPLES; sx++) {
          const x = px + (sx + 0.5) / SAMPLES
          const y = py + (sy + 0.5) / SAMPLES
          if (covers(x, y)) hits++
        }
      }
      const at = (py * SIZE + px) * 4
      // White, so the addon's tint is the colour seen.
      pixels[at] = pixels[at + 1] = pixels[at + 2] = 255
      pixels[at + 3] = Math.round((hits / SAMPLES ** 2) * 255)
    }
  }
  return pixels
}

function write(name, pixels) {
  const header = Buffer.alloc(18)
  header[2] = 2 // true colour, not compressed
  header.writeUInt16LE(SIZE, 12)
  header.writeUInt16LE(SIZE, 14)
  header[16] = 32 // bits per pixel
  header[17] = 0x28 // 8 bits of transparency; rows run from the top down
  const file = join(folder, name)
  writeFileSync(file, Buffer.concat([header, pixels]))
  console.log(`Wrote ${file}`)
}

for (const [suffix, radius] of [
  ['', 7],
  ['small', 4],
]) {
  write(
    `round${suffix}.tga`,
    draw((x, y) => inside(x, y, radius, 0)),
  )
  write(
    `ring${suffix}.tga`,
    draw((x, y) => inside(x, y, radius, 0) && !inside(x, y, radius - 1, 1)),
  )
}
