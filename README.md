# Fellowstep

Keeps a questing group together on WoW: Forever and retail WoW.
- **Forever:** install **QuestieDB** too. It has the quest chains. Questie itself is optional.
- **Retail:** install **Grail** for full chains (prerequisites, levels, quest givers). Without it, chains come from the game's own storylines, the ones the world map shows.

## Setup
1. Install Fellowstep on every PC in the group, plus QuestieDB on Forever or Grail on retail.
2. On a kid's character, type `/fs quiet` once. The group still sees that character's quests, but it shows no Fellowstep windows.

## Stick Together (off by default)
For groups that want to do every quest together. Turn it on in settings or with `/fs together`. A small panel next to the quest tracker (the game's or Questie's) then lists only what's out of step:
- a quest you have that someone else doesn't, with a **Share** button
- a quest someone else has that you don't, with a **Map** button to find its giver
- someone who can turn in while others aren't done yet
- anyone more than 150 yards away

Pop-up alerts flag a quest someone didn't pick up within 20 seconds, or someone who wandered off. Click the header to collapse the panel, and drag it to move it.

## Fellowstep window
Type `/fs`, or left-click the minimap button. The left side lists every chain anyone in the group is on, grouped by zone, with a small progress bar per player. Click a chain to see it as a tree, top to bottom, with branches side by side. Small class icons on each quest show where each player is: a blue ring means they're on it, gold means ready to turn in, grey means it's their next quest. Hover an icon for the player's name.

By default the tree is condensed to the quests your party is on; notes at the top and bottom say how many more there are. Drag to move around, use the mouse wheel to scroll, and hold Shift for sideways. The `<<` button hides the chain list to give the tree more room. Click a quest to mark its quest giver on your map, tell the party where to get it, or share it. Ctrl-click a quest to read its quest text beside the window, from your own quest log or a party member's.

## Trail view (preview)
Turn it on in settings, or type `/fs trail`. Then `/fs` and the minimap button open the Trail view instead.
- Every chain is a trail with a dot per quest. Each player's class icon stands on the quest they're on: blue ring means on it, gold and glowing means ready to turn in, grey means it's their next quest.
- Chains are grouped by zone, with the best zone to quest in together first. Each zone header sums it up ("2 to catch up · 3 in step"); click it to fold the zone. Inside a zone, chains someone can catch up on come first, then in step, then waiting (someone needs a level or an earlier quest). The ring at the top shows how many chains you're in step on.
- The side panel names the best zone to quest in together and lists next steps: quests to share, who needs to pick something up, turn-ins, and anyone far away.
- Click a chain to open it: its quests as cards, and Map, Share, Tell party, Quest text and Tree buttons for the one you pick. Hover a player for their objectives.

## Guild sharing
On by default for everyone in a guild, whether or not they use the Trail view. Turn it off in settings or with `/fs guild`.
- Your quest progress goes to guildmates with Fellowstep over a hidden guild addon channel, so you don't need to be grouped.
- Each copy saves what it last heard from every guildmate. When someone is offline, the Trail view's **Guild** tab still shows their trail position, faded, with "as of 2 days ago".
- Copies pass saved progress along: if a friend played while you were offline but another guildmate was on, you get their progress when you log in.
- The **Guildmates** button next to the Guild tab picks who to compare with. With nobody picked it shows the 4 who shared most recently.

## Settings
Click **Settings** at the bottom of the Fellowstep window, right-click the minimap button, type `/fs settings`, or go to Esc > Options > AddOns > Fellowstep.
- **Profiles:** settings are shared by all your characters through the Default profile. Make other profiles, copy one into another, or give a character its own settings. Companion mode and test mode always stay per character. `/fs profile <name>` switches from chat.
- Quest tree: **Condense** (on by default) shows only the quests your party is on, with a note saying how many are tucked away above and below. With it off you see the whole chain, centered on your current quest, and **Hide spoilers** (on by default) shows future quests as blank boxes. You can also use portraits instead of class icons.
- Stick Together on or off, alerts, alert sound, how far is "far away", how long before a missing-quest alert.
- Minimap button on or off, and companion mode.
- **Test mode:** fills your group with pretend players built from your own quest log. One is a step behind, one matches you, one is ahead and ready to turn in, one is off doing other quests. Choose a group size from 2 to 5. Party messages stay in your own chat while it's on.

## Commands
`/fs`, `/fs trail`, `/fs guild`, `/fs settings`, `/fs profile`, `/fs test`, `/fs together`, `/fs quiet`, `/fs alerts`, `/fs reset`, `/fs status`, `/fs debug`

## How it talks
It uses its own hidden addon messages (prefix `Fellowstep`) to the party. It sends your active quests and objective counts, and it answers "have you completed quest X?" questions. Players without Fellowstep still show whether they have a quest, using the game's own party info.
