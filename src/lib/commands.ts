/**
 * Discord slash command definitions: what `npm run discord:register` sends to
 * Discord. src/server/commands.server.ts answers them.
 */
const STRING = 3

/** A character name, with suggestions as it is typed. */
const character = (description: string) => ({
  type: STRING,
  name: 'character',
  description,
  required: true,
  autocomplete: true,
})

export const COMMANDS = [
  {
    name: 'roster',
    description: 'Guild roster summary: members, classes and highest levels',
  },
  {
    name: 'who',
    description: 'Look up a guild member’s character',
    options: [
      {
        type: STRING,
        name: 'name',
        description: 'Character name, or part of it',
        required: true,
      },
    ],
  },
  {
    name: 'claim',
    description: 'Say one of the guild’s characters is yours',
    options: [character('Your character’s name')],
  },
  {
    name: 'unclaim',
    description: 'Say a character is not yours after all',
    options: [character('One of your characters')],
  },
  {
    name: 'main',
    description: 'Choose which of your characters is your main',
    options: [character('One of your characters')],
  },
  {
    name: 'characters',
    description: 'List the characters you have claimed',
  },
  {
    name: 'bank',
    description: 'Search the guild bank, or list its tabs',
    options: [
      {
        type: STRING,
        name: 'item',
        description: 'Item name, or part of it',
        required: false,
      },
    ],
  },
  {
    name: 'events',
    description: 'What the guild has planned, and who is coming',
  },
  {
    name: 'event',
    description: 'Officers: plan a new event (opens the form on the site)',
  },
  {
    name: 'addon',
    description: 'Where to get the guild’s addon, and how to install it',
  },
]
