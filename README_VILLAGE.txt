BRACKENFALL VILLAGE - HEAVY KNIGHT RPG

OPEN THE PROJECT
1. Extract the ZIP somewhere on your computer.
2. In Godot's Project Manager, choose Import and select project.godot inside the extracted heavynight-04 folder. Use the same Godot 4 version as the supplied project (its project settings indicate 4.7).
3. Let Godot finish importing assets. Open scenes/village.tscn in the FileSystem, then press F6 (Run Current Scene).
4. The original main menu and game flow are unchanged. The village is a separate scene; it is not yet connected to the forest or main menu.

CONTROLS
WASD: move
E: talk / inspect / open chests and doors / accept the guild contract
Escape: close dialogue
J: Heavy Swing   F: Shield Bash   G: Ground Slam
Shift: Guard (hold)   H: Health Potion
Q: inventory (existing game system)
K: skills (existing game system)
R: Risk (spend HP for damage; unlocks at level 3)
C: Magic World codex (species you have inspected)
Tab: status / I: inspect / M: map / V: guide arrow
Gamepad: left stick move, X attack, B bash, Y slam, RB guard, LB Risk,
d-pad down potion, A interact/proceed. Bindings are added in code and only when
the action has no joypad event yet, so custom bindings always win.

WHAT'S INCLUDED
- An editable village exterior with CraftPix buildings, trees, props, collision and a central well.
- The existing player and camera, and animated villagers. Each one walks, idles and talks; some patrol, all can be spoken to.
- Chapter 1: a guild contract. Speak to the guildmaster or inspect the guild door, accept the delivery, then find the night watchman at the south gate. The contract grants 75 gold.
- Chapter 2: the E-rank promotion raid. After the delivery, the guildmaster posts a raid quest at Hollowmere Cemetery on the old east road. Clear the ghouls, destroy the Ghoul Head, and return for the promotion (300 gold). See CHAPTER 2 below.
- Chapter 3 (new): after Rank E, Ruche joins by the well, the armory stall opens in the plaza, and the Playbox rift on the west road leads to a three-floor dungeon with tin knights, a dice chest and the Dreamlord. See CHAPTER 3 below.
- Systems added alongside it: a campaign save that carries the whole run, the Magic World codex, the Risk skill, enemies that adapt to repeated skills, gear weight that adds damage, a day/night clock, death stakes, a village shop and gamepad bindings. See SYSTEMS below.

CURRENT LIMITS
- Buildings are exterior facades. The guild interaction and contracts work outside; there are no building interiors.
- Villager sheets (see VILLAGER ANIMATION below) are generated from the single front-facing cutouts, so the walk/idle/talk frames are correct pixel work but the left/right/up facings are derived from that one view rather than drawn separately.
- Progress now persists: user://savegame.json (version 2) carries level, EXP, HP, damage, inventory, equipment, gold, scene, position, story flags, codex and the clock. Old version 1 saves are migrated on load. Writes go to a temp file and are renamed, so an interrupted write cannot corrupt the save.
- The Playbox floor you are standing on is not part of the save: returning to the rift starts at floor 1. Completion ("playbox_cleared") is saved.
- Ruche's left/right facings are mirrored from her single drawn pose; villagers' side/back frames are still derived from the front cutout (see VILLAGER ANIMATION).
- Everything here was verified headlessly in Godot 4.7.2 (34 smoke assertions plus clean scene loads). Nothing was visually play-tested in this environment: watch the shop stall placement, the dungeon torch lighting and Ruche's follow distance in the editor, and adjust the constants if they read badly on screen.

EDITING AND INTEGRATION
- Open scenes/village.tscn. The buildings, NPCs, props and player are separate nodes under World: select and reposition them in the editor. NPC names, dialogue and quest roles appear in the Inspector.
- The ground and paths are drawn by scripts/village_ground.gd from project textures. The combined road texture is assets/village/village_paths.png.
- Village interaction and contract logic is in scripts/village.gd. NPC behaviour is in scripts/village_npc.gd.
- If you prefer to add this to your existing copy instead of opening the packaged copy, copy scenes/village.tscn, the four scripts named village*.gd, and the assets/village folder into the same paths in your project. The scene depends on the supplied project's player scene, forest assets, font, audio, autoloads, inventory, skills and gold HUD.
- To connect it to another scene, use your game's transition logic to load res://scenes/village.tscn, for example get_tree().change_scene_to_file("res://scenes/village.tscn"). Add a return transition appropriate to your game.

CHAPTER 2 — HOLLOWMERE CEMETERY
- Flow: deliver the seal -> talk to Guildmaster Roderic again -> accept "E-rank promotion" -> the old east road (marked sign, east of the storehouse) opens -> fight in scenes/cemetery.tscn -> return and claim Rank E.
- The raid is the anime's first guild quest: three ghouls and the Ghoul Head, then a promotion. The cemetery is built entirely in scripts/cemetery.gd (ground, graves, crypt and walls are drawn in code); scenes/cemetery.tscn only holds the script.
- Stage is stored as checkpoint "raid" in user://tutorial.cfg, and the win as "cemetery_cleared". Replaying: delete that file, or call TutorialState.reset().
- The ghouls use the existing Mob script with a new kind ("ghoul", drawn in scripts/mob.gd); their drops (Ghoul Fang, Grave Dust) are listed in scripts/loot_drop.gd.

VILLAGER ANIMATION
- Each villager now reads an animation sheet from assets/village/npcs/sheets/<name>_sheet.png. scripts/village_npc.gd finds it from the still Sprite2D's texture name, replaces the still with an AnimatedSprite2D and drives idle / walk / talk from the patrol and from conversations.
- Sheet grid (4 columns x 10 rows): rows 0-3 walk_down/left/right/up (4 frames), rows 4-7 idle_down/left/right/up (2 frames), rows 8-9 talk_down/up (3 frames). The tool bakes 4 px of padding into every cell; village_npc.gd offsets the node by that amount.
- Regenerate the sheets with python3 tools/make_npc_sheets.py (add --preview out.png for a 4x contact sheet). To animate a new villager, drop its cutout in assets/village/npcs/ and add its file name to NAMES in the tool.
- If a sheet is missing the villager simply keeps its still sprite.

ASSET NOTES
Buildings are from the supplied CraftPix pack. Its license note points to https://craftpix.net/file-licenses/. Villager cutouts are from the supplied screenshot; the remaining original assets are from the supplied project.

LAYOUT UPDATE
- The village is regenerated by tools/make_village.py (python3 tools/make_village.py). It rewrites scenes/village.tscn and scripts/village_ground.gd; the original scene is kept as scenes/village.tscn.orig. Hand edits to village.tscn are lost if you rerun it, so edit the script's BUILD / NPC_POS / ROADS tables instead.
- The village now has the forest's combat HUD, objective tracker (V or click for the guide arrow), and circular map (M enlarges).


CHAPTER 3 — THE PLAYBOX
- Flow: claim Rank E -> talk to Ruche by the well ("Take Ruche along") -> the west road rift opens -> scenes/dungeon.tscn -> three floors -> Dreamlord -> 500 gold and "playbox_cleared" -> leave the Playbox and return to Brackenfall.
- Layout, pillars, mobs and the chest are generated deterministically from the floor number in scripts/dungeon.gd; the whole dungeon is drawn in code and scenes/dungeon.tscn only holds the script.
- Floor 1-2: tin knights (Mob kind "knight"). The stairs open when the last construct falls. Floor 3: two guards plus the Dreamlord (Level 12, long wind-up, 460 HP).
- Chest: one die per floor. 1 = nothing, 2-3 = two potions, 4 = 120 gold, 5 = 250 gold + a playbox die, 6 = mimic fight.
- Music switches to cinematic_rain_thunder when the Dreamlord wakes, and back to the ambience after it dies. Hollowmere Cemetery does the same when the Ghoul Head wakes.
- Replaying: delete user://savegame.json (and user://tutorial.cfg), or call SaveManager.start_new_game().

SYSTEMS
- Magic World codex (scripts/codex.gd): inspect an enemy with I to record it. Every kill of a recorded species adds +4% damage against that species, capped at +20%. C opens the codex anywhere. Tactical notes are derived from the real numbers (wind-up length, defense, level), never typed per monster.
- Risk (scripts/knight_combat.gd): R pays 22% of max HP and converts missing health into damage for 8 seconds (up to +150% at low health). Unlocks at level 3. This is the Heavy Knight's deliberate rule-break: it is strongest when you are nearly dead.
- Gear weight: every point of defence from equipped shield/armour adds 0.25 damage, so the plate that slows the knight also swings the blade. Rampart reflection still equals Defence.
- Adaptation (scripts/mob.gd): a monster braces after three uses of the same skill (-30% from that skill) and announces "ADAPTED TO ...". Alternating Swing, Bash and Slam is now the correct play.
- Death stakes: dying costs 10% of the purse and respawns you at the area's spawn point; the loss is shown on the respawn banner.
- Day/night (scripts/world_clock.gd): twelve real minutes per day, saved with the campaign. The village tints by the hour, villagers dim and stop patrolling at night, and nightfall/dawn raise a toast. The cemetery stays night-locked, as written.
- Economy: 500 starting gold, 75 for the delivery, 300 for Rank E, 500 for the Playbox, plus chest rolls. The armory stall in the plaza sells the sword, shield and armour; bought gear must be equipped from the Inventory (Q).
- Field scaffolding (scripts/field_area.gd): player, foot collider, camera, KnightCombat, SystemInterface and the HUD-tier setup in one place; village, cemetery and the Playbox all use it now.

AUDIO
- Enemy and prop sounds are synthesised from scratch by tools/generate_mob_sfx.js
  (bun tools/generate_mob_sfx.js, no samples or ffmpeg). It writes the 14 WAVs in
  assets/audio/sfx/ that the combat, loot, chest, door and ambush code calls.

TESTS AND CI
- tools/smoke.gd + tools/smoke.tscn is a permanent headless test. It resets story flags, loads the real village, cemetery and Playbox scenes, and covers:
    * the Playbox gate: locked before Rank E, unlocked and enterable the moment the promotion is claimed;
    * Ruche: waiting by the well, the E-rank invitation, accepting it, the story flag, the follower spawn and removal of the waiting copy;
    * all six chest faces (nothing, 2x potions, 3x potions, 120 gold, 250 gold + die, mimic) against live gold and inventory;
    * floor 1 -> floor 3 rebuilds and the Dreamlord;
    * the codex, Risk, adaptation and a version 1 save migration.
  Run it with:
    godot --headless --path . tools/smoke.tscn
  It exits non-zero on any failure; 54 assertions currently pass on 4.7.2.
- .github/workflows/godot-smoke.yml installs Godot 4.7.2, imports the project and runs the same test on push and pull request.
- The test writes to the real user://savegame.json and user://tutorial.cfg (backing both up first and restoring them after), so do not run it while a play session is open.
