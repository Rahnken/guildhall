import { createFileRoute } from '@tanstack/react-router'

import { prisma } from '#/db'
import { raidTick } from '#/server/raids.server'

/** Fly's health check: the server is up and the database file opens. */
export const Route = createFileRoute('/api/health')({
  server: {
    handlers: {
      GET: async () => {
        await prisma.guild.count()
        // Fly asks every 30 seconds, which makes this the site's clock for
        // raid reminders. It never holds the answer up or fails it.
        void raidTick().catch((error) =>
          console.error('Raid tick failed', error),
        )
        return Response.json({ ok: true })
      },
    },
  },
})
