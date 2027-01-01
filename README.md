# Heroes IV–VII Memorial (VCMI mod)

**英雄无敌4～7纪念版** — creatures, spells, abilities and adventure objects from *Heroes of Might and Magic IV, V, VI and VII* brought to [VCMI](https://vcmi.eu), as close to the originals as the engine allows.

![Heroes V creatures in battle](screenshots/02-heroes-5.png)

## Contents

The main mod holds what the generations share (the Light and Dark spell schools with their two skills, spell-effect scripts, the four Heroes VI battlefield statuses Chilled, Frozen, Soaked and Dazed, Stealth). Each generation is a submod that can be switched off on its own (see the dependencies below):

- **Heroes IV Memorial** — the Heroes IV creatures (stats from the Equilibris / EQEM edition) placed in the matching VCMI towns with their original abilities, the Heroes IV hero spells and potions, ten Heroes IV creature banks, the Memorial Apothecary, Magic Schools, Troop Exchanges and Sanctum (grail building blessings and the expansion divine artifacts), and the Heroes IV Elemental Conflux.
- **Heroes V Memorial** — 178 creatures (base, upgrade and alternative upgrade of every faction, plus neutrals) placed in the matching VCMI towns, with their original abilities, active skills and Blood Rage; 134 spells; the Memorial Magic Academies (three tiers), the Troop Exchanges and the Memorial Sanctum, whose rewards are the faction ultimates; the Heroes V Elemental Conflux.
- **Heroes VI Memorial** — 100 creatures, the bosses with their own boss treasuries, 204 spells (hero spells and creature active skills), racial Gating and Bloodrage, the Memorial Magic Academies, Troop Exchanges and Sanctum, and the Heroes VI Elemental Conflux. Tears of Ashan's Uriel boss gets the Heroes VI look and skills.
- **Heroes VI Dynasty Weapons** — 32 dynasty weapons in five levels each, given and upgraded by the Dynasty Weaponsmith, each with its original active and passive abilities.
- **Heroes VII Memorial** — 309 creatures (among them the Inferno, Sanctuary, Conflux and Cove rosters of Heroes 7.5, its extra creatures for the other factions and its mercenary neutrals), 194 spells, the Heroes VII runes, the Memorial Magic Academies, Troop Exchanges and Sanctum, the Heroes VII warfare units with the Memorial Blacksmith, and the Heroes VII Elemental Conflux.
- **Guarded Treasure Chests** — three kinds of chests on the adventure map, guarded by mixed armies of Heroes III–VII creatures.

Each generation also has a small **AI Assist** submod so computer players visit the memorial objects and value the new creatures and artifacts correctly; human players see no difference.

Languages: English (base) and Chinese. Players using any other game language get English.

Sprites are included at 1x only, and most images are stored as 256-colour PNGs with transparency to keep the download small; VCMI scales them up for higher interface scaling.

## Requirements

- VCMI 1.8 or later (the mod uses Lua battle scripts)
- [Highlands Town](https://github.com/vcmi-mods/highlands-town), Modern edition (its default), for Heroes V and VII (the dwarves)

Dependencies between the submods (VCMI enables them for you, but switching one off also switches off what needs it):
- Heroes VI Memorial needs Heroes VII Memorial (shared shoot-and-move mechanics of the mobile shooters), so it also needs Highlands Town
- Guarded Treasure Chests needs all four generations (IV, V, VI and VII), because the guards are mixed armies from all of them
- Heroes IV and Heroes V Memorial do not need any other generation

Optional: small compatibility submods load automatically when their target is enabled:
- [Tears of Ashan](https://github.com/vcmi-mods/tears-of-ashan): the memorial uses its Light and Dark Magic, demon marker, Blood Rage, Gating and warcries, and the Heroes V Elemental Conflux adds Light and Darkness Elementals. Without it the memorial uses its own Light and Dark schools and skills, and the Heroes V and VI orcs and the Heroes VI Inferno have Blood Rage and Gating under any hero
- Horn of the Abyss: the Heroes VII Cove creatures belong to its Cove, trade with its creatures at the Troop Exchanges, and Captains and Navigators get the Pirate Cannon at the Memorial Blacksmith; Cove, Factory and Bulwark classes at the Dynasty Weaponsmith, Ring of Oblivion, Highlands and Wasteland terrains for Summon Elementals
- Tears of Ashan submods: Sanctuary (the Heroes VI Memorial Shrine accepts the Sanctuary faction; the Heroes VII Sanctuary units join its town, exchanges and Blacksmith), Cathedral (Inquisitors at the Heroes VII Memorial Blacksmith and the Dynasty Weaponsmith), Boss Encounters
- Every town and hero mod in the VCMI 1.8 mod list: its Might and Magic classes at the Dynasty Weaponsmith (submods under Dynasty Weaponsmith: Mod Towns and Heroes)
- Highlands Town: its hero classes at the Dynasty Weaponsmith
- [Heroes 7.5: Xel](https://github.com/yche2990/h75-xel) and [Heroes 7.5: Citadel](https://github.com/yche2990/h75-citadel): their hero classes at the Dynasty Weaponsmith
- Heroes V Memorial: Sacred Ground of Heroes IV also blocks the Heroes V Animate Dead spells

## Credits

- Author: yche2990
- The Inferno, Sanctuary, Conflux and Cove units of the Heroes VII Memorial, its extra faction creatures and its mercenary neutrals come from the fan-made *Heroes of Might and Magic 7.5 Ultimate Edition* (v1.45) by its community team, rendered and converted for VCMI by the author. Some of its models were taken by that team from other games, such as *SMITE* and *Warhammer*, and belong to their owners.
- Models, textures, animations, portraits, icons, effects, sounds and music come from *Heroes of Might and Magic IV, V, VI and VII* (© Ubisoft) and were rendered and converted for VCMI by the author. Some icons, portraits and map objects were repainted with AI (OpenArt) on top of the original art; the treasure chest map images, the Heroes IV Elemental Conflux and a few battle effects (dive, stealth, phantom and shadow dodges, intercept) were made with OpenArt.
- Heroes IV creature and spell numbers follow the **Equilibris** (EQEM) community edition of Heroes IV.
- Battering Ram (Heroes VI siege spell): the wall-ramming script is taken from the **batteringRam** mod by **Karyoplasma** (renamed identifiers, so both mods can be installed together).
- Ability and spell icon frames use the blank templates of the VCMI modder tools pack.
- This is a non-commercial fan-made mod. It is not affiliated with or endorsed by Ubisoft, and all Heroes of Might and Magic assets remain the property of their owners.
