# ADV65

ADV65 is an adventure game creator for the SBC65 FPGA computer, running under the OS-65D V3.3 ROM DOS. It's written in 65C02 assembler, for text adventures in the style of Colossal Cave.

You write the adventure as a **script**: a WP65 document describing the rooms, the objects, the words the player can use and the rules of the game. ADV65 **compiles** the script into a game in memory. You can play the game straight away, and save it to disk as a game file that loads and plays without the script.

- **Sentences:** the player can type `TAKE THE LAMP`, `PUT COIN IN SLOT`, `GET ALL`, `TURN ON LAMP`, `THROW FOOD AT DWARF`, or several commands at once: `N.N.GET KEYS` or `S THEN D`.
- **Score and treasures:** treasures score points when they are left in the room you choose. Rules can give points as well.
- **Light and dark:** in dark rooms the player sees nothing without a lit lamp, and the lamp can run out of oil.
- **Characters that wander**, like the dwarves and the pirate.
- **SAVE and RESTORE:** players can save their place in a game to disk.
- **Up to 250 rooms and 250 objects**, with about 15K for the whole game.

`CAVE.TXT` is a small sample adventure in the spirit of Colossal Cave. It has the grate, the lamp, the bird and the snake, a wandering dwarf, XYZZY and PLUGH, and two treasures to bring home.

## Loading and running it

1. At the DOS prompt, type `HL` and send `ADV65.HEX`. HL finishes by itself.
2. Type `GO 3B00`.
3. Save it to disk once with `MS 3B00 6FFF ADV65`. After that, `MR ADV65` loads and starts it.

You can add it to the start-up menu with a line like `8C ADV65 adventures | MR ADV65` in the `MENU` document on drive A.

The menu:

    C  COMPILE A SCRIPT (A WP65 DOCUMENT)
    P  PLAY
    L  LOAD A GAME
    S  SAVE THE GAME
    Q  QUIT TO THE DOS

Names can include a drive, as in `B:CAVE`. The game stays in memory after you quit, so `MR ADV65` again finds it still there.

## Trying the sample

1. Get `CAVE.TXT` onto the disk as a WP65 document. In [XM65](../xm65/README.md), press `U`, give the name `CAVE`, choose `D` for a document, and send `CAVE.TXT` from Tera Term.
2. Run ADV65, press `C` and type `CAVE`. It reads the script twice (PASS 1, PASS 2) and says how big the game is.
3. Press `P` to play. To keep the compiled game, press `S` at the menu and give it a name such as `CAVEGAME`. Later, `L` and `CAVEGAME` loads it again.

You can write scripts in WP65 on the computer, or in any editor on the PC and send them with XM65 as above.

## Playing

The player types commands at the `>` prompt. The first word is a verb; directions can be typed on their own.

| Built in | Words |
|---|---|
| Directions | `N` `S` `E` `W` `NE` `NW` `SE` `SW` `U` `D` `IN` `OUT` (and `NORTH`, `UP`, `ENTER`, `EXIT`, `LEAVE`...), or `GO NORTH` |
| Take, drop | `GET` / `TAKE` / `CARRY` / `PICK` something, or `ALL`; `DROP` something, or `ALL` |
| Look | `LOOK` (or `L`) describes the room in full; `LOOK AT` / `EXAMINE` / `X` something |
| `INVENTORY` (`I`, `INV`) | What you are carrying |
| `SCORE` | Score, out of the most possible, and turns taken |
| `SAVE`, `RESTORE` (`LOAD`) | Save your place to a file, or go back to it |
| `WAIT` (`Z`) | Let time pass |
| `QUIT` (`Q`) | Ends the game, after asking |

Words like `THE`, `A`, `AN` and `SOME` are ignored. `IN`, `INTO`, `ON`, `WITH`, `AT`, `TO`, `FROM`, `OFF` and `UNDER` link two objects (`PUT COIN IN SLOT`). Only the first 8 letters of a word count. A `.` or `THEN` separates commands on one line.

A room is described in full the first time; after that, only its `NAME` is shown, unless the player types `LOOK`.

The text wraps at 64 columns to suit both the OSI screen and an 80-column terminal. The width is the byte at `$3B03`: to change it, set that byte (to `$50` for 80 columns, say) and save the program again with `MS`.

## Writing a script

A script is a WP65 document, one statement per line (a paragraph in WP65). The first word of each line says what the line is. Case doesn't matter, and lines that start with `;` are notes. Commas between words are ignored.

The things in the game have **names** you choose, like `road`, `lamp` and `unlocked`. They are used only in the script. A name must start with a letter and can be up to 15 characters long, and each name can be used for only one thing. The **words** the player types are given separately, with `WORDS` and `VERB`.

### The game

| Line | Meaning |
|---|---|
| `GAME Little Cave` | The title. |
| `INTRO text` | Shown when the game starts. Each `INTRO` line is a paragraph. |
| `START road` | The room the player starts in (otherwise the first room). |
| `TREASURES building` | The room where treasures score their points. |
| `MAXSCORE 40` | The most points possible (otherwise the treasures' points added up). |
| `CARRY 6` | How many objects the player can carry (7 if not given). |
| `INCLUDE B:ROOMS` | Reads another document here, so a big game can be split into several files. An included file can't include another. |

### Rooms

    ROOM road
    NAME You're at the end of the road.
    DESC You are standing at the end of a road before a small brick building...
    EXITS N forest, E building, IN building, S valley
    DARK

`NAME` is the short description, shown when you come back. `DESC` is the full one; more `DESC` lines straight after it add paragraphs. `EXITS` gives a direction, then the room it leads to, as many times as needed; you can use several `EXITS` lines. `DARK` means the player needs a light to see.

### Objects

    OBJECT lamp
    NAME a brass lantern
    DESC There is a shiny brass lamp nearby.
    WORDS LAMP LANTERN
    EXAMINE It is a brass lantern with {fuel} turns of oil left in it.
    AT building
    LIGHT

| Line | Meaning |
|---|---|
| `NAME text` | What the inventory shows, as in `a brass lantern`. |
| `DESC text` | The line shown in the room. Without it, ADV65 shows `There is <name> here.` |
| `WORDS LAMP LANTERN` | The words the player can use for it. Several objects can share a word (a bird, and a bird in a cage). ADV65 picks one you're carrying, then one in the room. |
| `EXAMINE text` | Shown for `EXAMINE`/`LOOK AT`. |
| `AT room` | Where it starts. `AT CARRIED` or `CARRIED` means the player has it at the start. Without `AT`, it starts nowhere and a rule can bring it in later. |
| `FIXED` | It can't be taken. |
| `SCENERY` | It can't be taken and isn't listed in the room. Put it in the room's `DESC` instead. |
| `TREASURE 10` | Points it scores while it's in the `TREASURES` room. |
| `LIGHT` | It gives light when lit (`LIT` at the start, or `LIGHTON` in a rule). |
| `MOVES 40` | It wanders: each turn, a 40% chance that it moves through one of its room's exits. The player is told when it arrives or leaves. |

### Flags, counters and verbs

    FLAG unlocked warned
    COUNTER fuel 150
    VERB UNLOCK
    VERB THROW TOSS
    VERB GET CATCH

A **flag** is on or off; all flags start off. A **counter** holds a number from 0 to 65535 and starts at the value given (0 if none). `{fuel}` in any text shows the counter's value.

`VERB` adds a verb for rules to use, and the words after it mean the same thing. If the first word is already a verb, the others become more words for it. `VERB GET CATCH` makes `CATCH` mean `GET`.

### Rules

Rules are what make the game more than a map. A rule starts with `ON` (for a command) or `EVERY` (for every turn), followed by `IF` lines and action lines:

    ON UNLOCK grate
    IF AT depression
    IF CARRIED keys
    IF NOT unlocked
    SAY The grate is now unlocked.
    SET unlocked

**`ON verb [object] [IN/WITH/AT... object]`** matches what the player typed, as in `ON UNLOCK grate`, `ON THROW food AT dwarf`, `ON TURN ON lamp`, `ON XYZZY` or `ON D`. You can give an object by its name or by one of its words; the rule matches if the word the player typed names that object. Without an object, the rule matches the verb with any object or none.

When the player types a command, ADV65 tries each `ON` rule that matches, in the order they appear in the script. The first one whose `IF` lines are all true runs its actions, and that's the end of the command. If none runs, the built-in action happens (moving, taking, and so on), or `You can't do that here.` for a verb of the script's own. A rule can block a built-in action, such as going down through a locked grate, by matching it with `ON D`.

**`EVERY`** rules run after every turn, all of them whose `IF` lines are true. They're for lamps running down, dwarves throwing knives, and winning.

`IF` lines (each can start with `NOT`):

| Condition | True when |
|---|---|
| `IF AT room` | The player is in the room. |
| `IF HERE object` | The object is carried or in this room. |
| `IF CARRIED object` | The player is carrying it. |
| `IF INROOM object` | It is in this room (not carried). |
| `IF object AT room` | The object is in that room (or `HERE`, `CARRIED`, `NOWHERE`). |
| `IF NEAR object` | It is in a room next to this one. |
| `IF flag` | The flag is on. |
| `IF counter = 5`, `< 5`, `> 5` | Compares a counter (spaces needed around `=`, `<`, `>`). |
| `IF CHANCE 30` | 30% of the time. |
| `IF LIT object` | The object is lit. |
| `IF DARK` | The player can't see. |
| `IF VISITED room` | The player has been there. |

Actions:

| Action | Does |
|---|---|
| `SAY text` | Prints a paragraph. `{counter}` shows a counter. |
| `SET flag`, `CLEAR flag` | Turns a flag on or off. |
| `LET counter 10`, `ADD counter 1`, `SUB counter 1` | Changes a counter (it doesn't go below 0). |
| `MOVE object room` | Moves it there, or `HERE`, `CARRIED` or `NOWHERE`. |
| `SWAP object object` | Swaps where two objects are (to make the lamp `broken`, for example). |
| `GOTO room` | Moves the player there and describes it. |
| `LIGHTON object`, `LIGHTOFF object` | Lights it or puts it out. |
| `SCORE 5` | Adds points. |
| `LOOK` | Describes the room in full. |
| `DIE`, `WIN` | Ends the game, shows the score and asks to play again. |
| `CONTINUE` | Does the built-in action as well, after this rule. |

### When the script has a mistake

ADV65 stops at the first problem it finds. It shows what is wrong, the line number and file name, and the line itself:

    "B": THERE IS NO ROOM, OBJECT, FLAG OR COUNTER OF THAT NAME
    IN LINE 2 OF CAVE
    EXITS N b

## Memory

| Address | Use |
|---|---|
| `$3B00`-`$6FFF` | The program |
| `$7000`-`$77FF` | Track buffer (and the directory) |
| `$7800`-`$7AFF` | Variables |
| `$7B00`-`$83FF` | The script's names while compiling; the game's state while playing |
| `$8400`-`$BFFF` | The compiled game |

A saved game is one track for every 2K of game (`CAVE.TXT` takes 4). A saved position is one track.

## Building

```
python3 tools/fixbr.py ADV.S        # (fixes branches that are out of range)
ca65 --cpu 65C02 ADV.S -o ADV.o
ld65 -C adv.cfg ADV.o -o ADV.BIN -Ln ADV.lbl
python3 tools/mkhex.py ADV.BIN 3B00 ADV65.HEX
```

`build.sh` does the first three steps. `tools/play.py` runs the program in a py65 emulator with simulated disks: it compiles `CAVE.TXT` and plays the commands given on its command line. `tools/emu.py` is the emulator.
