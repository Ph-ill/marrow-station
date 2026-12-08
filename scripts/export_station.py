#!/usr/bin/env python3
"""Export canonical simulation rows and an MSKTiled-compatible embedded TMX. Stdlib only.
Run after Tiled edits; --check rejects stale exports and inconsistent visible collision.
"""
import argparse
import copy
import json
from pathlib import Path
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
ART = ROOT / 'Art/station'

def export(check=False):
    m = ET.parse(ART / 'station.tmx').getroot()
    assert m.get('orientation') == 'orthogonal' and m.get('infinite') == '0'
    assert m.get('tilewidth') == m.get('tileheight') == '32'
    w, h = int(m.get('width')), int(m.get('height'))
    props = {p.get('name'): int(p.get('value')) for p in m.findall('./properties/property')}
    ox, oy = props['originX'], props['originY']
    ref = m.find('tileset')
    assert ref.get('source') == 'station.tsx' and ref.get('firstgid') == '1'
    ts = ET.parse(ART / ref.get('source')).getroot()
    kinds = {}
    for t in ts.findall('tile'):
        p = {p.get('name'): p.get('value') for p in t.findall('./properties/property')}
        assert p['ground'] in ('plating', 'wall', 'hold')
        assert (p['blocked'] == 'true') == (p['ground'] == 'wall')
        kinds[int(t.get('id')) + 1] = p['ground']
    layers = {}
    for l in m.findall('layer'):
        assert int(l.get('width')) == w and int(l.get('height')) == h
        d = l.find('data'); assert d.get('encoding') == 'csv'
        values = [int(v.strip()) for v in d.text.strip().split(',')]
        assert len(values) == w*h and all(v == 0 or v in kinds for v in values)
        layers[l.get('name')] = values
    assert set(layers) == {'Structure', 'Fixtures', 'Simulation'}
    assert m.find("layer[@name='Simulation']").get('visible') == '0'
    rows = []
    for y in range(h):
        row = ''
        for x in range(w):
            i = y*w+x
            ground = kinds[layers['Simulation'][i]]
            visible = layers['Fixtures'][i] or layers['Structure'][i]
            assert (kinds[visible] == 'wall') == (ground == 'wall'), f'render/collision mismatch at {ox+x},{oy+y}'
            row += {'wall':'#','plating':'.','hold':'H'}[ground]
        rows.append(row)
    map_path = ROOT / 'data/map.json'
    data = json.loads(map_path.read_text())
    assert ox >= 0 and oy >= 0 and ox+w <= data['size'][0] and oy+h <= data['size'][1]
    data['stationRoom'] = {'rect':[ox,oy,w,h], 'rows':rows}
    runtime = copy.deepcopy(m)
    embedded = copy.deepcopy(ts); embedded.set('firstgid','1')
    runtime.remove(runtime.find('tileset')); runtime.insert(1, embedded)
    # Origin is app metadata, unsupported by MSKTiled's map property parser.
    runtime.remove(runtime.find('properties'))
    ET.indent(runtime)
    outputs = {map_path: json.dumps(data, indent=1)+'\n',
               ART/'station-runtime.tmx': '<?xml version="1.0" encoding="UTF-8"?>\n'+ET.tostring(runtime, encoding='unicode')+'\n'}
    for path, text in outputs.items():
        if check:
            assert path.read_text() == text, f'{path.relative_to(ROOT)} is stale; run scripts/export_station.py'
        else:
            path.write_text(text)
    print(f'Station map: {w}x{h} at {ox},{oy}; {sum(r.count(".")+r.count("H") for r in rows)} walkable cells; render/collision agree')

if __name__ == '__main__':
    parser = argparse.ArgumentParser(); parser.add_argument('--check', action='store_true')
    export(parser.parse_args().check)
