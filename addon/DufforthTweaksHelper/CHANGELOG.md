# Dufforth Tweaks Helper: changelog

Newest first. Every release on the website gets an entry here.

## 4.39.1 (not released yet)

- Alts tab (user, 2026-12-20): Rested shows % of a level (cap 150%), coloured grey <50%, green 50-99%, gold 100%+, red when full within a day; full rest is a purple "Full" bar with a purple stripe and row tint. Lvl is the first column; an inn "zzz" sits at the bar's right end (moves to the hover on very narrow windows). A first name most rows share is left out (full name in the hover). Short times: minutes, hours under a day, then days with one decimal ("1.5d"). Sort by Lvl (highest first), Name, Cooldowns, Rested or Mail; column titles take clicks above the rows. A cooldown is dropped when its profession is gone (Leatherworking for the Salt Shaker, even with the shaker still in the bags) or the Salt Shaker is no longer in bags or bank. Hovers for rows, mail, cooldowns, buffs and column titles are now a few coloured, labelled lines. Not tried in game.

A new file was added: restart the game once after updating.

### Professions

- The profession plan changes recipe less often: a green recipe now stays while one craft in eight still gives a
  point (was one in four) and up to 20 seconds per point (was 12). On Tailoring 1-300 this means 14 recipe changes
  instead of 16 and about 100 gold less; other professions change by one or two steps. Saved main plans are worked
  out again once.
- The Enchanting guide now uses the enchants that make no item (cast on the same item again and again), so it can
  pick a cheap one instead of an expensive craft. Enchants with no known source are only used once you know them.
  The button shows the enchant in your window: you pick the item and press Enchant yourself.
- Your saved Enchanting plan is worked out again once; bracket plans stay until you press Rebuild.
- Search on a material at a vendor now opens a small box: type any amount and press Buy or Enter. It shows how many
  you get and the total first (bundles are rounded up), and says if stock, money or bag space cut it. Large amounts
  are bought a stack at a time; closing the vendor or pressing Escape stops it. Not yet tried in game.

### Fewer "blocked from an action" errors (not yet tried in game)
- The guide's "fly to ...?" question is now the addon's own small window. Closing the flight map closes it.
- Search on a vendor material no longer turns the vendor's page for you: it says which page the item is on, and lights
  it up when you turn to that page. Buying from the box works the same on any page.
- The spell value colour picker and the disenchant tooltip no longer store anything on the game's own windows.

### Fishing
- The fishing, jump, lure and gear keys can be a middle or side mouse button: click the key box, then press the mouse button over it. Before, the box only listened to the keyboard. Not yet tried in game.
- The icon over your bobber is bigger and brighter. Not yet tried in game.
- New line timer: a bar counts down how long your line stays out (switch in the Fishing tab). It does not detect bites. Not yet tried in game.

## 4.39.0 (2026-12-13)

New files were added: restart the game once after updating. Not yet tried in game unless noted.

### One-button macros
- Rogue, Priest and Warlock get their own button, written for your spec from your live spell values.
- Balance Druid gets a caster button (Starfire or Wrath, with Moonfire and Insect Swarm).
- Mage, Priest, Warlock and Rogue cast each damage spell once per target, then use the wand.
- Arms Warrior: Mortal Strike stands alone and Overpower is on Shift.
- Shaman: a melee button when it is stronger than Lightning Bolt, with boxes to force either one.
- Paladin: the Seal is renewed before it fades, with a sound and a warning.

### Next-spell icon and spell values
- New heal and finisher icons beside the next-spell icon when health is low.
- Holy Strike and other weapon abilities show the whole hit, not only the bonus.
- Talent bonuses are counted again, and fight logs record your talents.
- Fixed errors from numbers the game hides in a fight.
- The advice is logged so it can be checked.

### Gear and talents
- Gear advice follows your spec, with a button per talent tree.
- Grind and Gear share one saved spec per character.

### Leveling guide
- New "Find my step": says where you left off and lets you continue there or undo.

### Alts and cooldowns
- The Alts tab is now one sortable table, one row per character.
- World buffs of every character are shown with the time left.
- Craft, Search or Use buttons for profession cooldowns, and a clearer cooldown notice.

### Professions and disenchant
- No more invented disenchant skill limits: the limit is learned when the game refuses.

### Performance and fixes
- Much less memory and garbage: guide routes are built only when used, other classes' fight logs are stored as text, and less work runs in the background.
- Fixed bugs in the guide's right-click menu, the Gear title, the guide log and the character key.
- 110 more texts in Spanish.

## 4.38.3 (2026-12-13)

- **Shopping list shows what you already have.** Each material line reads "Light Leather 40/72 - need 32": have/need and how many are missing. "Have" counts this character's bags, bank (the game remembers the last bank visit) and mailbox (saved when you open it); the hover splits bags, bank and mailbox. The price of a line, the list's summary and the "Spend" total count only the missing quantity; a complete item turns green, has no price and moves to the bottom, and when every material is held the summary says so ("you have all the materials on the list") and the total says "Nothing to buy". The step's material rows use the same counts, so they agree with the list. It updates on bag, bank and mail events (throttled, half a second). Materials already spent by crafts are never asked for again: the plan only counts the crafts left from your skill. `/reload` is enough.

## 4.38.2 (2026-12-06)

- **Professions tab: build a bracket plan, then it stays fixed.** New buttons beside the plan: a bracket picker (the bracket with your skill, from your skill to the trainer rank: 1-75, 75-150, 150-225, 225-300; click for the next one) and **Build bracket plan**. Pressed (best at the auction house), it plans the whole bracket once from the prices it sees (your searches, Auctionator, else the saved Forever prices) and saves it per character and profession: the steps, crafts, the shopping list and expected cost, and the prices used. Without the auction house open it still builds, from stored prices, and says "built without AH open" and "old prices". While it exists, skill-ups only move you along its steps (a gray recipe is skipped, a step finished early is skipped); prices that vanish later don't change it. It changes only when you press **Rebuild**, or, when a step becomes impossible (recipe not known or not obtainable, a material gone), it warns in the notice and the button says **Rebuild from here**; nothing changes silently. Materials in your bags beyond what the rest of the plan needs show as "Leftover materials". Without a saved plan you see today's live recommendation and a note to press Build. The plan keeps all the rules above (switch penalty, subcraft rules, fast-selling resale only, no trips, Classic trainer places labelled estimates); the addon never buys. `/reload` is enough (no new files).
- **Professions tab: the step you are on is no longer also an "Earlier step", and done steps have no Craft button.** When the last earlier step uses the same recipe as the current step, they are one step showing the whole range (for example 1-55) with "N crafts left (skill 37 done)"; the Earlier steps header hides when nothing else is left in it. A done step used to show a stale, greyed "Craft 27" button (a bug: a false value counted as a button); only the current step has one now. The progress bar's "3 / 27" is now what the batch did plus the crafts left in the current step (never above the batch you started), so it agrees with the step's craft count and the Craft button. `/reload` is enough.
- **Professions plan: when to make a material yourself, and speed.** A material the plan uses later is now crafted when it is **orange or yellow** (it gives skill points; only if it doesn't cost more than buying), **green** only when one craft takes under 5 seconds (`GREEN_MAX_CAST`, from the spell's cast time; 3 s assumed when the game doesn't say, unverified) and it saves at least a tenth, and **gray** only with a big saving (30% and 1 gold over the quantity needed: `GRAY_SAVE_PCT`, `GRAY_SAVE_MIN`) or when the surplus sells fast (`SellsOften` bar) and the pocket gains at least 10 silver (`GRAY_SURPLUS_MIN`). Otherwise you buy it. The step hover says why ("Buy X: gray, saves only 12s", "Craft: yellow, +skill") and the crafting time (crafts x cast); the summary line shows the plan's total crafting time. For the leveling steps themselves, crafting seconds now cost 2 copper each (`SECOND_VALUE`) and a green recipe is left when a point would take over 12 seconds on average (`GREEN_MAX_SECONDS`), so slow green crafts for the last few points are avoided. No trips are added. The "Make first" step of a subcraft is part of the guide and shows the skill points it gives (crafts x chance of a point, never past its gray point), also in the summary line; those points are not yet taken off the later steps. **Cheap subcrafts become steps.** After the cheapest plan, the planner counts what the route buys at the auction house that this profession can make (Light Leather for the recipes after it): such units are worth what they save, so a cheap, quick recipe that gives skill and makes them (even at a few copper of loss) is picked early, and the later step then buys less (the shopping list and the step's materials drop). The second plan is used only when its real total, counted without that bonus twice, is lower. Works for every profession. Only `Leveling.lua`, `LevelingPanel.lua`, `LevelingCraft.lua` and Spanish texts changed: `/reload` is enough.

## 4.38.1 (2026-12-06)

- **Disenchant tab: nothing overlaps, grouped by profession, achievable by default.** Rows have a fixed two-line height; long text is cut with "..." and the full text is in the hover; the controls wrap onto rows by their measured width and the list re-lays out whenever the window is resized. The long "Characters used" line is now "N characters used" with the list in its hover. Recipes sit in collapsible profession sections (header: count and best profit; the folded state is saved). A sort button and a direction button order each section by profit, item level or skill needed (saved). By default only achievable recipes show: a character knows it, or its recipe is on the auction house (or already held in a bag, bank or mailbox), and every material is held by your alts, sold by a vendor, or listed on the auction house in enough quantity; recipes with a material nobody lists are hidden as hard to get and counted. A recipe bought on the auction house comes off the profit. **Show everything** (off by default) lists them all, with short coloured tags (Buy recipe, Recipe held, Hard mats, No recipe, No enchanter, Skill) and the detail in the hover. "Only recipes I know" now starts off. The tab remembers what each character holds (bags, bank, mail). New files CraftingView, CraftingStock, CraftingTab: restart the game completely. The auction house quantity needs `DufforthTweaksHelperStock` from the price build; until then a listed item counts as enough.

- **Professions plan stays with a recipe.** A new recipe must now save more than 10% of its own stretch plus 1 silver (on top of the old ten-points rule) to be worth changing to, so the plan no longer switches every few points for a copper saving. It still switches when a recipe turns gray or another one is much cheaper. Resale only counts when the item sells fast (20+ sold last week, `MIN_AH_SALES_PER_WEEK`) and the auction price after the cut beats the materials by 15%; otherwise it counts the vendor or disenchant value, whichever is higher. Each step's hover has "Why this recipe": cost per skill point, crafts, skill range (counting the chance of a point), and "Kept: the next option saves only Xs" when a switch was skipped. Only `Leveling.lua`, `LevelingPanel.lua` and Spanish texts changed: `/reload` is enough.

- **Leveling guide switch hides the whole guide.** Settings > Features: "Leveling guide box" is now "Leveling guide". Off: the box, the Targets and Items (quest-item) buttons, the arrow, the round icon and the map and minimap pins and route lines all hide, and none of them updates on game events; on again restores them without /reload. "Map pins and route lines" is now its indented child option, greyed out while the guide is off.

- **One-button helper for every class.** The five class macro helpers and the next-spell advisor are now one feature (OneButton.lua) with one switch: Settings > Features has a single "One-button helper" row, and Spell values no longer lists classes. Your old choice carries over: on if any class helper was on. Every class gets the same "DTH Button" macro (Warrior also "DTH Button AoE"); the old "DTH Warrior/Druid/Hunter/Paladin/Shaman" macro is renamed in place, so it stays on your bar. Warrior, Druid, Hunter, Paladin and Shaman keep their proven rotations as the engine's rules; other classes get the generic rule (the best damage spell on your bars). One next-spell icon for all, one picture on the button, and the Class tab shows the same macro view for everyone. Fight logs are the shared gameplay log in Settings > Logs; the per-class log switches and views are gone.
- **The next-spell icon never shows a question mark.** With no valid suggestion it hides; it only shows a real spell, food or drink picture. While you move it, it is a plain dark square.
- **Spell numbers inside the button.** The number now sits inside the button at the bottom centre (it used to sit under it, over the XP bar), with a thick outline, a shadow and a faint dark band so it reads on any icon. Its size is capped at a third of the button's height (Blizzard, Bartender4 and ElvUI buttons). Place options: inside bottom (default), inside top, under the button.

## 4.38.0 (2026-12-06)

- **Gameplay log and Recommend (every character).** Each character's play is now logged, keyed by its character id: every fight (opener, rotation, casts and their times, length, damage per second and damage taken from the game's damage meter, the enemy, kills, XP, buffs and pet at the pull, a full energy or rage bar when the game shows it), deaths with what hit hardest and the time until alive again, quests taken, done and dropped, XP per hour, time per zone and time in combat, moving or idle. It keeps the last 60 fights and the last 7 days hour by hour plus all-time totals, so the saved settings stay small. The Hunter and Paladin fight logs are brought in once per character. Settings > Logs shows a character picker (every character), the last 24 hours, 7 days and all time, and the recent fights (hover for the rotation). **Recommend** reads the log and suggests: cooldowns left unused, strong spells cast rarely or no longer, a faster opener, a resource sitting full or running out, deaths from pulling several enemies, a zone with low XP per hour for your level, buffs or the pet missing at the pull, and idle time. Each suggestion shows the numbers from your logs and a simulated gain (damage per second, time to kill or XP per hour) worked out from your own logged damage per spell; the simulation is an estimate, and nothing is changed for you (no macro edits). `python tools/gameplay_report.py "<game folder>"` prints the same report outside the game. New files GameplayLog, GameplayLogGame, GameplayLogEvents, GameplayAdvisorSim, GameplayAdvisor, GameplayAdvisorSummary, GameplayLogPanel: restart the game completely, a /reload doesn't load them.
- **Spell values on the action bars (all classes).** A number under each spell: what one cast is expected to do, the average with crit. Base numbers come from the spell's own tooltip in the game; on top come your spell power for its school (or healing power), attack power and weapon damage for strikes and shots, crit chance, and your talents, read from each talent's own tooltip (school and spell damage %, healing %, crit damage bonus, power from Spirit or another stat). Damage in white-gold, heals in green, 10 pt outline, "1.2k" for thousands. Hover a button for normal/crit hit, over time, crit chance, per mana, per cast second and the talent bonus. Blizzard bars, plus Bartender4 and ElvUI bars when loaded. Updates on gear, talent, aura and bar changes, at most 4 times a second (once a second in fights). **Unverified:** the spell power coefficients follow the generic rule (cast time / 3.5, duration / 15, area a third, slows x0.95, spells learned under level 20 less): no Forever source; misses and resists aren't counted.
- **Next-spell advisor (all classes).** An icon with the most efficient spell on your bars: a spell that kills the target now wins, the cheapest one (no overkill); otherwise the fastest damage when your mana covers the casts the target still needs, else the most damage per mana. No heals in fights; after a fight, the heal with the most health per mana that doesn't overheal (the smallest if all do), or Eat/Drink when that's better. It never casts. Warrior, Druid, Hunter, Paladin and Shaman keep their own macro icon in fights unless their helper is off or you tick the class under "use the advisor instead"; the after-fight heal shows for everyone. Every fight is logged per character (what it advised, what you cast, how many casts followed it; last 100 fights) in `DufforthTweaksHelperDB.spellAdvisor`. Movable in edit mode.
- **Settings > Spell values:** numbers on/off, text size, damage and heal colours, under or on the icon, advisor on/off, the per-class choice, and the log summary. New files SpellCalc, SpellCalcLive, ActionBarValues, SpellAdvisor, SpellAdvisorUI, SpellValuesSettings: **full game restart needed**.
- **Settings tab (new, last tab).** Four views: **Features** (on/off for map pins and route lines, the leveling guide box, auction expiry alerts on Alts, profession cooldown alerts, auto accept of quests, and each class's macro helper: Warrior, Druid, Hunter, Paladin, Shaman), **Look** (window size, opacity, text size, show icons), **Tabs** and **Logs**. Saved for the whole account (`DufforthTweaksHelperDB.settings`). New files Settings.lua and MenuSettings.lua: a full game restart is needed once.
- **Tabs can be moved, hidden and reset.** Settings > Tabs has Up and Down for each tab, a tick to show or hide it, and Reset order. The default order is Alts, your class, Professions, Disenchant, Zone, Fishing, with Settings always last; a saved order wins over the default.
- **Settings can be extended.** `DufforthTweaksHelper.Settings:Register(name, function(parent) ... end)` adds a view to the Settings tab; a module with `DufforthTweaksHelper.SpellValues:BuildSettings(parent)` gets a "Spell values" view; `GameplayLog:BuildPanel(parent)` fills Logs.
- **Minimap button.** It registers with LibDataBroker and LibDBIcon when another addon provides them (collectors then recognise it and stop warning); without them the plain button stays. The icon is a game icon instead of the question mark; the tooltip title is "Dufforth Tweaks Helper" and lists left-click, right-click and drag. Settings > Features has a Minimap button switch.
- **Craft to disenchant shows for every character,** also one without a gear profession (its list uses every saved alt).
- **Grind, Mining, Money tabs and the hunter's Pets view are gone from the window.** Their files and saved data stay; nothing builds their pages, so the Mining map pins (they came from the Mining tab) no longer show either. `/dth log` and `/dth levellog` open Settings > Logs. The leveling log view moved from the class tab to Settings > Logs, and there is a container there for the new gameplay log (`DufforthTweaksHelper.GameplayLog:BuildPanel(parent)` is called if it exists; until then your class's fight-log switch shows).
- **Disenchant > Craft to disenchant uses every saved character.** The list no longer depends on who is logged in: it is built from the professions and known recipes of all your alts, so you can use it as the main disenchant list on any character. Each row says which alt can make it (class colour, skill) and which alt can disenchant it (Enchanting skill against what the item needs, or "disenchants it itself"). Bind on Pickup gear is only listed when the crafter can disenchant it themselves; other gear is mailed to the best enchanter alt. Each character saves its professions when it logs in or its skills change, so log in once with each alt after this update (until then an alt's recipes count with skill "?").
- **New filters.** Crafter (click to cycle characters), Profession, Min profit, and "Can make now" (a saved character knows the recipe and has the skill). "Only recipes I know" off adds recipes nobody knows, marked "not known: needs recipe" (and "unverified" when the game data does not say where to learn it).
- **Never a blank list.** When nothing is profitable (or reaches your minimum) the tab shows the closest few to break-even and says so; when nothing can show, it says why (no crafter saved, no prices, Bind on Pickup, filters).
- **Disenchant list: never what you wear, and a verdict that is not cut off.** Items you wear (or a spare of the same id) and items in an equipment set are no longer listed. Each row ends with a short colour-coded word (DE purple, Vendor grey, AH green, No enchanter orange, Skip grey) sized to its text; the full sentence (for example "needs Enchanting 150, your enchanter: <alt>") is in the row's hover.
- **The auction house is only advised for items that sell.** Below 20 sold last week (`MIN_AH_SALES_PER_WEEK`, the Forever sales data, same bar as the Money tab) the tooltip, the disenchant list and the Grind tab's loot value use the better of disenchanting and the vendor, and the tooltip says "sells rarely, not advised".
- Columns fit their measured text. Only `Crafting.lua` and Spanish texts changed: `/reload` is enough.

## 4.37.7 (2026-11-28)

- **Professions: the plan is kept.** The first plan for a profession is saved per character and rebuilt from the same recipes as you level (prices and what you know update). Recipes you bought stay in the plan. "New plan" (top right) makes a fresh one; skipping a recipe also does.
- **Professions: ingredients you can make are made first.** When a material (a glove for a glove) costs less to craft than to buy at the auction house, the plan gets a green "Make first" step before the step that uses it, and the shopping list buys its materials instead.
- **Professions: where to sell, and whether it sells.** Each step's hover compares the vendor, the auction house (after the cut) and disenchanting, with this week's auction sales, about how many a day, and how long your batch would take. Slow sellers count at the vendor price. A material nobody sold this week says to check it is listed.
- **Professions: easier to read.** Steps are numbered and sit on navy bands, their materials on darker blocks set in, headers on gold bands.
- **Professions: a full profession keeps working.** It shows what you did (Earlier steps), the known recipes that pay now (best first, with how they sell), and your cooldowns (transmutes, Mooncloth, Salt Shaker) with Craft/Use buttons and their materials with Search. New file `LevelingDone.lua`: restart the game.
- **Seven more big files split, no change in behaviour (2026-12-02, size caps).** Same pieces, same order, nothing renamed in the public tables. Warrior.lua -> + WarriorMacro/Next/Hint/Log; Fishing.lua -> + FishingGame/Catch/Panel; Grind.lua -> + GrindLog/Game/Panel/Kills; Guide.lua -> + GuideSteps/Extras; GuideRx.lua -> + GuideRxPoints/Text; Leveling.lua -> + LevelingGame/Panel/Craft/UI; GuideUI.lua -> + GuideUIMap/Data/Box/List/Menu/Arrow. Locals shared between the pieces live in one private table per module (`<Module>._`). Largest file now 728 lines. Only change in a name: the Professions tab's private `where` table became `placeNow` (the public `Leveling.where` is unchanged). Crafts.lua is generated data and was not split. New files: full game restart needed, not a /reload.
- **Menu.lua split into six files, no change in behaviour (2026-12-02, size caps).** `Menu.lua` (1012 lines) is now the window itself (354); `MenuKit.lua` (look and widgets), `MenuDisenchant.lua`, `MenuMacros.lua` (warrior, druid, hunter, paladin, shaman views), `MenuClass.lua` and `MenuMinimap.lua` hold the rest, sharing `DufforthTweaksHelperMenuKit`. `Build` (116 lines) became five functions. New files: full game restart needed, not a /reload.
- **DTH Shaman: one-button macro and fight log.** New file `Shaman.lua` (full game restart needed). Class tab > Macro for shamans. Caster leveling: Flame Shock once a fight (a checkbox turns it off for short fights), then Lightning Bolt on every press. Out of combat the first press puts up Lightning Shield. Hold Shift for Earth Shock (the interrupt), Ctrl to heal yourself (Lesser Healing Wave or Healing Wave), Alt to put the shield back up; totems and Ancestral Spirit stay on their own keys. The icon shows the next press and asks for a heal, the interrupt or the shield. The fight log (last 300 fights) saves every cast with shield up, Flame Shock on the target and mana, errors, deaths and uptimes; read it with `python tools/analyze_shaman_fights.py`. Not yet played in game: no Shaman fights were saved, so the macro follows leveling practice, not logs.
- **DTH Paladin: one-button macro and fight log.** New file `Paladin.lua` (full game restart needed). Class tab > Macro for paladins. From your first 46 fights (Judgement does not use up the Seal on Forever and a Seal lasts 30 s): the button casts the Seal ONCE, only when it has faded, then Judgement (8 s cooldown with the talent) and Holy Strike (10 s) on every press, each when it is ready (Judgement is off the global cooldown, so it goes first and does not block Holy Strike). A macro can't see buffs, so the addon rewrites it out of combat: while your Seal is up (cast less than 28 s ago, or the aura is shown) the Seal line is left out, so a new fight does not recast it. Seal of Command is the default (a checkbox switches to Righteousness). Out of combat the first presses put up Devotion Aura and Blessing of Might (both are left out from level 8 to fit the game's 255 characters). The first press picks the nearest enemy when you have none targeted (`/targetenemy [noharm][dead]`, like the Hunter macro). Hold Shift for Hammer of Justice, Ctrl to heal yourself (Flash of Light or Holy Light), Alt for Consecration (a macro can't count enemies: the icon asks for Alt when 2 or more enemies fight); Lay on Hands is not in the button, the icon asks for it under 15% health. Your own Seal cast before the pull is yours: the macro never recasts a Seal that is up. From 300 more fights: the Aura put up out of combat is Retribution Aura when you know it (else Devotion), so it no longer replaces the one you chose; and the icon says "Seal is down: cast it" when a Seal fades in a fight (it was missing for part of 69 fights with no recast). Then (your report): the button now casts the faded Seal itself in a fight, using Holy Strike as its clock (the Seal comes after the 4th Holy Strike, about 31 s; fewer when the Seal already had time on it), Judgement first on every press so it lands together with Holy Strike; Devotion Aura is gone from the button (Retribution only, asked for by the icon when it doesn't fit in the macro). The Seal's time left is read from the buff out of combat, so a /reload with a Seal up no longer makes the macro think it is brand new. The fight log (last 300 fights) saves every cast with Seal up, Judgement on the target and mana, errors, deaths and uptimes. The game hides auras and mana from addons in fights (the first log showed Seal up 0%), so the log now uses the cast time; Seal of Command procs (same name, no cast) no longer count as casts. Read it with `python tools/analyze_paladin_fights.py`.
- **Professions: an alt no longer "knows" your main's recipes.** Known recipes were saved under the first name only, so characters sharing a first name (Forever shows first names) shared one list, and the alt's first plan marked them "you know it". Lists are now kept per character id, and "Only recipes I know" and "you know it" use only the logged-in character. A character not yet read says "Open your profession window once to read your recipes". Old shared lists can't be told apart, so they are dropped once: open each profession window once per character. `/reload` is enough.
- **Alts: your auctions per character.** A new list says what each character has up, when the next one ends, and in red
  "Expired: N, log in to repost" (gold: ends within 1 hour). Hover for the items and the mail deadline. Sold, cancelled
  and partly bought items leave it when you visit the auction house, open the mailbox or see "A buyer has been found".
  Right-click a row to forget expired ones; a button keeps the ones to repost on top. It never posts or buys.
  A character that shows "Visit the AH on this character once" has nothing saved yet. New file: restart the game.
- **DTH Hunter for melee.** The button now casts Summon Hawk, Hunter's Mark and a second Summon Hawk, then stops. Arcane Shot is no longer in it (it can't be cast in melee and held up the hawks): put it on its own key. With two hawks still out at the pull, the button only marks.

- **New files: restart the game completely.** A `/reload` doesn't load them.
- **Mining tab: the download has no spot data.** Its data can't be published, so the tab says "No spot data on this
  PC" unless the addon was installed with `tools/install_addon.py` on a PC that has the source files.
- **Mining tab: spots to stand and mine** (with spot data). Places with many ore spawn points close together, worth at today's
  auction prices for your Mining skill, with a picture for each ore that spawns there. Spots you can use now come
  first, by zone level; the rest say why not yet. Click one for a mark on the world map and an arrow. The spots are
  estimates from players' reports, not checked in game, and they don't show the mobs.
- **Mining: Horde, Alliance or All.** Buttons pick which zones are listed; yours is chosen to start with. Redridge,
  Duskwood and Wetlands count as Alliance.
- **Mining log.** The addon notes each node you mine (what, where, what it gave), the time you spend at a listed
  spot and the hostile mobs you target, mouse over or see nameplates of there, and shows your own gold per hour
  after 10 minutes. It is kept in the addon's saved settings and never written to chat; it never acts for you.
- **Professions: capital trainers first.** Recipes taught in your capital cities are planned and preferred over
  auction-house patterns (a pattern must be 15% cheaper to win). No other trainer or vendor trips.
- **Professions: the whole route at once.** The plan now compares complete routes, so short stretches and green
  recipes are used when they make leveling cheaper (a point at least 1 craft in 4). Replaces the green rules below.
- **Professions: level without losing gold.** Recipes are ranked by the gold that never comes back, plus a quarter of
  what you pay up front; profit beyond that isn't chased.
- **Professions: cheap green recipes.** A green recipe is used when each point costs no more than with an orange or
  yellow one, it gives a point at least 1 craft in 4, and 70% or more of its materials come back.
- **Professions: disenchanting counts.** Gear your enchanter can take counts what its dusts sell
  for ("back (DE)").
- **PvP characters read PvP prices.** The auction market now comes from the game's ruleset, not the realm's name;
  before, a PvP character could be shown the Normal auction house's prices in every tab.
- **Professions: one visit per rank trainer.** At your cap the plan includes what that trainer teaches that you can
  learn there and then, marked "Learn before you leave". Other trips are only mentioned when they'd save 10g or more.
- **Professions: no travel.** The plan uses only recipes you know or that are listed on the auction house; never a
  trainer or a recipe vendor. (This replaces the "Trip:" rows.)
- **Professions: no more trainers for recipe items.** Troll's Blood Elixir, Thorium Grenade and Thorium Widget are
  recipe items in Forever; the plan sent you to a Classic trainer for them.
- **Professions: skip a recipe you can't learn.** Right-click a step to plan something else; a line under the plan
  brings skipped recipes back.
- **Professions: only trainers who will talk to you.** Masters who train from 200 (like Rogvar) are no longer named
  for a recipe while your skill is lower.
- **Professions: fewer trips for recipes.** A recipe taught or sold only outside the capitals is planned only when it
  saves more than 3g; otherwise a city trainer or the auction house is used. Such rows say "Trip:".
- **Professions: spend as little as possible while leveling.** Recipes are chosen by what you pay less what a vendor
  gives back at once; auction money only decides between recipes about as cheap. Rows and the total show what you
  spend, with what comes back beside it.
- **Professions: the same rules for every profession.** Fixed: a very dear recipe could be picked only because it
  lasted a few points longer (Blacksmithing).
- **Professions: fewer recipe changes.** A recipe is kept while it stays orange or yellow; a new one is picked for
  the whole stretch it covers. A price spike above an item's usual price doesn't count.
- **Professions: no gambling on sales.** What you make counts at the vendor's price; the auction price counts only
  for items that sell fast (20 or more a week), and only up to about a day of their sales.
- **Professions: the plan uses current auction prices.** The newest of your own auction searches, Auctionator's
  scans and the downloaded price, and it redraws as you search. The summary's hover says where prices came from.
- **Professions: the plan follows the path that returns the most gold.** The whole sale of what you make counts, at
  the auction house after the cut or at a vendor (before: at most 80% of its materials). It assumes it all sells.
- **Professions: no more long green grinds.** A green recipe is planned only when no orange or yellow one gives the
  point.
- **Professions: the plan never spends a cooldown.** Transmutes and Mooncloth are no longer suggested as leveling
  steps or as the way to make a material.
- **Money tab: one row per item, with icons.** Item icon, name in its quality colour and aligned columns (for
  example Buy at, Usual, Profit, Sold/7d) in all four views. Money is short ("489g", "3.9g"; exact in the hover).
  Click a column title to sort ("Item" groups recipes, gear and the rest). The price age is one small line (market in
  its hover), Search is a magnifier on each row at the auction house, empty lists say why, and hovers open on the side
  with room. Hovering a row shows the game's item tooltip, then the prices.
- **Professions: at your cap it says where to train and what comes next.** The first rows name your faction's trainer
  for the next rank (or the book or quest for Cooking and First Aid) with zone, coordinates, level, skill and cost;
  click one to point the guide's arrow there. Under "Next rank, after you train ...:" the plan and the shopping list
  go on to the next cap, with the recipes you'd still have to learn marked. Places are Classic data (CMaNGOS).
- **Craft to disenchant hides gear you can't mail.** A Bind on Pickup item (like Crusader's Chain Helm) is listed only
  when this character's Enchanting can disenchant it; the tab says how many are hidden and why, and each row's hover
  says "you disenchant it" or "mail to your enchanter".
- **Smaller guide box.** Side steps have no empty header row (your step's "Step 2" is a tab on the card's top edge, like RestedXP's); advice is one row (hover the card to read all of it); less space between lines and cards and
  under the last row; the bottom line drops the plain guide's name "Leveling" (it's in its hover, and a guide you
  switched to still shows its name); the resize corner is smaller.
- **Two bars, like RestedXP.** The row of buttons under the box is now an **Items** bar (only what your step needs
  you to use) and a **Targets** bar (one button per NPC or monster of your step). Each shows only while it has
  something, is dragged by its title tab and remembers its place per character; until you drag it, it sits under
  the box. The "Start quest" / "Hearthstone" button that floated over the card is now on the Items bar. In a fight
  the game doesn't let them change or move: they update when it ends.
- **Fewer repeated numbers on the maps.** Points close together are one number with "+", as RestedXP merges them
  (world map within 60 yards, minimap within 25); the hover lists each step once.
- **Maps show only RestedXP's pins.** Walk-through points of a step lead the arrow but get no number any more (the
  Darrow Hill yeti step: one number instead of five or six).
- **New switches in the guide's Menu**, per character: *Show step numbers on world map*, *Show step numbers on
  minimap*, *Show route lines* (off by default). A map switched off has nothing of the guide on it; the arrow stays.
- **RestedXP's look.** Navy window and cards with a thin border instead of gray, the game's font, no coloured
  stripe on the left, larger check boxes, and no raw "|cRXP_..." codes in any text.
- **Footer like RestedXP's banner.** Under your step: our logo, the part and guide name, your class (name and
  icon) and the settings button. The header has only the previous, next and minimize icons.
- **Smaller text, your choice.** Step text starts at size 11 (was 13); *Text size* goes from 9 to 14 and a new
  *Narrow font* switch sits in the Menu. Darker background.
- **No header.** Previous step, next step, menu and minimize are in the footer.
- **Fix: previous and next work**, also with RestedXP running (the guide used to snap straight back to RestedXP's
  step) and onto steps you've already done. The guide follows RestedXP again as soon as RestedXP moves.
- **Menu without previous and next.**
  "Previous step" and "Skip this step" left the Menu, which now looks like a dropdown in the same colours.
- **No game map waypoint.** The guide no longer sets the game's big map marker; the small numbers and the arrow
  remain.
- **Drag the guide from anywhere** again: the cards, the list and the bottom line move it.
- **Clearer bottom line.** Its hover says only the part, how much of the part and of the route is done, and your
  experience an hour. Rested XP is no longer on the line or its hover (it has the Alts tab).
- **Clearer Alts tab.** Colour says who to log in: a bar that is full when rest is full, red when full (wasted), gold
  within a day, green worth using, grey little; the soonest to fill is on top and your character has a blue row.
  Short values ("45.0k", "Inn"/"Out"), one "what to do" line and one colour line, nothing cut at any window width,
  and a wider window grows the bar instead of leaving a gap. Exact amounts are in each row's hover.
- **Fix: Alts columns cut ("30 +...").** Each column is now as wide as its text, as the game measures it, so no font
  or UI scale cuts it. "Reaches" is now "Rest to lvl"; hover any column title to see what it means.
- **Profession cooldowns in the Alts tab.** Mooncloth, Transmute, Salt Shaker and any other long profession
  cooldown, for every character: ready ones first, with the time left for the rest. A character is saved when you
  open its profession window (or just log in, for the Salt Shaker and known spells). Needs a full game restart.
- **Fix: Alts cooldowns now count down.** The open tab redraws every second, and profession cooldowns show a
  running clock ("1d 17:51:09") instead of days and hours.
- **Fix: cooldowns begun before the PC was switched on showed the full time.** The game reports their start about
  4,294,967 s too high; the addon now corrects it, and keeps the saved time when the answer makes no sense.
- **Notice when a profession cooldown is ready.** A small notice on screen (never in chat) tells you once when the
  Mooncloth, Transmute, Salt Shaker or other cooldown of any of your characters is ready: at login and every 30
  seconds while you play. Click it to open the Alts tab; drag it, or move it with Move pieces. It can only appear while
  you are in the game. The card is big and green-framed, with one line per cooldown: its own icon, the character in
  white and the cooldown in gold (up to five, then "+ N more").
- **Alts: clearer "2x XP until" column.** It shows "Lvl 33 (19%)": kills give double XP until level 33 is 19%
  done. The "Rest" column is now "Where" (Inn or Out).
- **Alts: class icons.** Each character (in the rested table and the cooldown list) has its class icon on the left
  of the name. The reach column is now "2x XP to lvl" with a plain "33 (19%)"; "Rested XP" is just "Rested".
- **Alts tab cleanup.** The top line is one short count ("Rest full: 1   Repost auctions: 4   Cooldowns ready: 2"),
  names in its hover, no longer repeating the sections. Profession cooldowns are above Auctions; Auctions rows have the
  class icon. The "2x XP to lvl" column became **Worth**: "0.84 lvl" = your rested XP is worth 84% of a level of
  extra XP; over 1 it spills into the next level (1.5 is the most).
- **Fix: auctions already taken from the mail no longer say "log in to repost".** A red row now means the mail is
  still waiting ("Expired: 2, get the mail"). Once taken, the row is grey ("17 in your bags, not reposted") and is
  not counted at the top; right-click it to forget them.
- **Alts auctions show only what waits in the mail.** "Mail: 2 sold, 3 expired, 1 ended": sold = money to pick up,
  expired = items to pick up, ended = time is up but that character hasn't read its mail yet (sold or expired). What
  you already took is forgotten (reposted, vendored or disenchanted). The top line says "Check mail: N".
- **Fix: hovers on the guide's buttons and bottom line work again** (a comment had swallowed the tooltip's text).
- **The guide shows the same step as RestedXP.** With RestedXP running, the guide is always on RestedXP's step (it
  used to stay ahead after you moved on, and only followed when RestedXP's step changed). Skip or go back in RestedXP.
- **Same step numbers and steps as RestedXP.** Group quest steps (for example Dun Garok in 30-33 Hillsbrad/Arathi)
  are now in the guide when RestedXP's "group quests" setting is on for your character, with RestedXP's "Do NOT
  attempt this quest unless you are in a group of at least N" line. Before, they were left out, so the numbers ran
  a few steps behind RestedXP's. Objective lines show the game's own text ("0/10 Dun Garok Mountaineer slain").
- **Same layout as RestedXP on its routes.** Your step's card on top, then the part's name and group ("30-33
  Hillsbrad/Arathi  Speedrun Guide 30-40"), then the part's steps starting at yours, done ones ticked and RestedXP's
  optional and hidden steps left out. Gone: the "Viewing step / Continue from here / Back to my step" bar, the
  "zone %" line, the Done / Next buttons, the part arrows and the "12/37" counter ("Back to my step" and "Continue
  from here" stay in the menus).
- **Target buttons like RestedXP's.** One button per monster or NPC with RestedXP's sword (or speech) picture until
  you see it, then its own portrait. Fix: names RestedXP marks with "+" ("+Dun Garok Priest") had the "+" in the
  target macro, so it found nobody.

## 4.37.6 (2026-11-28)

- **Minimap button opens the window.** A left-click on the minimap button now always opens the Dufforth Tweaks
  Helper window, also while the guide is minimized. The minimized guide opens from its round icon on screen.
- **Alts tab: every character's rested XP.** A new top tab (`/dth alts` or `/dth rested`) lists this character and
  every alt below 60, one row each: name, level, rested XP now (amount and % of a level), the level it reaches,
  resting in an inn or city or outside, and time until full. Alts already full (rest wasted) are marked red and
  alts full within a day gold, with their names on top, so you know whom to log in. Hover a row for details.
  An alt shows after it logs in once with this version. (Replaces the "Rested" view of the class tab.)
- **Fix: characters with the same first name.** Rested XP was saved by first name only, so two characters
  named the same overwrote each other. Each character is now saved by its own id, with first and last name.

- **Cleaner guide box.** The target and quest item buttons now sit in a row under the guide box instead of a
  column on its left, so you see them even with the box at the left edge of the screen. The top strip keeps only
  the step arrows, Best, Menu and minimize: "Show step list" and "Back to my step" moved into the Menu.
- **Leveling log.** The addon now saves what you do while leveling, per character: quests (accepted, objective
  progress, completed, turned in, abandoned), level ups, hearthstone, flights, deaths and corpse runs, vendor, trainer
  and inn visits, zone changes, the guide's own moves (step done, skipped by hand, back, part change), idle and AFK
  time, and XP from kills vs quests and rested XP used. Each event has the time, your level, XP, zone, map position and
  the guide's route, part and step. It keeps the last 5,000 events per character and never writes to chat. See it in
  the Class tab under **Log** (on/off, what it kept, Clear). `tools/analyze_leveling_log.py "<game folder>"` reads it
  and reports time per guide part and step, steps skipped most, steps where you wandered off, deaths per zone, quests
  taken off the guide, dead time, and guide fixes. New file: restart the game fully.

- **The guide sits on the same step as RestedXP and reads like it.** When RestedXP runs next to it, the guide
  follows RestedXP's saved place (part, step and the side steps it closed), and steps are numbered per part the way
  RestedXP numbers them ("26-28 Ashenvale", step 36). Each line shows RestedXP's own text with its colours (monsters,
  friendly NPCs, loot, warnings) and icons, in RestedXP's order; lines RestedXP shows no text for are left out, and
  names replace quest and item numbers ("Abandon Jin'Zil's Forest Magic", "Etched Phial: 0/1").
- **The guide box is RestedXP's size** (about 230 px wide, was 340): no top strip or step counter (the "2899" was our
  own row number; the card already says "Step 6"), the card first, then one small line with the part and the time to
  level. Menu ("=") and minimize ("_") are small icons in the corner; Previous step, Skip this step and Best step for
  my level are in the Menu. Your saved box size starts over once.
- **No "Arrow on: Step 806" bar for the step you're on.** A click on a card no longer moves the arrow (every card is
  a step you're on, and the arrow already goes through them, like RestedXP). A step you pin from the list says
  RestedXP's number, and the bar stops short of the "=" and "_" icons.
- **Pins and the round icon use RestedXP's step number** in the part (the minimap showed "2870").
- **Cards are your active steps only**, side steps first, then yours with its "Step N" tag, like RestedXP's current
  steps frame; the steps ahead are in the list below, under the part's name and its group ("Speedrun Guide 22-30").
- **Each character has its own place in the guide.** Two characters of the same start used to share one pointer.
- **Fixed: the guide stuck at the end of a part** when a "travel with the next step" side step was still open (it
  waited at "24-26 Southern Barrens/Stonetalon" while RestedXP was already in Ashenvale).
- **Fixed: wrong zone names where two zone maps overlap.** A point is now placed on the zone map RestedXP names for
  it, so the river into Ashenvale no longer says "Azshara" (map pins and the arrow use the right zone map too).
- **Fixed: a character joining the guide mid-way was sent back** to the end of the previous part to finish its old
  side steps. Joining, picking a part or following RestedXP now stays on that part's first step.
- **The Money tab explains itself.** Each view has a one-line legend that says what to do and what the green number
  means. Vendor flips show the profit per item in exact coins ("+1s 7c each", "buy at 4s 83c, a vendor pays 5s
  90c") instead of the total for every listing; hovering a row gives the total if you buy them all and what to do.
  Underpriced, Crafts and Farming rows get the same exact coins and hovers. The view buttons are plain tabs (gold line
  under the open one) instead of red buttons. Flips under 1s an item are left out, and the money ideas are rebuilt
  from today's prices.
- **Fixed: tabs drawn past the close button.** With the Alts tab, your class's tab ("Paladin") ran past the X and
  out of the window. Every tab now fits left of the X at any window width: tabs are as wide as their names, shrink
  together when space is short, and a cut name shows in full on hover.
- **Fixed: "You're at your cap" showed twice** on the Professions tab (small and large). It shows once.
- **The Leveling tab is now called Professions** (Profesiones in Spanish): it plans profession skill-ups, not
  character levels. `/dth professions` opens it; `/dth leveling` and a saved "Leveling" tab still open it.
- **A cleaner, modern window.** Slate background with a thin border, a darker tab strip and footer with hairlines,
  grey text on closed tabs and white with a gold line on the open one. Every button in every tab is flat with a
  thin border instead of the game's red beveled one; section titles get a faint gold rule. On the Professions tab,
  Plan / Shopping list is a two-way toggle (the open view is highlighted, both stay clickable) and every price lines
  up in one money column, also next to rows with a Craft or Search button.
- **The guide box now looks and works like RestedXP's.** Each card lists every line of its step with its own check
  box: lines the game already counts as done are ticked and locked, the others you can tick and untick. The step
  list has one row per RestedXP step (its lines together, its check box ticks the whole step); steps for other
  classes or races are left out. The Guides menu lists each route (your start, with and without dungeons, and the
  other starts) with RestedXP's parts; a click on a part takes the guide to its first step.
- **Map and minimap pins at every point of your current steps**, numbered by step, the arrow's step in gold, with a
  line along each step's points. Points you reach go away. Minimap pins use HereBeDragons (Questie ships it).
- **Rare monster alert.** When a rare monster of your current steps shows on a nameplate (or under the mouse), the
  guide plays a sound and flashes the game's icon, once a minute per monster, and the target button goes for it
  first. Menu > Automation > "Sound for rare monsters" turns the sound off. No raid marks: RestedXP doesn't put
  them on Forever either.
- **Less memory.** At login only your start's routes stay loaded (about 17 MB of Lua memory instead of 45-60 MB).
  Picking another start in the Guides menu needs a /reload, and the menu says so.
- **Full rested XP in the guide's progress bar.** The game's XP bar stops at the end of your level; the bar now says
  how far all your rested XP reaches ("Rested to 23 + 83%") when there's room. Its hover gives the total, the share
  of this level, about how many kills of your level it covers (rested doubles kill XP), how long until it's full
  (4x slower outside an inn or city), and each alt's estimated rested and time until full. Estimates use Classic
  rules (5% of a level per 8 hours, 1.5 levels at most). New file: restart the game fully once.
- **The leveling guide follows RestedXP's Forever guide exactly.** Every step of RestedXP's chain for your start
  (Durotar, Mulgore, Tirisfal Glades), in its order: the same quests, hubs, flights, hearthstones and objectives,
  its optional steps included. Nothing of ours is added (no merged talks, extra flight steps, class quests or farm
  stops), and no step is skipped because a quest looks too low. A step without a RestedXP map point has no
  waypoint; a quest our data doesn't know keeps its step under its title. "Include dungeons" switches to
  RestedXP's dungeon guide.
- **The guide now moves you through the steps the way RestedXP does.** One saved step pointer that only moves
  forward: a step is done when all of its lines are done (take quests, objectives, hand-ins, go to a spot, train,
  buy, collect, use an item, learn a flight path, abandon a quest, grind to a level, circle a loop), or when its
  condition says it isn't for you right now. Side steps (along the way) stay on screen next to your step until
  done, and a step that needs one waits for it. Steps for other classes or races are left out. Each RestedXP step is
  one card with its step number. The arrow walks a step's points in order, and when you're dead it points at your
  corpse, or at the nearest Spirit Healer on a "die and respawn" step. Auto accept and turn-in now handle only the
  quests of the steps you're on (a choice of rewards is still always yours), and the guide skips the gossip
  RestedXP skips. The Target button and a "DTH Target" macro target every NPC and monster of your steps; the item
  bar puts the steps' items first. Skip and Back move the step pointer; "Continue from here" moves it to any step.
  New files: restart the game fully once.
- **One guide per start.** The Speed, Safe and Explorer styles are gone, and so is the Guide style row in the Menu.
- **No more advice of our own in the guide box.** The buy food/water, repair, train and class-quest reminders, the
  dungeon-quest, other-quests, Forever-quest and abandon-gray rows, and "Also here" are gone from RestedXP's routes.
  Questline guides (Cozy Sleeping Bag, attunements) are unchanged.
- **One button for your hunter.** The Class tab's Macro view now builds the **DTH Hunter** macro and keeps it up to
  date for the spells you know (after every fight, and when you learn a spell or a talent). Put it on your bar with
  "Put it on my cursor". It was built from 300 logged fights: Hunter's Mark once a fight (no modifier keys), then Summon Hawk, Summon Hawk (they work in melee too), Aimed Shot, Arcane Shot, starting over with a hawk on every pull (only one Aimed Shot per loop,
  early while you're still at range, because enemies reach you after about 6 s and Aimed Shot was interrupted 46% of
  the time after that), with Raptor Strike, Auto Shot and Mongoose Bite on every press. It always fits the game's
  255-character limit (your old macro was 256, so the game had cut its Auto Shot line). The fight log is still there.
- **DTH Hunter plans each pull.** Your pet attacks first, the first press summons a hawk, and Hunter's Mark goes on
  while the hawk cooldown runs. Between pulls the addon rewrites the order from the hawks you still have out, so a
  quick next pull starts with the mark and Arcane Shot instead of a third hawk. Aimed Shot is out of the button:
  farming fights are short, and it stalled the button in melee.
- **The DTH Hunter button shows the spell your next press casts** (Hunter's Mark, Summon Hawk, Aimed Shot,
  Arcane Shot, or Raptor Strike / Auto Shot when nothing else can go), grey when it can't go yet. The game's own icon
  only shows the first spell in the macro. Option "Show the next spell on the button" on the Macro view.
- **Hunter fight log keeps the whole fight.** In melee the game's Auto Shot repeat fails about 20 times every 0.1 s,
  and those lines filled the log within 11 s. They're now counted (`autoFails`), and a repeated error is listed at
  most once a second.
- **Hunter fight log: Auto Shot times.** Each fight now keeps the time of every Auto Shot, so
  `tools/analyze_hunter_fights.py` can measure whether Arcane, Aimed or Multi-Shot delays your next Auto Shot.

## 4.37.5 (2026-11-25)

- **Money tab.** A new tab with money ideas for your realm and faction at the latest auction prices: listings well
  under their usual price on items that sell every day (buy and post again), trainer and vendor recipes that sell for
  more than their materials, listings cheaper than what a vendor pays, and the open-world monsters whose drops are worth
  the most per hour. It shows how old the prices are; at the auction house, Search opens the item there and you buy
  with the game's own buttons. The ideas are worked out with each hourly price update (`tools/money_finder.py`) and
  come with the addon download. New files: restart the game fully.

- **Hunter pet guide.** Hunters get a "Pets" view on the Class tab: the best pets (solo leveling, tanking, groups),
  each family's health, damage and armor, its skills with the rank you can have now and the level of the next one, and
  the beasts of that family you can tame now (closest to your level, with zone and spot, rare and elite marked). It
  also lists the fast attackers you can tame (a tamed beast keeps its attack speed: Broken Tooth in the Badlands hits
  every 1.0 s). Beasts and family stats come from the Classic database (465 tameable beasts); skill ranks are Classic's
  and the guide says to check a beast with Beast Lore before taming. New files: restart the game fully.

- **Hunter fight log.** Hunters get a "Hunter fight log" view on the Class tab. It records your last 300 fights: every
  spell sent, cast, refused (with the error) or interrupted, each cast's target and how many Summon Hawks were out,
  Hunter's Mark per target (catches double marks), Mongoose Bite chances used or missed, Auto Shots, your pet, mana and
  whether you won. It never casts or changes your macro. `tools/analyze_hunter_fights.py` turns the log into numbers and
  advice (shared Hawk/Arcane cooldown use, wasted hawks, repeated marks, missed Mongoose Bites, interrupted Aimed
  Shots, "Target too close", mana). New file: restart the game fully.

- **Leveling routes now follow RestedXP's Forever guide.** Every route (Durotar, Mulgore, Tirisfal Glades; Speed, Safe
  and Explorer, with and without dungeons) takes RestedXP's order from 1 to 60: its quests, flights, hearthstones and
  where it sets your hearthstone, with our quest data for names and places and RestedXP's own map points where its guide
  has one (made for Forever, where some quest givers moved). Dungeon routes follow RestedXP's dungeon guide. Gaps: quests
  our data doesn't know and pick-ups with no place are left out; flight paths and other classes' quests are still added
  where you pass. Measured with the same time model: 22-60 now takes 65 h (RestedXP's own guide: 65 h; our old
  planner: 74 h) and 1-22 about 10.7-12.1 h (was 12.5-13.5 h). Safe routes now go through the same zones as Speed,
  including contested ones. Route data from RestedXP Guides, CC BY-NC-SA 4.0 (see LICENSE-DATA.md).

- **Guide no longer bounces between two "Go to" steps.** A wide objective left open in an earlier zone (done along the
  way until its hand-in) made "Go to The Barrens" and "Go to Dustwallow Marsh" take turns forever.

- **Warrior: two buttons, single target and AoE, that never mix.** "DTH Warrior" now only hits one enemy: Heroic Strike
  is its filler even in a group (no Cleave), and Whirlwind left it. The new "DTH Warrior AoE" macro only uses spells
  that hit everything around you: Thunder Clap (Battle), Whirlwind (Berserker), Revenge with a shield (Defensive),
  Cleave, Demoralizing Shout and Sweeping Strikes once a fight; no Rend, Heroic Strike, Mortal Strike or Sunder Armor.
  The Warrior tab has "Single target on cursor" and "AoE on cursor"; each button shows its own next spell, and the icon
  follows the AoE button and says "press DTH Warrior AoE" once 2 or more enemies are on you.

- **Flight time no longer runs over the zone title.** While flying, the bar refits every second: with little room it
  shows only "Landing in 1:40" instead of the whole "Flying to Camp Taurajo, The Barrens: landing in 1:40" on top of
  "17-20 The Barrens".

- **One-button Druid macro.** Druids get the "DTH Druid" macro on the Class tab, built like the Warrior's: one key that
  fights in the form you're in and never changes form. Bear: Maul every press, Enrage and Demoralizing Roar once a fight,
  Swipe in a group. Cat: Tiger's Fury once, then Rake, Claw x3 and Rip or Ferocious Bite. Caster: Faerie Fire and Moonfire
  once, then Wrath. Only spells you know; the addon rewrites it between fights. A 255-character macro can't hold everything,
  so Faerie Fire (levels 24-31) or Tiger's Fury (32+) is left out, and the tab says which. Same options as the Warrior:
  Put it on my cursor, the next spell on the button, the next-ability icon with your combo points, and a fight log. The icon
  flashes red for Bash (enemy casting), a heal (low health) and "press Claw once" when the target died just before the
  finisher. New file: restart the game fully.

- **Forever's new zones and quests in the leveling routes.** The routes now take 602 of Forever's own quests from
  Questie's Forever database (QuestieDB, GPL-3.0: real quest givers, monster places and experience), up from 150 placed
  with RestedXP's guides. Riverglades (36-44) and Mount Hyjal (55-60) are now in the zone plan, plus Forever's quests in
  the old zones (the Barrens from level 10, Tirisfal, Silverpine, Desolace...). Quests the data can't time stay out: an
  objective with no place, or work in the text ("Acquire 15 Silithus Venom Samples and 20 gold") with no objectives.
  Planner fixes: riding to a flight master is timed at mount speed from 40 (it was timed running), and a kill now takes
  30 s, measured from 287 of your solo fights (30-37 s with looting and walking; it was 20 s, which made grinding look
  better than questing: the Undercity route ground levels 15-28 in Hillsbrad instead of going to the Barrens). The
  routes now grind 1-4 levels instead of 6-9. Hours to 60 are higher because each kill now takes longer, so compare
  under the same 30 s kills: speed routes Durotar 93.4 -> 90.8, Mulgore 94.0 -> 92.8, Tirisfal 95.0 -> 93.4; with
  dungeons 97.5 / 98.7 / 99.4 -> 91.5 / 93.3 / 96.1 (under the old 20 s kills the same changes gave 73.2 / 73.9 / 74.5 ->
  72.1 / 72.9 / 71.6). 22-60 scorecard (its own model, unchanged): 71.4 / 71.7 / 73.0 -> 71.8 / 72.8 / 73.7 h (Zygor
  Forever 74.0, RestedXP Forever 90.6). Shen'dralas is in the plan but unused: its chain starts
  after Desolace's Magram quest "Ongeku" (not on the routes) and Questie has no objectives for most of its quests yet.
  Tried and not kept: hand-ins up to 400 yards off the way (better on the inflated data, ~1 h slower on the real data),
  weighing a whole zone across the sea before grinding (+1.5-3 h), handing in chain quests early, bigger batches and
  pick-up radius (no gain).

- **Routes from the guide log: no grinding steps, real sea crossings, which zeppelin.** From your three characters'
  logs: (1) the Speed and Explorer routes no longer tell you to grind a level (they had 3-9 such steps; grinding is the
  Grind tab, for when you're bored of quests). The Safe routes keep 2-4, at levels 27-35, where no quest fits outside
  the PvP zones. (2) A sea crossing now costs the way to the dock, the ride and the way on from the landing; it was a
  flat 10 minutes from anywhere, and your Barrens to Hillsbrad trip took about 35, so routes hopped between continents.
  (3) The zeppelin step says which one: "Go to Orgrimmar: Undercity zeppelin" (you boarded the Grom'gol one). The
  builder also plans each route with hand-ins across the sea waiting for the hubs on your continent and keeps the faster
  plan (Tirisfal: 17 -> 11 crossings at the same hours). Hours to 60 with the real crossings (30 s kills): Durotar 92.1,
  Mulgore 92.5, Tirisfal 95.4; with grinding allowed they'd be 93.1 / 93.7 / 94.4 with 5 grind levels each. Safe routes
  are 101-105 h with 24-33 sea crossings (few quests outside PvP zones and no grinding to fill the gaps).

- **No gray pick-ups.** Routes skip quests that are already gray (5+ levels below you) when you'd pick them up, unless their chain
  leads to a quest still worth doing. Gray hand-ins: Durotar 37 -> 21, Mulgore 48 -> 37, Tirisfal 76 -> 57 (Mulgore +0.3 h,
  Tirisfal +1.2 h to 60, Durotar unchanged).

- **Your step stays put until it's done.** Walking near another objective no longer switches the current step, so the box stops
  changing while you move.
- **Other quests in your log fold into one row** ("[+] 10 other quests in your log"); open it to list them.

- **The guide box fits the screen and stays in your zone.** The trip shows at most 6 cards (your step and the nearest ones, in route
  order), only from the zone you're in; "along the way" objectives from other zones no longer appear (Barrens steps showed in
  Hillsbrad).

### Sell or disenchant advice in tooltips
- **Fixed: the advice and the disenchant list didn't work on most PCs.** The game client has no `GetItemInfo` of its own;
  it only worked where another addon (GearQuest Forever) added it back. Both now use the game's own item lookup, and an item
  the game hasn't loaded yet is asked for and shows on the next hover.
- **One verdict line first:** "Best: Auction house 1g 20s", "Best: Disenchant ~85s" or "Best: Vendor 30s", in gold, green or
  gray, then short lines for the auction house (after the 5% cut), the vendor and disenchanting, with the prices aligned.
- **For every character and every item with an auction price**, not only weapons and armor. Disenchanting shows only when it's
  worth knowing; without the skill it says which Enchanting level it needs.
- Realms whose market isn't in the download (another region, for example) now use the closest prices for your faction.
- **New settings** in Disenchant > Settings: details or the verdict only, the disenchant odds, and details only while holding Shift.
- The Disenchant tab now shows for every character. **Craft to disenchant** shows for any Blacksmith, Leatherworker, Tailor,
  Engineer or Enchanter, so a crafter can make the gear and send it to a disenchanting alt. Without a crafting profession the
  tab holds only these tooltip settings; the disenchant list settings still need Enchanting.

### Disenchant list
- **Its own flat dark window**, in the addon's style, that opens beside the main window instead of on top of it, or where you
  last dragged it (remembered). A spot that's off your screen is ignored.
- Refreshes when the game finishes loading item details, so new PCs don't show an empty list.
- No chat messages: the keep list shows in each row's hover, and the in-combat notice shows on screen.

## 4.37.4 (2026-11-15)

### One-click fishing
- **New Fishing tab, shown on characters that know Fishing.** One key, a double right-click or a click on the fishing bar casts;
  the same key hooks the fish once your bobber has landed (the bobber becomes the game's soft interact target, all around you and
  as far as a cast lands). Click **Set a key** and press any key (Shift, Ctrl and Alt work; with Space, Shift+Space still jumps);
  right-click it to clear. The key casts when you let it go, waits for the bobber, and never changes while held, so it can't get
  stuck or talk to someone nearby. It's only taken while you can fish and never in combat; otherwise it keeps its normal use.
- **Double right-click:** a quick right-click on open water, then a second one, casts while a pole is in your hands. Holding the
  second click turns the camera as usual; right-clicking people, monsters or lootable things stays normal; never while the line is out.
- **Perks, each with its own switch:** fishing gear (your best pole and any fishing hat, boots, gloves or trinket from your bags, read
  from their tooltips; your weapons and gear go back 90 seconds after your last cast, after a fight, or with the Weapons button), your
  best lure when the pole has none, auto loot, a louder splash (effects at full; music, ambience, voices and error speech off), a mark
  on your own bobber, the fishing bar (skill and pole bonus, lure time, catches; lock it or place it with Move pieces), a card with
  what you caught and its worth (or First catch!), and sounds for a catch, a fish that got away, and time to cast again.
- Your settings come back when you stop fishing (even after a /reload), except any you changed yourself meanwhile.
- **Fishing food:** when you have no fishing buff, the press eats the best food in your bags that gives Fishing (read from its
  tooltip) before casting.
- **Fished-up chests:** opening a chest, crate or clam you caught this session adds its coins and items to the session.
- **Keys and sound view:** a jump key while fishing (when the fishing key is Space; Shift+Space at first), a lure key (your best
  lure on now), a gear key (fishing gear on, or your weapons back), and the volumes while fishing: game volume (yours unless set),
  sound effects, music and ambience (0 turns that sound off).
- **Codex view:** what bites in each zone and its named places, with the chance per catch, what it's worth, which ones open, and
  what you caught there yourself (also fish the list doesn't have). Browse zones with < and >, Here goes back to yours.
  From the CMaNGOS Classic database (`catalog/build_fishing.py`, new file FishingData.lua): Forever may differ.
- Counters: this session's casts, catches, catches an hour, fish that got away, time to a bite and what the catch is worth (auction
  house, else vendor), kept over a /reload; per zone, casts, catches and the Fishing skill the zone needs (learned from the game's
  message); and an all-time count.
- Never acts in combat and never writes in chat. Warns when Gaap One-Key Fishing is on too.
- Ideas from Mastercraft's Angler (a Forever addon, All Rights Reserved): read for its features only, written from scratch here.
- New files (FishingData.lua, Fishing.lua): **exit the game fully and start it again**, a /reload is not enough.

### Grind spots
- **New Grind tab: the best places in the world to kill monsters for your level, class and spec.** About 900 open-world spots
  (levels 1-62) from Classic spawn and loot data. Each row shows the monsters and their levels, the zone and spot, experience a
  kill, kills an hour, time to your next level (rested experience counted) and experience or gold an hour. Switch between
  **Experience** and **Gold** to sort by either. Gold counts coins, vendor trash and the drops worth selling at their auction price.
- **Best** marks easy, close-packed spots among the most experience an hour for you. **Not for you** marks spots that don't suit
  your spec, with the reason: casters (for example arms and fury warriors, paladins and mages), packs (for classes that can't
  handle several at once), elites, or monsters above your level. Monsters that heal or run away get a note. The other faction's home
  zones sort after yours.
- **Your spec**: Forever doesn't tell addons your talents, so the tab asks once which spec you play (druids: Balance, Feral cat,
  Feral bear or Restoration) and remembers it for that character. Change it any time with the Spec button.
- Click a row for the guide's arrow and a map pin on the spot; hover it for every number behind it.
- **Clearer Grind list.** Only monsters that give you experience and are within 2 levels of you are listed, never gray ones.
  The list starts with **Best right now** (the best spot for experience, for gold and balanced) and then groups spots by zone
  under headers you can fold. Camps of the same monster in a zone are one row (click again for the next camp). Each row shows
  the monster's picture (its 3D portrait, or an icon for its kind), its levels in the game's difficulty colors and a short
  line. New **Monsters** view: each zone's monsters with their experience and worth a kill; click one to see its drops
  underneath (hover a drop for the item, click it at the auction house to search it). Town guards are no longer listed.
- **Balanced, Experience or Gold.** Balanced (the default) ranks spots by the best mix of experience and gold an hour; Experience
  or Gold puts one first. Gold also looks at easy monsters up to 10 levels below you, Balanced up to 3.
- **Experience boosts before you start.** A line in the tab says what's on and what you could still use: the Elixir of Endless
  Experience (+200% for 1 hour), Well Fed food (+5% kill experience: the best in your bags, or the best to buy) and your rested
  experience. Picking a spot shows a movable reminder with a button that uses the elixir. The rates count the boosts you have on.
- **It learns from your kills.** Every kill that gives experience is saved (monster, level, type, rank, whether it cast, fight
  time, time since the last kill, experience and rested bonus, place, your level and spec). `tools/tune_grind.py` reads them after
  a /reload, keeps every kill in a history file on the PC, fits Forever's real lower-level experience, each spec's kill speed and
  rest time, and which monsters really cast, and rebuilds the tab's data with what it learned. If the game doesn't send the
  "dies, you gain N experience" line, the kill is taken from the experience bar instead. When there are no kills, the script
  says why (the new files aren't loaded yet, no fights in that session, or kill lines it couldn't read).
- Monsters below your level are counted with Forever's lower experience (4% less a level, at most 20%).
- New files (GrindData.lua, Grind.lua): **exit the game fully and start it again**, a /reload is not enough.

### Spanish
- **The addon speaks Spanish on Spanish clients.** On esES and esMX clients every window, tooltip, button, menu row, guide step,
  errand and arrow text is in Spanish; any other client language stays English. Quest titles and objective names come from the game,
  so they show in your client's language; NPC and item names in the guide stay English.
- **The guide works on a Spanish client.** Zones are recognised by map ID (the game gives Spanish zone names), objectives are matched
  by kind, order and count when the game's text is Spanish, and flight paths and the hearthstone map Spanish zone names back. Not yet:
  the warrior button's macro uses English spell names, so on a Spanish client it can't be built yet.
- New files (Locale.lua, LocaleES.lua): **exit the game fully and start it again**, a /reload is not enough.

### Leveling guide
- **Quests on zone borders point to the right place.** The Witchwing harpies for Harpy Raiders are in the Barrens now, not on the
  Stonetalon map, so the guide no longer sends you to a flight master while you stand next to them. 70 border spots were fixed the same way.
- **No flight for a short trip.** A step less than about 1,500 yards away on the same continent gets no flight or boat directions.
- **NPCs up a tower or underground.** When a quest NPC stands a floor or more above or below the ground (Darsok Swiftdagger on top of
  the Crossroads tower), the step says so and the arrow shows a big up or down arrow with "Go up" or "Go down" instead of
  "You are here". It says "You are here" once you target the NPC.
- **Step numbers on the world map.** Each place of the next 15 steps gets a round pin with the guide's step number; your current step is
  gold. Hover a pin to see what to do there, click it to open that step. Pins that would touch become one.
- **Back to your step.** After clicking a class, dungeon or Forever quest, a bar says "Arrow on: ..." with a "Back to my step" button,
  and the game's map pin follows the arrow both ways. The map pin button, the step arrows, Best, Skip and Back also bring the arrow
  back to your step.
- **The progress bar doesn't overlap when the box is narrow.** Less important parts drop out first.
- **Quests in batches, like RestedXP and Zygor.** The routes now collect quests from nearby givers (up to 1,200 yards, when their
  objectives are near the trip and worth the walk) before heading out, so one trip does several quests: more objectives per
  hand-in round and fewer single-quest trips, about as fast overall. The box shows every objective in the area (within about
  10% of the map, plus monsters found all over the zone) as one block instead of one at a time.
- **Step numbers on the world map, drawn the way Questie draws its icons.** With Questie installed, the pins go through the
  HereBeDragons map library, so they show wherever Questie's icons show. Only the next 10 steps, and only the number (outlined,
  gold for your current step), with no circle hiding the map.
- **One row per step, in route order.** Steps are no longer grouped: each has its own card with its own step number, in step order;
  the step the arrow points at has the gold header, the lighter background and the directions. The
  trip's cards (every objective until the next hand-in) always show, even in a small box; the next steps appear while they fit.
- **The whole trip at once, laid out like RestedXP.** The top block lists every objective of this trip (until the next hand-in or
  pick-up, plus monsters all over the zone), each with its progress, even when the box is small. Make the box bigger and the part's
  numbered steps fill the space below; class, dungeon and your own quests sit at the very bottom.
- **Routes planned for Forever's 40-quest log** (Classic's was 20). The guide log records the size the game reports, to confirm it.
- **No long walk for a single quest.** A far objective with nothing else of yours near it waits (up to 3 levels) until you can take
  the quests around it, so you do them in one trip; it's only done alone when nothing else is left. Fewer lonely trips (Mulgore 47 ->
  34) and slightly faster Horde starts (Mulgore 74.0 -> 73.6 h to 60). Each route is planned with and without this rule and the
  faster plan is kept, so no route gets slower (the Undead route keeps its old plan).
- **No jump across the map after a hand-in.** "Nearest objective first" now uses the real place of each objective (Questie's when our
  data only guessed it), so a quest like Ishamuhale no longer jumps ahead of your route because its guessed spot was where you stood.
- **Waypoints only for quests.** Errands (buy water, train, repair) no longer take the arrow from your step; they stay as rows in the
  box, and a click on one points the arrow there.
- **No elite dungeon quests without dungeons.** With dungeon quests off, routes no longer take dungeon quests whose objectives are
  elite, even outside the instance (Deviate Hides at the Wailing Caverns entrance).
- **The guide box kept refreshing after a game change.** The game can hide your running speed from addons; the arrow's time estimate
  now handles that instead of stopping the box with an error.
- **Steps that wait on another are gray.** A hand-in whose objectives aren't done yet (or a pick-up whose earlier quest isn't
  finished) shows a gray question mark, gray text and "after step N".
- **Your whole quest log, not just the route.** Under your step, "Also here" lists other quests in your log with objectives at the
  same spot, on the same monsters or all over the zone, with their progress. Quests the route doesn't plan (like Chen's Empty Keg,
  which starts from a random drop) get a "Your quest" row: a click points the arrow at the next objective, or at the NPC once it's done.
- **Questie's icons.** With Questie installed, steps use its yellow icons (a gear to use, a sword to kill, a bag to loot), the same as
  on its map.
- **Questie integration.** When the guide's data has no place for a quest in your log, it asks Questie (if installed) where the
  objective's monsters, objects or item drops are, nearest to you first. Route steps without a place (like Echeyakee, summoned with a
  horn) also take Questie's spot, with the pin and the arrow.
- **A guide log for solving problems.** The addon keeps the last 500 lines of what the guide does (steps, where the arrow points
  and why, map drawing, quests, zones, levels, errors) and every settings change in its saved file.
- **The waypoint arrow can't be hidden by accident.** A right-click on it no longer turns it off (Menu > Waypoint arrow does), and an
  arrow turned off that way comes back once after the update.

- **Lighter menus and buttons.** The right-click step menu uses slim text rows like the main Menu and closes a moment after the mouse
  leaves it (or on a click elsewhere); buttons are light so their text stands out.
- **The right boat or zeppelin.** Directions pick the boat or zeppelin by real distance (walk to the dock plus from the landing to the
  step): from the Barrens to Hillsbrad it's the Orgrimmar zeppelin to Undercity, not the boat to Booty Bay and a run up the continent.
- **Less text.** Directions are one line ("Route: Go to Orgrimmar (zeppelin) > Zeppelin to Undercity > Fly to Hillsbrad Foothills"),
  without coordinates (the arrow points at each leg), and step notes are short ("Lvl 16-18, ~6 kills, 5 spots on the map").
- **Questline guides keep every quest.** The Cozy Sleeping Bag guide said "Route finished" at level 20: its level-14 quests counted
  as not worth your time, a rule meant only for the leveling route.
- **Click a step to pin it; right-click for options.** A click puts the arrow and the map pin on that step ("Back to my step"
  returns); a right-click offers Put the pin and arrow here, Mark done / Undo done, Continue from this step, Back to my step.
- **Use-the-item hint.** A step whose quest has an item to use shows the item's icon and "Use <item> on the objective", and the
  item's button comes first on the bar next to the guide.
- **Flights: ask first, and time left.** Auto flight asks Yes/No before flying. While you fly, the guide shows when you land, from
  the distance at first and from your own past flights on that route afterwards.
- **Cozy Sleeping Bag quests are level 14**, not 40 (the chain starts at 14; the later parts still say which areas need 20 or 30).

### Disenchant tab
- **Craft to disenchant comes first**, before Settings.
- **Materials under each item**, indented, with how many, where they come from and their price.
- **Search buttons** on the items and materials at the auction house or a vendor, like the Leveling tab.
- **Craft button** on each item while that profession's window is open ("Craft (3)" = how many you can make).
- **What you have** next to each material ("(have 5)", green when it's enough for one craft, red when short), and the row text no
  longer overlaps.

## 4.37.3 (2026-11-14)

### Leveling guide
- Routes from 1 to 60 with Forever's own quests and zones (quest places from RestedXP's Forever guides, CC BY-NC-SA 4.0).
- Three guide styles, each with or without dungeons: Speed, Safe (avoids high-PvP zones) and Explorer (flight paths, unique rewards,
  gold farming).
- Round "D" icon when the guide is minimized (also the minimap button); a minimize button; hiding in combat works.
- Steps view of the current part, with "Continue from here" and "Back to my step".
- Quests are only accepted and handed in automatically when they're in the guide's route; rewards with a choice are only suggested.

### Professions
- Profession data checked against Forever's own: Elixir of Minor Strength no longer comes free with Alchemy, and 25 other errors fixed.
- Earlier plan steps can be shown; materials you can craft list their own materials, folded until you open them.
