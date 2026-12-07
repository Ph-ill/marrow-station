"""The Suture HUD locked in data/ui.json."""
import json
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]


class SutureLayoutTests(unittest.TestCase):
    def setUp(self):
        self.ui = json.loads((ROOT / 'data' / 'ui.json').read_text())

    def test_button_arc_is_replaced_by_the_grid(self):
        ui = self.ui
        self.assertNotIn('buttonArc', ui['input'])
        grid = ui['input']['buttonGrid']
        self.assertEqual(grid['layout'], '2x2, bottom-right')
        self.assertEqual(grid['buttons'], ['context', 'tool', 'sprint', 'build'])
        self.assertEqual(ui['minTouch'], 56)
        self.assertEqual(grid['buttonPt'], 56)
        self.assertEqual(grid['knobPt'], 64)
        self.assertEqual(grid['pitchPt'], 68)
        self.assertEqual(grid['minGapPt'], 8)
        self.assertGreaterEqual(grid['pitchPt'] - grid['buttonPt'], grid['minGapPt'])

    def test_walk_buttons_sit_on_that_pitch(self):
        walk = self.ui['walkModeHud']
        pitch = self.ui['input']['buttonGrid']['pitchPt']
        build, sprint = walk['buildButton'], walk['sprintButton']
        tool, context = walk['toolButton'], walk['contextButton']
        self.assertEqual([sprint[0] - build[0], context[0] - tool[0]], [pitch, pitch])
        self.assertEqual([tool[1] - build[1], context[1] - sprint[1]], [pitch, pitch])
        self.assertEqual(build[1], sprint[1])
        self.assertEqual(tool[0], build[0])
        for rect in (build, sprint, tool, context):
            self.assertEqual(rect[2:], [56, 56])

    def test_cards_stick_and_confirm_are_the_suture_rects(self):
        walk, build = self.ui['walkModeHud'], self.ui['buildModeHud']
        self.assertEqual(walk['quotaCard'], [8, 8, 240, 114])
        self.assertEqual(walk['powerCard'], [502, 8, 240, 114])
        self.assertEqual(walk['tickerStrip'], [256, 8, 238, 68])
        self.assertEqual(walk['stickZone'], [0, 130, 300, 239])
        self.assertEqual(walk['mapButton'], [682, 130, 56, 56])
        self.assertEqual(walk['contextPrompt'], [478, 301, 136, 56])
        self.assertEqual(build['quotaCard'], [8, 8, 240, 114])
        self.assertEqual(build['powerCard'], [502, 8, 240, 114])
        self.assertEqual(build['confirm'], [682, 130, 56, 188])
        self.assertEqual(build['confirmCentreYs'], [158, 224, 290])
        self.assertEqual(build['walkPad'], [8, 241, 112, 112])
        self.assertEqual(build['buildBar'], [157, 299, 396, 56])
        self.assertFalse(build['tickerStripVisible'])
        self.assertEqual(self.ui['gutter'], 8)
        self.assertEqual(self.ui['minLabelPt'], 11)
        self.assertIn('suture', self.ui)
