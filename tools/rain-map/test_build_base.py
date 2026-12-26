"""Checks of the relief and shore line code in build_base.py with made-up land (no download).

    python tools/rain-map/test_build_base.py
"""
import os
import sys
import tempfile
import unittest

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_base as bb  # noqa: E402


class GridTests(unittest.TestCase):
    def test_tiles_are_the_ones_of_web_mercator(self):
        columns, rows = bb.tiles(6)
        self.assertEqual((columns[0], columns[-1]), (35, 40))  # 22 E and 48.5 E
        self.assertEqual((rows[0], rows[-1]), (23, 25))  # 45 N and 33 N
        left, top, pixel, height, width = bb.grid(6)
        lon, lat = bb.degrees(np.array([left, left + width * pixel]), np.array([top, top - height * pixel]))
        np.testing.assert_allclose(lon, [16.875, 50.625], atol=1e-9)
        np.testing.assert_allclose(lat, [45.0890, 31.9522], atol=1e-3)


class ShadeTests(unittest.TestCase):
    def test_a_hill_is_dark_on_the_side_away_from_the_north_west(self):
        y, x = np.mgrid[-50:51, -50:51]
        hill = 1500 * np.exp(-(x ** 2 + y ** 2) / 400)
        alpha = bb.shade(hill, np.full(101, 470.0), 7)
        self.assertGreater(alpha[62, 62], 0.2)  # south east
        self.assertEqual(alpha[38, 38], 0)  # north west
        self.assertEqual(alpha[0, 0], 0)  # flat
        self.assertLessEqual(alpha.max(), bb.DARKEST)

    def test_the_shade_fades_at_the_rim(self):
        lon, lat = np.array([bb.WEST - 1, bb.WEST + bb.FADE / 2, 35.0]), np.array([39.0])
        np.testing.assert_allclose(bb.edge(lon, lat)[0], [0, 0.5, 1])


class TileTests(unittest.TestCase):
    def test_shade_is_written_and_empty_tiles_are_not(self):
        from PIL import Image

        _, _, _, height, width = bb.grid(5)
        alpha = np.zeros((height, width))
        alpha[100:200, 100:300] = 0.4
        with tempfile.TemporaryDirectory() as out:
            bb.write_tiles(alpha, 5, out)
            files = [os.path.relpath(os.path.join(folder, name), out).replace(os.sep, "/")
                     for folder, _, names in os.walk(out) for name in names]
            columns, rows = bb.tiles(5)
            self.assertEqual(files, [f"relief/5/{columns[0]}/{rows[0]}.webp"])
            with Image.open(os.path.join(out, files[0])) as picture:
                pixels = np.array(picture.convert("RGBA"))
        self.assertEqual(pixels.shape, (512, 512, 4))
        self.assertAlmostEqual(int(pixels[150, 200, 3]), 102, delta=6)
        self.assertLess(int(pixels[400, 400, 3]), 4)
        self.assertLess(int(pixels[150, 200, :3].max()), 8)


class ShoreTests(unittest.TestCase):
    def setUp(self):
        try:
            import shapely  # noqa: F401
        except ImportError:
            self.skipTest("shapely is only installed where the base is built")

    def land(self, west, south, east, north):
        from shapely.geometry import Polygon

        corners = [(west, south), (east, south), (east, north), (west, north)]
        return Polygon([(bb.x_of(lon), bb.y_of(lat)) for lon, lat in corners])

    def points(self, line):
        return (np.cumsum(np.array(bb.coded(line)).reshape(-1, 2), axis=0) / 1000).tolist()

    def test_an_island_is_a_closed_line(self):
        lines = bb.shores([self.land(30, 40, 31, 41), self.land(33, 40, 33.001, 40.001), self.land(60, 40, 61, 41)])
        self.assertEqual(len(lines), 1)  # the speck and the land outside are left out
        found = self.points(lines[0])
        self.assertEqual(found[0], found[-1])
        self.assertEqual(sorted(found[:-1]), [[30, 40], [30, 41], [31, 40], [31, 41]])

    def test_the_cut_along_the_rim_is_not_a_shore(self):
        lines = bb.shores([self.land(10, 30, 30, 40)])  # reaches beyond the west and the south of the area
        self.assertEqual(len(lines), 1)
        self.assertEqual(sorted(self.points(lines[0])), [[bb.WEST, 40], [30, bb.SOUTH], [30, 40]])


if __name__ == "__main__":
    unittest.main()
