# Fellowstep

## Unreleased
- The Guildmates button opens a proper picker: search by name and tick up to 4 guildmates to compare with (you're always shown). Each shows their level and whether they're online.
- The Trail view header fits again: the Party / Guild switch sits under the title, and player cards shrink (or turn into icons) so they never run into the buttons.
- Quest levels in the tree and chain list are the quest's own level now (the number your quest log shows), not the level you can pick it up at. A quest's popup shows both, like "Level 19 · pick up at 10".
- Your own characters are left out of the guildmate list (each one counts once you've logged into it with this version).
- Quest rewards for quests you haven't done yet: items (with their quality colour), choices, XP, money and reputation. Open a chain in the Trail view to see the picked quest's rewards and the whole chain's total; the tree's quest popup and the trail dots' tooltips show them too. QuestieDB has no item rewards, so Fellowstep learns them: whenever anyone with Fellowstep opens a quest at its giver or has it in their log, the rewards are saved and passed to their party and guild.
- Chains that give a rare (blue) or better item say so in the list.
- Quests you must do before a dungeon's quests are marked in purple (a dot over the trail, "Dungeon prereq" in the tree), and say which dungeon they're for. Quests inside a dungeon are marked too.
- New **My level only** toggle at the bottom of the Trail view: only chains where the quest you're on or next suits your level right now.

## 0.7.1
- Guild sharing is now on for everyone in a guild, even if they never open the Trail view, so guildmates can compare with you without you doing anything. Turn it off in settings or with `/fs guild`.
- New **Guildmates** button next to the Guild tab: pick exactly who shows on the chart next to you (with their level and when they last played).

## 0.7.0
- Hover a party member's icon on a quest in the chain to see that quest's objectives and their progress on each one ("Kobold Vermin slain 3/8"). For a quest they haven't picked up yet it shows what it asks for.
- The quest chain list is about half as tall per chain: the name sits on one line (hover for the full name) and the level and sync note sit beside the progress bars.
- New Catch Up tab under the window. It finds the zones where your group has the most quests for the lowest member's level that none of you have done, plus the ones only they still need. Click a quest for a waypoint to its quest giver. Needs QuestieDB.
- The sync note in the chain list ("Same step", "You're behind", "Bigbob is behind") now sits against the right edge so they all line up.
- Behind / Same / Ahead checkboxes under the search box show only those chains. Tick more than one to see either; untick all to see everything.
- New Trail view (preview): turn it on in settings or with `/fs trail`. Every chain is a trail with a dot per quest, and each player's icon stands on the quest they're on. Chains are grouped by zone, best zone first, with the ones to catch up on at the top of each. The side panel names the best zone to quest in together and lists what to do next. Click a chain to see its quests with Map, Share and Quest text buttons. The tree window is still there (Tree view button).
- New Guild mode (preview): turn it on in settings or with `/fs guild`. Guildmates with it on share their quest progress over the guild channel, and each copy keeps what it last heard, so the Trail view's Guild tab shows where they are even while they're offline ("as of 2 days ago"). Copies pass saved progress along to guildmates who missed it.

## 0.6.0
- Works on retail WoW. Install Grail there for full quest chains; without it, Fellowstep uses the game's own storylines. QuestieDB is only for Forever.
- Settings are shared by all your characters now. Everyone uses the Default profile unless you pick another one, make a new one, or give a character its own. Your current settings carry over. Companion mode and test mode still belong to each character.
- Ctrl-click a quest in the Fellowstep window (or click Show Quest Text in its popup) to read its description and objectives beside the window. It comes from your quest log, or from a party member who has the quest.
- Windows fit the bigger text from Options > Accessibility > Text Scale.
- Tracker badges show up in Questie's quest tracker too, and the Stick Together panel sits next to it.

## 0.5.5
- Fix the "tried to call the protected function QuestLogPushQuest" error. The game only lets you click its own Share button, so Share now opens the quest in your quest log with that button highlighted.

## 0.5.4
- Zone headers show how many quests you can share ("2 to share") and how many others can share with you ("1 for you").
- Chains get a Share button when a party member can take a quest you have, or an Ask button when someone has one you can take. Go down the list and click.

## 0.5.3
- Much faster syncing for big quest logs: one batched question to the whole group, with compact answers.
- Clearer chain labels instead of "in sync / out of sync": Same step, You're behind, Castform is behind, You need level 17, and so on.
- The tracker badge shows a grey "Lv17" when you can't take the next quest yet.
- "Ask to Share" only shows when you could take the quest right now.

## 0.5.2
- Badges on the quest list beside the world map too.
- Fix "In sync" when one player has a quest and another hasn't picked it up (or isn't high enough level yet).
- Fix /fs and /fellowstep doing nothing.

## 0.5.1
- Class quests only compare players who can take them. Chains your class can't do sit in a folded "Not for your class" section at the bottom of the list.
- Quests from another chain that a step needs first now show in the tree, in blue. Click one to open its chain.
- "Not unlocked yet" now says which quest is needed first.

## 0.5.0
- Badges in the quest tracker: green check when the group is on the same step, red -N when you're behind, blue +N when you're ahead. Click one to open that chain.
- Search box for quest names.
- "Ask to Share": ask a party member to share a quest you don't have.
- Full chains are shown by default.
- Fix a finished chain showing as "not started" (and "In sync") to party members.

## 0.4.6
- Fix party members with two-part names (like "Clawdia Owlmighty") showing as "no Fellowstep".

## 0.4.5
- Fix party members not seeing each other: messages could go to the instance channel instead of party chat.

## 0.4.4
- No more "No player named ... is currently playing" spam. Fellowstep no longer whispers anyone; it talks over the party channel only.
- Fixes syncing with players whose names have spaces.

## 0.4.3
- Fix party members with Fellowstep showing as "no Fellowstep".
- Keeps saying hello until everyone in the group answers, and answers again after a /reload.

## 0.4.1
- First public release: see your party's quest chains with everyone's class icon on the step they're on.
