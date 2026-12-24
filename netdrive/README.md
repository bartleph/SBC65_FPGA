# The network drive (10CL025 board)

One drive letter on the SBC, for example P, can be a disk image kept on another computer on your network, such as a Raspberry Pi. Everything works on it as on any other drive: `DI`, `SE P`, `PU` and `LO` from BASIC, the applications' load and save, `CO` and so on. Files saved there sit in one file on the Pi, which you can back up or copy like any other file.

The server program is `netdrive.py`. It's one Python 3 file with nothing to install.

## On the Pi

1. Copy `netdrive.py`, `ndfs.py`, `ndweb.py` and `ndfiles.py` to the Pi, into a folder of its own:
   ```
   mkdir -p ~/netdrive
   ```
   Then copy the files across, for example with WinSCP, or with `scp netdrive.py ndfs.py ndweb.py ndfiles.py pi@192.168.1.217:netdrive/` from the PC.

2. Try it by hand first:
   ```
   cd ~/netdrive
   python3 netdrive.py netdrive.img --web
   ```
   The first time, it makes an empty disk image, `netdrive.img`, and says `serving netdrive.img on UDP port 6502`. It then prints a line for every block the SBC reads or writes. Press Ctrl-C to stop it.

3. To have it start by itself whenever the Pi starts, copy `netdrive.service` to the Pi, then:
   ```
   sudo cp netdrive.service /etc/systemd/system/
   sudo systemctl daemon-reload
   sudo systemctl enable --now netdrive
   systemctl status netdrive --no-pager
   ```
   The service file expects the user `pi` and the folder `/home/pi/netdrive`; edit it if yours differ. It starts the web page too (`--web 8065`). To watch it working: `journalctl -u netdrive -f`. After copying new versions of the files, `sudo systemctl restart netdrive`.

## On the SBC

Add these lines to the MENU file on drive A. Edit it with WP65 (`^KL` to load `MENU`, `^KS` to save):

```
;SERVER 192.168.0.59
;DRIVE P
```

The SBC reads them at start-up, and after every reset (F10, KEY0, or Alt+B in Tera Term). The menu doesn't show lines that start with `;`.

- `;SERVER` is the Pi's address.
- `;DRIVE` is the letter to use; P, the last one, is a good choice.

The same place takes the SBC's own address, which the telnet server uses too:

```
;IP 192.168.1.50
```

Without an `;IP` line, the address is 192.168.0.65.

Then, at the DOS prompt:

```
SE P
DI
```

The first time, you'll see an empty directory with 38 free tracks.

## The files from your PC

### The web page

Start the server with `--web` (the service file does), then open **http://192.168.1.217:8065/** in your PC's browser (the Pi's address, port 8065). It shows:

- the disk's directory, and a map of its 40 tracks;
- **View** for programs, documents and Forth screens;
- **Download**, **Rename** and **Delete** for each file;
- an area to drop files onto, to put them on the disk.

It refreshes itself every few seconds, so it shows what the SBC saves.

There's no password. It is meant for your own network, so don't publish port 8065 through your router or the Cloudflare tunnel. To keep it on the Pi alone, add `--web-bind 127.0.0.1`.

### ndfiles.py: the command line

On the Pi, or on the PC with Python:

```
python3 ndfiles.py netdrive.img ls
python3 ndfiles.py netdrive.img get HELLO.BAS              -> HELLO.BAS.txt
python3 ndfiles.py netdrive.img get --all backup           every file, into the folder backup
python3 ndfiles.py netdrive.img put myprog.bas             -> MYPROG.BAS
python3 ndfiles.py netdrive.img put letter.txt LETTER      -> LETTER, a WP65 document
python3 ndfiles.py netdrive.img cat MENU
python3 ndfiles.py netdrive.img rm OLDFILE
python3 ndfiles.py netdrive.img mv OLD NEW
```

It works on your SD card images too. Add `--drive A` (B, C and so on) to choose which of the card's disks:

```
python3 ndfiles.py card.img ls --drive C
```

On the PC, run it on a copy of the image or on the card image. On the Pi it is safe to use on the image the server is using, because it waits while the server handles a block.

### What the files turn into

| On the SBC | On the PC | Notes |
|---|---|---|
| BASIC program | a text listing, `NAME.BAS.txt` | Tokenised and saved exactly as BASIC's `PU` would. Graphics lines keep their `!`. |
| WP65 document | plain text, `NAME.txt` | Windows line ends on the PC; CR on the SBC. |
| Forth screens (`.FTH`) | text, 16 lines of 64 a screen | |
| anything else (programs, `BASIC.SYS`, data) | `NAME.65d` | An exact copy, sectors and all, that `put` or the web page puts back as it was. |

When putting files on the disk, the PC file's name decides what it becomes:

| PC file | Becomes |
|---|---|
| `NAME.BAS.txt` or `NAME.bas` | a BASIC program |
| `NAME.FTH.txt` | Forth screens |
| any other `.txt` | a WP65 document |
| `.65d` | the copied file, back as it was |
| any other file | its bytes, as they are |

The name on the disk is the PC name without `.txt`, in capitals: up to 14 letters, digits and `. - _ $`.

Don't save from the SBC at the same moment as changing files from the PC. Both would be updating the same directory.

## Printing

The SBC's printer, the DOS's output device #4, prints on a network printer, through `netdrive.py` on the Pi. On the SBC:

| | Prints |
|---|---|
| `PRINT #4,"HELLO"` in BASIC | one line |
| `LIST #4` in BASIC | the program |
| `^KP` then `N` in WP65 | the document, with its margins, pages, headers and footers |
| `IO ,09` at the DOS prompt | everything from then on, on the screen and the printer (`IO ,01` stops it) |

The SBC sends the text to the Pi a line at a time, with the same retries as the network drive. On the Pi, `netdrive.py` collects it, and when nothing more has come for 5 seconds the job is finished and printed.

Tell `netdrive.py` where the printer is. Add `--printer` and its address to the `ExecStart` line of the service file (or when you run it by hand):

```
ExecStart=/usr/bin/python3 /home/pi/netdrive/netdrive.py /home/pi/netdrive/netdrive.img --quiet --web 8065 --printer 192.168.1.40
```

(with your printer's address, from its network settings or your router's list of devices). Then `sudo systemctl daemon-reload` and `sudo systemctl restart netdrive`.

It sends the text to the printer's raw port, 9100, with PCL settings in front:

- A4 paper (`--paper letter` for Letter);
- Courier at 10 characters an inch;
- 6 lines an inch and 66 lines a page, which is how WP65 makes its pages;

and it ejects the last page. Colour codes from the DOS's screen output are taken out.

Other places a job can go:

| Option | |
|---|---|
| `--print-cmd "lp -d Brother"` | a command that takes the text: for example CUPS, if the printer is set up on the Pi |
| `--print-dir DIR` | a text file for each job, in `DIR` (as well as printing) |
| `--print-idle 5` | the seconds of quiet that end a job |

With no `--printer` or `--print-cmd`, each job is kept as a text file in `prints`, beside the image, so you can see that printing works before the printer is set up.

If the server doesn't answer, what the SBC prints is dropped, and printing stays off so that programs aren't held up. It comes back on when the network drive next works, or after a reset.

## Things to know

- **It takes the RAM disk's place.** The network drive uses the RAM disk's route through the ROM, so the two can't be used at the same time. `MO P R` turns drive P back into the RAM disk until the next reset. `MO P 15` (any number) turns it back into an SD card drive.
- **When the server isn't there**, the SBC tries each block 6 times, about 3 seconds in all, then gives a disk error (`ERR #A` or `ERR #2`). Nothing hangs.
- **Speed:** a block is 512 bytes, so a 2K track is about five round trips. That's fast on a home network, slower than the SD card but much faster than XMODEM.
- **A server with two addresses** (cable and Wi-Fi on the same network, as `ip -4 addr` shows) is fine: `netdrive.py` answers from whichever address the SBC asked. Use the wired one in `;SERVER` if you can. Its DHCP address can change, so reserve it in your router.
- **One SBC per image.** Two SBCs writing to one image at once would spoil it. To serve two SBCs, run two servers on different ports. The SBC always uses port 6502, so each server would need its own Pi, or `--allow` to pick one SBC each.

## Moving disks between the SD card and the server

`netdrive.py` can copy a drive out of, or into, an SD card image made by `hfe2sd -r` (as used to make your card):

```
python3 netdrive.py netdrive.img --from-card card.img --drive B
python3 netdrive.py netdrive.img --to-card card.img --drive B
```

The first copies drive B of the card image into `netdrive.img` (replacing it), then starts serving it. The second copies `netdrive.img` into the card image's drive B, then stops. "Drive B" means the second disk image on the card, as the SBC mounts it after start-up.

Other options:

| Option | |
|---|---|
| `--port 6502` | a different UDP port (the SBC uses 6502) |
| `--read-only` | refuse writes |
| `--allow 192.168.1.50` | answer only this SBC |
| `--quiet` | don't print each block |

## How it works

The ROM's extension (`rom/XROM.S`, which only the 10CL025 board has) does the work:

- **At start-up**, the menu loads the MENU file as usual. The first time after a reset, it then calls `XBOOT`, which applies the `;IP`, `;SERVER` and `;DRIVE` lines from that copy, so start-up reads the disk no more than before. Typing `MN` later doesn't apply them again.
- **On every block of the network drive**, `XNET` takes over. The RAM disk code in `rom/SD.S` hands it the block through `NETQ`.

`XNET` finds the server's MAC address with ARP, then asks for the block by UDP:

| | Bytes |
|---|---|
| Request | `N` `D` op seq block(hi lo), then 512 bytes for a write. Op 1 = read, 2 = write |
| Answer | `N` `D` op+$80 seq block(hi lo) status, then 512 bytes for a read. Status 0 = done |

The image has the SD card's drive layout: 3200 blocks of 512 bytes, block = track × 80 + (sector − 1) × 5 + part. Part 0 is a sector's info block ($A5, track, sector, pages) and parts 1-4 its data.

While a block is in progress, `$C0FF` bit 1 is set so that frames reach the CPU. Afterwards it is 0 again, and the hardware goes on answering ARP, ping and telnet.

The SBC keeps these settings in RAM the DOS doesn't otherwise use:

| Address | |
|---|---|
| `$3550-$3553` | the server's IP address |
| `$3554-$3559` | its MAC address |
| `$355A` | `$A5` when the MAC address is known |
| `$355B` | the request number |
| `$3573` | the drive (1-16) |
| `$3574` | bit 7: that drive is the network drive. Bit 6: take the settings the next time the menu is shown (set at reset) |
| `$353B-$353E` | printing: bytes waiting (2), printing off, set up |
| `$2E5A-$2E5D` | during a request only: its type, operation and length (the graphics statements' scratch bytes) |

`$3540-$354F` belong to the DOS's `ML` and `MR` (the program's load and run addresses), and `$3500-$353A` to its track map and name buffer, so nothing here may use them.

Printing (`XPRCH`): device #4's entry in the DOS's table points at `PRGO` in the main ROM, which hands the character to the extension ROM. It is written straight into the Ethernet send buffer after the headers, and a line feed, a form feed or 1024 bytes send it, as `"N" "P" 3 seq 0 0 text`. The answer is `"N" "P" $83 seq 0 0 status`. A network-drive block first sends anything waiting to be printed, because both use the send buffer.

## Tests

- `node test_netdrive.js CARD.img` runs the real ROM on the web simulator's machine model. The test plays the server, answering ARP and the UDP requests. It checks:
  - the start-up settings;
  - `DI` on the empty network drive;
  - BASIC `PU` and `LO` of a program, and running it;
  - two lost packets, retried;
  - the server going away and coming back;
  - drive A still working;
  - `MO P R`;
  - a reset.
- The same test checks printing: `PRINT #4`, `LIST #4`, `IO ,09`, a lost print packet (sent again, printed once), and a server that doesn't answer (printing dropped without holding BASIC up). With `WP65_HEX=../wp65/WP65.HEX` it also loads WP65, types a letter and prints it with `^KP N`: one 66-line page with its footer.
- `node test_netdrive.js CARD.img 16502` runs the same test against the real `netdrive.py` on UDP port 16502.
- `ndfs.py` was checked against the real BASIC on the simulator. Lines typed into BASIC and saved with `PU` came out byte for byte the same as the same listing put on the disk by `ndfiles.py`. The test lines covered quotes, `REM`, `DATA`, `?`, `DISK!`, graphics `!` after `:` and `THEN`, and keywords inside names. Files it writes load, `LIST` and `TY` correctly, and every program on the web simulator's card converts to text and back unchanged.
- `mktestcard.py` makes the test card: the web simulator's card, with the three setting lines added to its MENU file.
