#!/bin/sh
# Build the web simulator: sbc65-fpga-simulator.html (needs python3 and node)
#   step 1 (python): the card's directories, the demo disk, MENU and CAVE documents
#   step 2 (node):   the programs, loaded with HL and saved with MS by the ROM itself
#   step 3 (node):   ADV65 compiles CAVE and saves CAVEGAME
#   then build.py puts the ROM, font, card and scripts into one HTML file
# DIRED_BAS=path/DIRED.BAS ./build.sh  also types in a newer DIRED.BAS
set -e
cd "$(dirname "$0")"
python3 card/build1.py
node card/build2.js > /dev/null
node card/build3.js
python3 build.py
