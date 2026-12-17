# step 1: the card's directories, the demo disk and the documents
import sys, json; sys.path.insert(0, '.')
from mkcard import *
import os
os.chdir(os.path.dirname(os.path.abspath(__file__)))
R='../../../'
DIRED=os.environ.get('DIRED_BAS')     # a newer DIRED.BAS to type in (optional)
NS=8
c=Card()
c.from_json(0,json.load(open('demo_disk.json')))
for sl in range(1,NS): c.blankdir(sl)
A=Disk(c,0)
if DIRED: A.delete('DIRED.BAS')     # replaced by step 2
MENU='''  SBC65 FPGA  -  65C02D V4.2   (web simulator)

; key, drive, what the menu shows | the DOS command
1A BASIC                    | BA
2C CALC65 spreadsheet       | MR CALC65.APP
3C DB65 database            | MR DB65.APP
4C WP65 word processor      | MR WP65.APP
5E ASM65 assembler          | AS
6E BUG65 debugger           | MR BUG65
7A Forth                    | FT
8F ADV65 adventures         | MR ADV65
9C MicroChess               | MR CHESS.APP
IC Space Invaders           | MR INVADERS.MC
'''
A.add('MENU',document(MENU))
F=Disk(c,5)
F.add('CAVE',document(open(R+'adv65/CAVE.TXT').read()))
c.label(NS)
open('step1.img','wb').write(c.image(NS))
