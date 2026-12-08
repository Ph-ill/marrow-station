#!/usr/bin/env python3
"""Rebuild the original 32 px station placeholders. Requires Pillow (pip install Pillow)."""
from pathlib import Path
from PIL import Image, ImageDraw
ROOT = Path(__file__).resolve().parents[1]
# Explicit palette IDs keep generated pixels within the locked palette.
C = {'ink':'#0A0606','iron':'#2C2A28','steel':'#5C5854','hi':'#8A8680','bone':'#C4B49A',
     'rust':'#6A3A28','sodium':'#E8A020','flesh':'#2E1618','vein':'#5A1824','void':'#120809'}
sheet = Image.new('RGBA', (256, 96))
for i in range(19):
    im = Image.new('RGBA', (32,32), C['iron'] if i < 9 else (0,0,0,0)); d = ImageDraw.Draw(im); d.fontmode = '1'
    def rect(box, c): d.rectangle(box, fill=C[c])
    def line(points,c,w=1): d.line(points, fill=C[c],width=w)
    if i in (0,1,2):
        rect((1,1,30,30),'steel' if i == 0 else 'iron'); line((0,31,31,31),'ink')
        for x,y in [(3,3),(28,3),(3,28),(28,28)]: rect((x,y,x+1,y+1),'hi')
        if i == 1:
            for y in range(5,29,4): line((5,y,26,y),'steel')
        if i == 2:
            for x in range(0,32,8): line((x,18,x+8,10),'sodium',3)
    elif i in (3,4,5):
        rect((0,0,31,31),'ink'); rect((1,1,30,11),'steel'); line((1,1,30,1),'hi')
        rect((2,14,29,29),'iron'); line((2,15,29,15),'rust'); line((4,27,27,27),'steel')
        if i == 4: rect((6,17,25,25),'steel'); line((7,18,24,18),'bone')
        if i == 5:
            for x in (7,23): line((x,2,x,29),'rust',4); line((x-1,2,x-1,29),'hi')
    elif i in (6,7):
        rect((0,0,31,31),'flesh');
        for x in range(0,32,8): line((x,31,x+5,20,x+2,8,x+7,0),'vein',2)
        if i == 7: rect((3,3,28,28),'void'); line((2,2,29,2),'rust',2)
    elif i == 8:
        rect((1,2,30,29),'ink'); rect((3,3,28,26),'steel'); line((15,4,15,25),'ink',2)
        rect((5,6,11,8),'sodium'); rect((20,6,26,8),'sodium')
    elif i == 9: # inset bench: occupies a blocked cell
        rect((1,7,30,29),'ink'); rect((2,5,29,19),'rust'); line((3,5,28,5),'bone',2)
        rect((4,7,12,16),'steel'); rect((16,8,25,13),'ink'); line((18,10,23,10),'sodium')
        rect((4,22,6,31),'steel'); rect((26,22,28,31),'steel')
    elif i == 10:
        rect((3,2,28,30),'ink'); rect((5,3,26,27),'steel'); rect((8,6,23,16),'iron')
        for y in (8,11,14): line((10,y,21,y),'sodium')
        for x in (8,14,20): rect((x,21,x+2,23),'rust')
    elif i == 11:
        for y in (10,22): line((0,y,31,y),'ink',6); line((0,y-1,31,y-1),'rust',4); line((0,y-2,31,y-2),'hi')
    elif i == 12:
        rect((5,8,25,27),'ink'); rect((6,6,24,24),'rust'); line((6,6,24,6),'bone')
        line((7,8,23,23),'steel',2); line((23,8,7,23),'steel',2)
    elif i == 13:
        for x,y in ((5,12),(18,22),(24,8)): rect((x,y,x+5,y+2),'bone')
    elif i == 14:
        for y in (2,29): line((0,y,31,y),'steel',2)
        for x in range(0,32,8): line((x,5,x+4,9),'sodium',2)
    elif i == 15:
        rect((2,8,29,24),'ink'); line((3,9,28,9),'bone'); d.text((4,11),'HAB',fill=C['bone'])
    elif i == 16: # solid structure beyond the room-facing bulkheads
        rect((0,0,31,31),'ink')
    elif i == 17: # jamb with a hazard edge, still fully blocked
        rect((0,0,31,31),'iron'); rect((4,0,27,31),'steel')
        line((5,0,5,31),'hi',2)
        for y in range(0,32,8): line((22,y,27,y+5),'sodium',3)
    elif i == 18: # small nonblocking litter
        rect((6,17,12,20),'bone'); line((19,5,23,11),'rust',2)
    sheet.paste(im, ((i%8)*32,(i//8)*32))
sheet.save(ROOT / 'Art/station/station.png')

# Unlit authoring preview, deliberately separate from simulator/lighting acceptance captures.
import xml.etree.ElementTree as ET
m = ET.parse(ROOT / 'Art/station/station.tmx').getroot()
w, h = int(m.get('width')), int(m.get('height'))
preview = Image.new('RGBA', (w*32,h*32), C['void'])
for layer in m.findall('layer'):
    if layer.get('visible') == '0': continue
    for index, value in enumerate(layer.find('data').text.strip().split(',')):
        tile = int(value) - 1
        if tile < 0: continue
        x, y = tile % 8 * 32, tile // 8 * 32
        preview.alpha_composite(sheet.crop((x,y,x+32,y+32)), (index%w*32,index//w*32))
preview.save(ROOT / 'docs/art/station-room.png')
