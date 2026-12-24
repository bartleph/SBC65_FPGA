# NET65

NET65 is the first network program for the SBC65 on the **10CL025 board**. It uses the daughter board's Ethernet socket. It:
- answers other machines that ask for its address (ARP);
- answers **ping**, and says who pinged it;
- can ping another machine itself;
- reports the state of the network link.

The FPGA answers ARP and ping by itself even without NET65, and is a telnet server (see `BOARD_10CL025.md`). While NET65 runs, it takes over ARP and ping so it can say who pinged it. Telnet stays in the hardware and keeps working.

It is the first step towards using the network for more: a network drive served by a PC, setting the clock from a time server, and so on.

## Loading and running it

1. At the DOS prompt, type `HL` and send `NET65.HEX`.
2. Type `GO 3B00`.
3. Save it to disk once with `MS 3B00 45FF NET65` (2 tracks). After that, `MR NET65` loads and starts it.

It asks for this machine's IP address. RETURN keeps the one shown: the hardware's address, 192.168.0.65 until changed. The address you give goes into the hardware too, so the telnet server uses the same one.

Pick an address that:
- is on the same network as your PC (the first three numbers the same as the PC's);
- nothing else is using.

The MAC address is `02:65:02:00:00:` followed by the last number of the IP address, so two SBCs on one network don't clash.

## Keys

| Key | |
|---|---|
| `P` | ping another machine: type its IP address. NET65 finds it on the network, sends it 4 pings and shows each reply |
| `I` | change this machine's IP address (the telnet server's too), until the power goes off. To set it at every start, use a `;IP` line in the `MENU` file (see `netdrive/README.md`) |
| `L` | the link: which PHY answered, whether the cable is connected, and the speed |
| `Q` | back to the DOS |

While it waits for a key, NET65 keeps answering the network, and shows `PINGED BY` and the address each time someone pings it.

## Trying it

From a Windows PC on the same network, in a Command Prompt:

```
ping 192.168.0.65
```

Use the address you gave NET65. Each ping shows a reply on the PC and a `PINGED BY` line on the SBC. Try `ping -l 1400 192.168.0.65` for big pings too.

On the SBC, `P` and your PC's or router's address (for example `192.168.0.1`) pings the other way. Windows' firewall normally blocks incoming pings, so try the router first if the PC doesn't reply.

## If it doesn't work

- **`L` says no link:** check the cable, and that the socket's lights come on.
- **`L` says 1000 Mbit/s:** the FPGA only handles 10 and 100. It tells the PHY not to offer 1000 when the FPGA starts, so this shouldn't happen. If it does, please report it.
- **`L` says no PHY answers:** the FPGA image may be older than the Ethernet port. NET65 also says `NO ETHERNET PORT HERE` if `$C0FF` doesn't read `$45`.
- **No answer to ping:**
  - check that the address is on the PC's network;
  - check that nothing else has the same address;
  - from the PC, `arp -a` shows whether it found the SBC's MAC address.

## The Ethernet port ($C0F0-$C0FF)

This is the hardware NET65 uses, in `rtl/eth_mii.vhd`. It does the wire-level work:
- the preamble, the CRC-32 checksum and padding to 60 bytes on frames it sends;
- on frames it receives, it checks the checksum and keeps only frames for this MAC address or broadcasts.

Its telnet engine sees every frame first. It answers ARP and ping for its IP address, and handles TCP port 23. A program gets the other frames only after setting `$C0FF` bit 1. Without that bit they are dropped, and so are any still waiting when the program clears it.

A program sees whole frames, from the destination address to the end of the data. It reads and writes them through a pointer and a data port.

| Address | |
|---|---|
| `$C0F0` | Read: bit 0 a frame is waiting, bit 1 still sending, bit 2 PHY set up, bit 3 frames were lost (both slots were full; reading clears it).<br>Write: bit 0 finished with the received frame, bit 1 send, bit 2 pointer to 0 |
| `$C0F1` | pointer, low byte |
| `$C0F2` | pointer, bits 8-10 in bits 0-2; bit 7: 1 = the send buffer, 0 = the received frame |
| `$C0F3` | the byte at the pointer; the pointer steps on after each read or write |
| `$C0F4`, `$C0F5` | length of the received frame |
| `$C0F6`, `$C0F7` | length to send (shorter than 60 is padded) |
| `$C0F8` | MDIO, bit by bit: bit 0 MDC, bit 1 data out, bit 2 drive the data line, bit 3 hold the PHY in reset; reads bit 4 = data in |
| `$C0F9`-`$C0FE` | page 0: this machine's MAC address (02:65:02:00:00:41 until changed).<br>Page 1: `$C0F9`-`$C0FC` this machine's IP address (192.168.0.65 until changed); `$C0FD` bit 0 reads 1 while a telnet connection is open |
| `$C0FF` | reads `$45` ("E").<br>Write: bit 0 take every frame, not just this machine's; bit 1 give frames to the program; bit 2 the program answers ARP and ping itself (telnet stays in the hardware); bit 7 page 1 for `$C0F9`-`$C0FE`. A reset clears it. NET65 writes `$06` |

It holds two received frames. If a third arrives before the program has finished with the first, it is dropped, and bit 3 of `$C0F0` is set. The MAC and IP addresses, and an open telnet connection, survive a reset.

When the FPGA starts, the port holds the PHY in reset for 20 ms. Then it tells the PHY (over MDIO) not to offer 1000 Mbit/s, so the link comes up at 100 Mbit/s (or 10), which the port's 4-bit MII connection carries.

## Memory

| Address | Use |
|---|---|
| `$3B00-$4599` | program |
| `$4800-$4DFF` | the received frame |
| `$4E00-$53FF` | the frame to send |
| `$30-$3B` | zero page, put back on exit |

## Building

```
ca65 --cpu 65C02 NET.S -o NET.o
ld65 -C net.cfg NET.o -o NET.BIN
python3 ../xm65/tools/mkhex.py NET.BIN 3B00 NET65.HEX
node test_net.js
```

`test_net.js` runs NET65 on the web simulator's machine model. It plays the other machines on the network, and checks the ARP answers, ping replies of several sizes (with their checksums), `P`, `I` and `L`.

`../sim/tb_c25_net.vhd` runs it on the whole FPGA design in GHDL: the real 65C02 core and the real Ethernet hardware, with the DOS loading NET65 from the card. `../sim/net_sys.py` makes its frames and checks the replies.
