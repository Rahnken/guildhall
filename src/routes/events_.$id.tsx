import { Link, createFileRoute, redirect } from '@tanstack/react-router'

import { EventCard } from '../components/EventCard'
import { RaidPlanner } from '../components/RaidPlanner'
import { Card } from '../components/ui'
import { raidSize } from '../lib/events'
import { getEvent } from '../server/events.functions'

/** One event's own page: its replies, and for officers the raid planner. */
export const Route = createFileRoute('/events_/$id')({
  beforeLoad: ({ context }) => {
    if (!context.site.viewer) throw redirect({ to: '/' })
  },
  loader: ({ params }) => getEvent({ data: { id: Number(params.id) } }),
  component: EventPage,
})

function EventPage() {
  const { events, characters, officer, templates, channels, guild } =
    Route.useLoaderData()
  const event = events.at(0)
  const back = (
    <Link to="/events" className="text-sm text-sky-300 hover:underline">
      ← All events
    </Link>
  )

  if (!event)
    return (
      <div className="space-y-4">
        {back}
        <Card title="Event">
          <p className="text-sm text-stone-400">
            There is no such event. It may have been deleted.
          </p>
        </Card>
      </div>
    )

  const planning = officer && raidSize(event) > 0
  return (
    <div className="space-y-4">
      {back}
      <EventCard
        // A changed raid size starts the planner afresh.
        key={`${event.id} ${raidSize(event)}`}
        event={event}
        characters={characters}
        officer={officer}
        templates={templates}
        channels={channels}
        page
      >
        {planning && <RaidPlanner event={event} guild={guild} />}
      </EventCard>
    </div>
  )
}
