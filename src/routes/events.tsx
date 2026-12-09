import { createFileRoute, redirect } from '@tanstack/react-router'
import { useState } from 'react'

import { EventCard, EventForm } from '../components/EventCard'
import { Button, Card } from '../components/ui'
import { getEvents } from '../server/events.functions'

export const Route = createFileRoute('/events')({
  beforeLoad: ({ context }) => {
    if (!context.site.viewer) throw redirect({ to: '/' })
  },
  // `?new=1` opens the new-event form: where `/event` in Discord points.
  validateSearch: (search: Record<string, unknown>): { new?: 1 } =>
    search.new === 1 || search.new === '1' ? { new: 1 } : {},
  loader: () => getEvents(),
  component: Events,
})

function Events() {
  const { events, characters, officer, templates, channels } =
    Route.useLoaderData()
  const search = Route.useSearch()
  const [adding, setAdding] = useState(officer && search.new === 1)

  return (
    <div className="space-y-4">
      <Card
        title="Events"
        actions={
          officer &&
          !adding && <Button onClick={() => setAdding(true)}>New event</Button>
        }
      >
        <p className="text-sm text-stone-400">
          What the guild is doing together. Times are shown in your own time
          zone. Say whether you are coming, on which character and in which
          role, so the group can be planned. If you could bring more than one,
          list them in the order you would prefer.
        </p>
        {adding && (
          <div className="mt-4 border-t border-stone-800 pt-4">
            <EventForm
              templates={templates}
              channels={channels}
              onDone={() => setAdding(false)}
            />
          </div>
        )}
        {events.length === 0 && !adding && (
          <p className="pt-4 text-sm text-stone-500">
            Nothing is planned yet.
            {officer && ' “New event” adds the first one.'}
          </p>
        )}
      </Card>
      {events.map((event) => (
        <EventCard
          key={event.id}
          event={event}
          characters={characters}
          officer={officer}
          templates={templates}
          channels={channels}
        />
      ))}
    </div>
  )
}
