# Team themes (design note)

Status: preset themes are built, for bots and for players. The theme builder (players' own themes, typed in or generated) is in the backlog.

Set-aside themes and names, for adding more later: [future-themes.md](future-themes.md).

A **theme** gives a team an identity beyond a list of names: a stable name, a pool of chariot names, a default emblem, a motto, and, for bots, a driving style that fits. Bots get one automatically. Players can pick a preset theme, or enter their own (backlog).

Themes are flavour only. They never change a rule, a price or how a given bot type builds and drives; a bot's theme only makes one type more likely. So they need no entry on the rulings page.

## What a theme covers

| Part | Used for | Notes |
|---|---|---|
| Title and blurb | The title shows wherever a team is listed (see "How it fits"); the blurb in pickers | "Spartans: with your shield or on it" |
| Stable names | The stable name when one is built | A few per theme, such as "Agoge Stables" |
| Patron names | Bot owners' display names | `*Leonidas` instead of "Brawler bot 2" |
| Chariot names | The 🎲 button in setup and the stable builder; bots; replacements | 14 or more per theme, so a 5-chariot stable can replace its losses twice from the pool. Preset names are 12 characters or fewer, except Vercingetorix |
| Emblem | The default generated logo | A charge and field colour from the existing emblem set (red, blue, green, purple, ochre, teal, slate, rust). An uploaded logo still wins |
| Motto | One line on the race entry page and the stable page | Optional |
| Fans | The crowd in the stands | Hats, masks and clothes seen from above, in `Public/js/fans.js`; a test checks that every preset has them |
| Bot pairing | Which bot type this theme leans towards | Spartans are usually Brawlers, not always. The host's own choice of type wins |

**Faction colours stay as they are.** The eight lane colours are drawn by the rules and are how everyone tells chariots apart on the board, so a theme never recolours a counter. Its colour appears only in the emblem field and as an accent on its own stable page.

**Bot icons stay as they are.** The bot icon standard (frame says bot, symbol says strategy) is unchanged. A themed bot shows its theme's emblem with its bot icon on the corner.

**Chariot, not driver and horses.** A chariot stays one record (the 2026-12-13 ruling), so a theme gives each chariot one name, which covers its driver and horses too.

## Preset themes

Presets come in two groups. **Historical** themes are drawn from history, myth and legend: twelve are ancient-world, which fits the game's period, Beasts of Myth gathers legends of every age and continent, and Aztec Eagles, Sons of the Sun, the Mongol Horde and Wild Wild West come from later eras (13th to 19th century); a few legendary names in Rising Sun are medieval, and Britons and Gauls borrows from Arthurian legend. The Armory runs from myth to 1945, and Iron Beasts from the First World War to the early Cold War. The Law runs from medieval judges to the 1930s, with a few detectives from classic novels, Omerta covers 20th-century gangsters, and Buccaneers runs from the 16th to the 19th century; none names a serial killer. The mix of eras is deliberate. **Creatures and machines** are non-war themes: nature, folklore, robots and aliens. No preset names a living person, and none of these themes uses names from a film, show or brand (nothing from Jurassic Park, Twilight, The Walking Dead, Star Wars or Transformers). Robot names also avoid film and TV robots such as R2-D2, C-3PO, WALL-E, the Terminator and Bender, and alien names avoid E.T., the Xenomorph, the Predator, ALF and Marvin the Martian.

### Historical

| Theme | Bot pairing | Emblem | Motto | Names by type |
|---|---|---|---|---|
| **Olympians** | Veteran | Wreath, blue | From the mountain to the line | Steady: Hera, Demeter, Hephaestus, Orpheus, Cerberus; Brawler: Zeus, Ares, Poseidon, Hades, Heracles; Veteran: Athena, Apollo, Artemis, Persephone; Daredevil: Hermes, Dionysus, Nike, Aphrodite, Perseus, Bellerophon |
| **Spartans** | Brawler | Helmet, red | With your shield or on it | Steady: Lycurgus, Jason, Castor; Brawler: Leonidas, Achilles, Ajax, Pollux, Dienekes; Veteran: Odysseus, Theseus, Gorgo, Lysander; Daredevil: Atalanta, Cynisca, Brasidas |
| **Persian Immortals** | Veteran | Column, purple | Ten thousand, never fewer | Steady: Darius, Artabanus, Otanes, Artaxerxes; Brawler: Xerxes, Mardonius, Megabyzus; Veteran: Cyrus, Atossa, Hydarnes, Parysatis, Pharnabazus; Daredevil: Cambyses, Artemisia |
| **Pharaohs** | Steady | Pyramid, ochre | Built to last | Steady: Khufu, Hatshepsut, Amenhotep, Nefertari, Sobekneferu; Brawler: Ramesses, Seti, Ahmose, Merneptah; Veteran: Thutmose, Cleopatra, Nefertiti, Sphinx; Daredevil: Tutankhamun, Akhenaten |
| **Asgard** | Daredevil | Hammer, blue | Ride till the twilight | Steady: Frigg, Heimdall, Njord, Idun, Baldur; Brawler: Thor, Tyr, Vidar, Fenrir; Veteran: Odin, Freya, Bragi, Skadi, Sif; Daredevil: Loki, Sleipnir, Freyr |
| **Britons and Gauls** | Brawler | Wheel, green | Scythes on the axles | Steady: Arthur, Galahad, Percival, Cymbeline; Brawler: Boudica, Vercingetorix, Brennus, Uther, Gawain; Veteran: Merlin, Morgana, Guinevere, Caratacus, Ambiorix; Daredevil: Lancelot, Mordred, Tristan, Epona |
| **Carthage** | Veteran | Tower, teal | We will find a way, or make one | Steady: Dido, Tanit, Hasdrubal, Himilco; Brawler: Mago, Gisco, Bostar; Veteran: Hannibal, Hamilcar, Adherbal, Sophonisba; Daredevil: Maharbal, Hanno, Bomilcar |
| **Furor Romanus** | Steady | Wreath, red | Veni, vidi, verti | Steady: Augustus, Antoninus, Aurelius, Vespasian, Hadrian, Claudius; Brawler: Trajan, Severus, Aurelian; Veteran: Tiberius, Livia, Constantine; Daredevil: Titus, Agrippina |
| **Beasts of Myth** | Brawler | Dragon's head, slate | Feed the crowd | Steady: Golem, Qilin, Gryphon, Bunyip; Brawler: Minotaur, Kraken, Bandersnatch, Jabberwock, Oni, Grendel; Veteran: Anansi, Kitsune, Simurgh, Naga; Daredevil: Kelpie, Roc, Chupacabra, Jackalope |
| **Warring States** (China) | Veteran | Tower, red | Know the course and know yourself | Steady: Wang Jian, Wei Qing, Ying Zheng; Brawler: Bai Qi, Xiang Yu, Fu Hao; Veteran: Sun Wu, Wu Qi, Han Xin, Zhang Liang, Lü Zhi; Daredevil: Huo Qubing, Mulan, Liu Bang |
| **Rising Sun** (Japan, myth and legend) | Daredevil | Wheel, purple | Fall seven times, rise eight | Steady: Amaterasu, Himiko, Jimmu; Brawler: Benkei, Kintaro, Masakado, Raijin; Veteran: Hachiman, Tsukuyomi, Takeru; Daredevil: Susanoo, Fujin, Yoshitsune, Tomoe Gozen, Tengu |
| **Three Kingdoms** (Korea) | Steady | Helmet, blue | Stand like the mountain | Steady: Jangsu, Seondeok, Dangun, Munmu, Soseono; Brawler: Gaesomun, Gyebaek, Geunchogo; Veteran: Eulji, Kim Yusin, Muyeol; Daredevil: Jumong, Gwanggaeto, Jinheung |
| **Kurukshetra** (India, the Mahabharata) | Veteran | Wheel, teal | Do the deed, not for the prize | Steady: Yudhishthira, Sahadeva, Ashoka, Bhishma; Brawler: Bhima, Duryodhana, Ashwatthama; Veteran: Krishna, Arjuna, Drona, Chandragupta; Daredevil: Abhimanyu, Karna, Nakula, Draupadi, Garuda |
| **Aztec Eagles** (Mexica) | Brawler | Temple, green | The sun must be fed | Steady: Moctezuma, Tizoc, Tlaloc; Brawler: Ahuitzotl, Huitzil, Cuitlahuac, Axayacatl, Coyolxauhqui; Veteran: Itzcoatl, Tlacaelel, Quetzalcoatl; Daredevil: Tezcatlipoca, Cuauhtemoc, Xolotl |
| **Sons of the Sun** (Inca) | Steady | Column, ochre | Four quarters, one road | Steady: Manco Capac, Mama Ocllo, Viracocha, Pachamama, Mama Quilla; Brawler: Atahualpa, Rumiñawi, Huascar; Veteran: Pachacuti, Huayna Capac, Quizquiz; Daredevil: Illapa, Yupanqui, Inti |
| **Mongol Horde** | Daredevil | Horseshoe, slate | The steppe has no walls | Steady: Borte, Hoelun, Ogedei, Mongke; Brawler: Chagatai, Batu, Mukhali, Khutulun; Veteran: Temujin, Subutai, Kublai, Sorghaghtani; Daredevil: Jebe, Tolui, Jochi |
| **Wild Wild West** (lawmen and outlaws) | Daredevil | Horseshoe, rust | Ride hard, shoot straight | Steady: Bass Reeves, Buffalo Bill, Black Bart, Tilghman, Virgil Earp; Brawler: Wyatt Earp, Wild Bill, Jesse James, Seth Bullock; Veteran: Doc Holliday, Annie Oakley, Butch, Masterson, Pat Garrett; Daredevil: Calamity, The Kid, Sundance Kid, Belle Starr, Pony Express, Heck Thomas |
| **The Armory** | Brawler | Sword, red | Sharpest on the corners | Steady: Excalibur, Brown Bess, Joyeuse; Brawler: Mjolnir, Claymore, Mons Meg, Big Bertha, Fat Man; Veteran: Gungnir, Longbow, Durendal, Tizona; Daredevil: Colt 45, Greek Fire, Gae Bulg, Kusanagi |
| **Iron Beasts** | Brawler | Tank, slate | Slow to turn, hard to stop | Steady: Matilda, Valentine, Mark IV, Landship, Big Willie; Brawler: Churchill, Sherman, Pershing, Patton; Veteran: Centurion, T-34; Daredevil: Whippet, Crusader, Cromwell, Stuart, Comet |
| **Omerta** (gangsters and the mob) | Brawler | Hat, purple | Nobody saw a thing | Steady: Lansky, Luciano, Costello, Gambino; Brawler: Capone, Bugsy, Genovese, Dutch, Ronnie Kray, Ma Barker; Veteran: Legs Diamond, Bumpy, Reggie Kray; Daredevil: Bonnie, Clyde, Dillinger, Baby Face, Pretty Boy, Mad Dog Coll |
| **Buccaneers** | Daredevil | Ship, teal | No prey, no pay | Steady: Dampier, Kidd, Stede Bonnet; Brawler: Blackbeard, Henry Morgan, Barbarossa, Mary Read; Veteran: Drake, Ching Shih, Bart Roberts, Grainne; Daredevil: Anne Bonny, Calico Jack, Sam Bellamy, Henry Every |
| **The Law** (detectives and police, not western) | Steady | Badge, blue | The long arm of the lane | Steady: Eliot Ness, Robert Peel, Fielding, Sam Steele, Bao Zheng, Lestrade; Brawler: Frank Hamer, Petrosino, Javert; Veteran: Vidocq, Judge Dee, Dupin; Daredevil: Purvis, Bow Street |

Patron names for bots come from the same pool (a bot's owner is never also one of its own chariots). Season bots use the themes instead of their old name lists.

### Creatures and machines (non-war)

| Theme | Bot pairing | Emblem | Motto | Names by type |
|---|---|---|---|---|
| **Dinosaurs** | Brawler | Footprint, green | Older than the circus | Steady: Brachio, Stegosaurus, Parasaur, Iguanodon; Brawler: T. Rex, Triceratops, Ankylosaurus, Pachy, Giganoto; Veteran: Allosaurus, Spinosaurus, Deinonychus; Daredevil: Velociraptor, Carnotaurus |
| **Sharks** | Brawler | Fin, blue | Keep moving or sink | Steady: Whale Shark, Nurse Shark, Lemon Shark, Blue Shark; Brawler: Great White, Bull Shark, Tiger Shark, Megalodon; Veteran: Hammerhead, Goblin Shark, Wobbegong, Thresher; Daredevil: Mako, Blacktip |
| **Birds of Prey** | Veteran | Talon, ochre | Strike from above | Steady: Condor, Buzzard, Red Kite, Lammergeier; Brawler: Harpy Eagle, Golden Eagle, Gyrfalcon; Veteran: Osprey, Snowy Owl, Harrier, Kestrel; Daredevil: Peregrine, Goshawk, Sparrowhawk |
| **Big Cats** | Daredevil | Paw, rust | Nothing outruns the cheetah | Steady: Lynx, Ocelot, Snow Leopard; Brawler: Lion, Tiger, Jaguar, Sabretooth; Veteran: Leopard, Panther, Cougar; Daredevil: Cheetah, Caracal, Serval, Margay |
| **The Fangs** (vampires) | Veteran | Fang, purple | Home before sunrise | Steady: Varney, Coffin Nail, Grave Mist; Brawler: Orlok, Bloodmoon, Sunless; Veteran: Dracula, Carmilla, Lord Ruthven, Nosferatu, Sanguine; Daredevil: Vesper, Velvet Fang, Crimson Kiss |
| **Werewolves** | Brawler | Paw, slate | Run with the pack | Steady: Full Moon, Moonrise, Pack Leader; Brawler: Bloodhowl, Mangy, Lycan, Moonrunner, Hunger; Veteran: Lone Wolf, Silvertooth, Aconite; Daredevil: Howler, Rabid, Hackles |
| **The Coven** (witches) | Veteran | Witch's hat, green | Something wheeled this way comes | Steady: Frau Holle, Cauldron, Toadstool, Grimalkin; Brawler: Baba Yaga, Black Annis, Peg Powler; Veteran: Hecate, Circe, Medea, Sycorax, Erichtho; Daredevil: Nannie, Befana, Walpurga, Broomstick |
| **Zombies** | Steady | Skull, green | Slow and steady wins the race | Steady: Shambler, Dawdler, Rigor Mortis, Rotfoot, Undead; Brawler: Deadweight, Knucklebones, Groaner; Veteran: Brains, Patient Zero, Lazarus; Daredevil: Second Wind, Lurcher, Last Breath |
| **Clankers** (robots) | Steady | Robot, slate | Oiled and ready | Steady: Clockwork, Automaton, Flywheel, Cog; Brawler: Talos, Piston, Tin Can; Veteran: Scrap Heap, Mainspring, Solenoid; Daredevil: Redline, Fast Gear, Turbine, Dynamo |
| **Aliens** (UFO lore) | Daredevil | Saucer, teal | We come in first | Steady: Mothership, Crop Circle, Antenna; Brawler: Tractor Beam, Probe, Little Green; Veteran: Grey, Area 51, Roswell, Zeta; Daredevil: Warp, Saucer, Blip, Xylo |

Themes have emblem charges of their own beside the eight that players' generated emblems use: fang, footprint, dragon's head, fin, talon, paw, sword, tank, hat, witch's hat, badge, hammer, pyramid, temple, skull, robot, saucer and ship. They follow the same rules: one bold shape, never reused as a bot symbol. Clankers has a robot's head, not a cog, because a cog rim already means a bot.

### Not in this version

The user dropped the fun pack (2026-12-19): no modern sports, motor racing, music or film themes for now. Real teams, bands and shows, and franchises such as The Lord of the Rings, Game of Thrones, Marvel, DC, Star Wars, Star Trek and Dune, are copyrighted or trademarked, character names included, and the site and repo are public, so any such pack that comes back uses invented names only. A player can still type any name they like for their own chariots, as today, or in a hand-entered user theme.

## User themes

Backlog: not built (user, 2026-12-19).

**First version: entered by hand.** User themes are for signed-in players only, not guests. A signed-in player creates a theme with a title, 5 to 20 chariot names (24 characters each, the existing name limit), an optional motto (60 characters), and an emblem picked from the existing charges and fields. It belongs to its owner alone and can't be shared or copied by others: other players see its title and the names in play, never the full list. The title has the same 24-character limit as names. Today nothing filters typed names, so a hand-entered theme adds no new risk; the report-a-problem link and admin tools cover abuse.

**Second version: generated names too.** The player types a concept ("Byzantine generals", "1970s disco"), and the server asks a language model for about 20 candidate names. The player gets an editable pick list; nothing is applied until they choose. It needs:

- A server-side call with the API key as a Fly secret, rate-limited per player (for example 10 generations a day), signed-in only.
- A filter on the results: a word blocklist, no living real people, no team, band or show trademarks. The model is told the same, and the blocklist catches what it misses.
- A privacy page line saying the concept text goes to the model provider, and a colophon credit.

Search-based generation (scraping lists from the web) isn't proposed: it is less predictable than a model and harder to filter.

## Data model

Preset themes are data, not database rows: one file, `Public/data/themes.json`, read by the server at start-up and fetched by the browser for the 🎲 button and the pickers. Adding a theme is a pull request with no migration.

```json
{
  "id": "spartans",
  "title": "Spartans",
  "group": "historical",
  "blurb": "Raised for war, racing for Lacedaemon.",
  "mottos": ["With your shield or on it"],
  "stableNames": ["Agoge Stables", "House of Lacedaemon"],
  "names": {
    "steady": ["Archidamus", "Chilon", "Lycurgus"],
    "brawler": ["Leonidas", "Dienekes", "..."],
    "veteran": ["Gorgo", "Lysander", "..."],
    "daredevil": ["Brasidas", "Cynisca", "Cleomenes"]
  },
  "emblem": { "charge": "helmet", "field": 0 },
  "bot": "brawler"
}
```

Database changes (none needed for presets alone):

| Table | Change |
|---|---|
| `players` | `theme` (text, nullable): the player's default, set in the player menu, like the default logo |
| `stables` | `theme` (text, nullable): this stable's theme, overriding the player's default, like a stable logo. Null follows the default; `none` is no theme |
| `user_themes` (new, backlog) | `id`, `player_id` (cascade on account deletion), `title`, `names` (JSON array), `motto`, `emblem` (JSON), `created_at` |
| `race_results` | `theme` (text, nullable): what each chariot raced under, for records. `theme_title` (text, nullable): a custom theme's title at the time, so old results still show it; cleared when the account is deleted |

A theme reference is a preset id (`spartans`) or `user:<uuid>`. A deleted user theme leaves the names already given to chariots; only the reference goes.

Casual races keep no stable, so the room member carries the theme, from the player's default until they change it in the lobby or setup, and it is written to `race_results` at the end.

## How it fits

**Setup and the stable builder.** A theme picker sits beside the name fields. Choosing a theme fills empty names from its pool and makes the 🎲 button draw from it; with no theme, the 🎲 keeps today's random Roman names. The stable name and motto fill the same way. Everything stays editable.

**The theme name is always visible.** Wherever a team is listed, its theme's title shows as small secondary text by its name: `*Loki` with "Asgard" beside or under it. That covers the lobby, the race roster, the results, the season standings, the stable page and the bot card. It works the same for bots, preset themes and custom themes. On the board itself counters stay as they are, and the theme is in the counter's details. A team with no theme shows nothing.

**Bots.** Each bot gets an unused theme, so no two bots in a race share one, and its type leans towards that theme's pairing (below). Its name becomes a patron name, and its chariots take names from the pool. Bot themes are always on (ttt, 2026-12-19). By-the-book races have them too: no rule changes, and a filled lane's type is random there already.

**Which type a themed bot gets.** Every theme can turn up as any of the four types, but leans towards its own:

| | Paired type | Each other type |
|---|---|---|
| Themed bot | 55% | 15% |

- **Filled lanes and season bots (ttt, 2026-12-20):** the type is dealt first, so every type races before any races twice, then the theme is drawn by these weights, as when the host picks a type. Pairings are spread almost evenly over the presets, so each type still turns up about a quarter of the time overall; keep it so when adding themes.
- **The host adds a bot of a chosen type:** the type is fixed, and the theme is drawn by the same weights, so a Brawler is usually, not always, from a Brawler theme.
- For filled lanes the draw uses the race's own dice, as today. The weight is one number in the code, easy to tune.

**Names match the type.** Every preset name belongs to the type that suits its namesake: Heracles is a Brawler, Loki a Daredevil, Hannibal a Veteran, Augustus a Steady. Once a bot's type is drawn, its patron name comes from that type's names, so a Daredevil from Asgard is Loki, never Thor. Its chariots use the same type's names first, then the rest of the pool. The match is fixed data, checked by a test: every theme needs at least two names of each type. For players the grouping does nothing: the 🎲 draws from the whole pool.

- The match is by reputation, so some are a matter of taste (a Nurse Shark is Steady). Swapping a name between types is a one-word edit.

**Bot names.** A bot's name carries one mark, an asterisk in front, with no strategy text: `*Leonidas`. The asterisk goes on the owner name and on the chariot names, so it shows even where only one of them does. It is stored as part of the bot's name, since results and race lists show names with nothing to say whose they are, and a player's own name can't start with one. A player's chariot that a bot has taken over keeps its name and today's stand-in icon.

**Bot card.** Since the name no longer says how a bot drives, clicking or tapping a bot's name or icon opens a small card: its strategy ("Brawler"), the one-line description already in `Public/js/bots.js`, its theme with its emblem and motto, and a link to a new Bots section on the controls rules page that covers every strategy. It works in the lobby, the race roster, the results and the season standings. There is no separate chariot page today: the roster row is where a chariot's numbers are shown, so the card opens from there. A tooltip alone isn't enough, because phones and tablets have none.

**Seasons.** A stable's theme is fixed when the stable is built. When a driver dies or a chariot is lost and the player buys a replacement, its name defaults to the next unused name in the pool; once the pool is used up, it reuses a dead chariot's name with "II" (Leonidas II). Season bots use themes instead of "Stable of Scorpus".

**Leaderboard.** Results record the theme, so records can be broken down by preset theme ("best Spartan stable") next to the build codes. In that breakdown custom themes are grouped as "Custom", since each belongs to one player; a race's own results still show the title.

**Later ideas, not in the first version.** Rivalries (themed bots that prefer to attack a rival theme, with a line of banter in the race log); host matchups for a whole race ("Gods against Mortals").

## Docs and pages to update when it is built

Per the standing rule, the same work updates:

- **Rules page** (`Public/rules.html`, setup and season sections): a short note that themes only name things, with no effect on play. Seasons page (`rules-seasons.html`): replacement naming.
- **Controls page** (`Public/rules-controls.html`): a new Bots section with each strategy and what the asterisk means.
- **Rulings and variants page**: no entry, since themes change no rule. Say so in the PR.
- **Host setup text** (`Public/js/hostsetup.js`): the help line on filling empty lanes. There is no setting for bot themes.
- **Stable builder and setup help text**: the theme picker.
- **Player menu**: default theme, with the default chariot name, under Race defaults.
- **Walkthrough** (issue 51): the setup step shows the theme picker.
- **Privacy page**: user themes are stored with the account and deleted with it; for AI generation, what is sent to the provider.
- **News**: a release note.
- **Dev docs**: `docs/prototype-plan.md` ("Team logos" becomes "Team identity"), `docs/build-codes.md` (the theme column in results).

## Suggested order

1. Preset themes in `themes.json`, the bot naming and bot card, and the host setting. Smallest slice, and bots benefit most. The invented names were searched for clashes with existing characters and brands on 2026-12-19, and these were renamed: Overclock to Redline, Short Fuse to Fast Gear, Gearbox to Cog, Rust Bucket to Scrap Heap, Slowpoke to Dawdler, Bonerattler to Knucklebones, Moonfang to Moonrunner, Wolfsbane to Aconite, Gristle to Mangy, Glorp to Tractor Beam, Batwing to Vesper, The Count to Nosferatu, Nightshade to Sanguine, Feral to Rabid.
Built.
2. Theme picker in the lobby, setup and the stable builder; player and stable defaults; results column. Built.
3. Season replacement naming.
4. Backlog, the theme builder: hand-entered user themes, then generated names.
5. Leaderboard breakdowns once data builds up.

## Decided

- **Theme chooser and theme builder (user, 2026-12-19):** players can choose a preset for a single race as well as a season now; the theme builder goes to the backlog.
- **Eras (user, 2026-12-19):** no era restriction. A spread of mixed eras is better, so medieval and later names stay.
- **User themes (user, 2026-12-19):** signed-in players only, and each player's themes are their own, with no sharing.
- **Fun pack (user, 2026-12-19):** dropped for now.
- **Names (user, 2026-12-19):** one name per chariot team. The driver and horses get no names of their own.
- **Bot names (user, 2026-12-19):** short, with a simple mark such as an asterisk in front, and a quick way to look up the bot's strategy.
- **Short names (user, 2026-12-19):** names should be short. Presets apply this as 12 characters or fewer, with one exception: Vercingetorix.
- **Bot card (user, 2026-12-19):** a small card opened from the bot's name, not a full page for each chariot.
- **User theme names (user, 2026-12-19):** both hand-entered and generated. Hand-entered ships first.
- **Robots (user, 2026-12-19):** a Robots theme replaces Kaiju.
- **Aliens and The Armory (user, 2026-12-19):** both added; The Armory was first called "weapons". Colt 45, Fat Man and Excalibur are the user's picks. Colt 45 (a brand name) and Fat Man (the Nagasaki bomb) were questioned, and the user kept both.
- **Iron Beasts (user, 2026-12-19):** added as Tanks, then renamed.
- **Wild Wild West, The Law, Omerta (user, 2026-12-19):** these replace Wild West, Lawmen, and Gangsters and Outlaws, which overlapped. Every western figure, lawman or outlaw, is in Wild Wild West; the other two are not western. Dick Turpin, Ned Kelly, Rob Roy and Robin Hood were dropped.
- **Buccaneers (user, 2026-12-19):** added as Pirates, then renamed. Blackbeard moved here.
- **The Fangs (user, 2026-12-19):** the new title of the Vampires theme. The Hunger (a film) and The Masquerade (a game) were tried first. Bathory, a real countess accused of mass murder, was replaced by Orlok.
- **The Coven (user, 2026-12-19):** witches from myth, folklore and old literature. No one tried or killed in a real witch trial is named. Nannie, the witch in Burns's Tam o' Shanter, replaced her nickname Cutty Sark, now a whisky brand.
- **Clankers (user, 2026-12-19):** the new title of the Robots theme. The word is slang for robots, popularised by Star Wars.
- **Bot pictures (user, 2026-12-19):** a themed bot shows its theme's emblem, with a bot indicator: its bot icon on the corner.
- **Furor Romanus motto (user, 2026-12-19):** a comic twist on "Veni, vidi, vici". *Verti* is "I turned" or "I overturned": I came, I saw, I flipped.
- **Britons and Gauls (user, 2026-12-19):** more famous names, Arthurian ones included. Merlin moved here from Birds of Prey, which gained Sparrowhawk.
- **Heroes of Greece (user, 2026-12-19):** cut. Its best-known names moved to Olympians and Spartans, replacing weaker ones, so Spartans now has heroes who were not from Sparta.
- **Circus Legends (user, 2026-12-19):** cut, which brings the presets to 32. It was the only theme that leaned to no type and kept a separate chariot list, so both are gone.
- **Beasts of Myth (user, 2026-12-19):** beasts from many cultures, not mostly Greek. Beasts that belong to another theme go there: Sphinx to Pharaohs, Cerberus to Olympians, Fenrir to Asgard, Tengu to Rising Sun and Garuda to Kurukshetra. Lewis Carroll's Bandersnatch and Jabberwock replaced Hydra and Medusa, and a dragon's head replaced the trident.
- **Bot types (user, 2026-12-19):** a theme leans a bot towards its paired type but never fixes it. It starts at 55/15/15/15.
- **Names match types (user, 2026-12-19):** a bot's name suits its type, such as Heracles for a Brawler and Loki for a Daredevil.
- **Theme name (user, 2026-12-19):** used and visible wherever a team is listed, custom themes included.
