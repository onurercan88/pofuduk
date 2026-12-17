"""Checks of the picture code in build_frames.py with made-up model data (no download, no GRIB files).

    python tools/rain-map/test_build_frames.py
"""
import datetime as dt
import json
import os
import re
import struct
import sys
import tempfile
import unittest
import zlib

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_frames as bf  # noqa: E402


def cells(spacing=0.06, west=24.0, east=46.5, south=34.0, north=44.0, seed=1):
    """Cell centres on a slightly shaken lattice, like the model's irregular mesh."""
    rng = np.random.default_rng(seed)
    lon, lat = np.meshgrid(np.arange(west, east, spacing), np.arange(south, north, spacing))
    lon, lat = lon.ravel(), lat.ravel()
    return lat + rng.uniform(-0.2, 0.2, lat.size) * spacing, lon + rng.uniform(-0.2, 0.2, lon.size) * spacing


def decode(data):
    """Pixels of a PNG written by bf.png (8 bit RGBA, "up" filter)."""
    assert data[:8] == b"\x89PNG\r\n\x1a\n"
    position, idat, width, height = 8, b"", 0, 0
    while position < len(data):
        length, kind = struct.unpack(">I4s", data[position:position + 8])
        body = data[position + 8:position + 8 + length]
        assert zlib.crc32(kind + body) == struct.unpack(">I", data[position + 8 + length:position + 12 + length])[0]
        if kind == b"IHDR":
            width, height = struct.unpack(">II", body[:8])
        elif kind == b"IDAT":
            idat += body
        position += 12 + length
    raw = np.frombuffer(zlib.decompress(idat), np.uint8).reshape(height, 1 + width * 4)
    assert (raw[:, 0] == 2).all()
    return np.cumsum(raw[:, 1:].reshape(height, width, 4), axis=0, dtype=np.uint8)


class GridTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.lat, cls.lon = cells()
        cls.grid = bf.Grid(cls.lat, cls.lon)

    def test_a_linear_field_is_reproduced_exactly(self):
        field = 0.3 * self.lon - 0.7 * self.lat + 5
        expected = (0.3 * self.grid.lon - 0.7 * self.grid.lat + 5).reshape(self.grid.height, self.grid.width)
        np.testing.assert_allclose(self.grid.sample(field), expected, atol=1e-3)

    def test_a_constant_stays_constant(self):
        np.testing.assert_allclose(self.grid.sample(np.full(self.lat.shape, 2.5)), 2.5, atol=1e-4)

    def test_an_isolated_cell_keeps_most_of_its_value(self):
        field = np.zeros(self.lat.shape)
        wanted = np.argmin((self.lon - 35) ** 2 + (self.lat - 39) ** 2)
        field[wanted] = 10.0
        picture = self.grid.sample(field)
        self.assertGreater(picture.max(), 5.5)  # the Gaussian blur it replaces kept only 35-45 %
        self.assertLessEqual(picture.max(), 10.0 + 1e-3)

    def test_image_shape_follows_web_mercator(self):
        self.assertEqual(self.grid.width, bf.WIDTH)
        self.assertEqual(self.grid.height, 386)

    def test_north_is_up_west_is_left_and_rows_are_mercator(self):
        # numbers written out, not taken from the code: the apps stretch the image over these bounds
        lat, lon = self.grid.sample(self.lat), self.grid.sample(self.lon)
        self.assertAlmostEqual(lat[0, 0], 43.0, delta=0.05)
        self.assertAlmostEqual(lat[-1, 0], 35.0, delta=0.05)
        self.assertAlmostEqual(lat[193, 0], 39.10, delta=0.05)  # Mercator; evenly spaced rows would give 39.0
        self.assertAlmostEqual(lon[0, 0], 25.0, delta=0.05)
        self.assertAlmostEqual(lon[0, -1], 45.5, delta=0.05)

    def test_too_few_cells_is_an_error(self):
        lat, lon = cells(spacing=0.5)
        with self.assertRaises(SystemExit):
            bf.Grid(lat, lon)

    def test_cells_missing_at_the_edge_of_the_map_are_an_error(self):
        keep = self.lon < 40  # the east of the map would have nothing to interpolate from
        with self.assertRaises(SystemExit):
            bf.Grid(self.lat[keep], self.lon[keep])

    def test_even_a_few_pixels_without_cells_are_an_error(self):
        keep = self.lon - self.lat < 10.3  # cuts a corner of about 40 pixels off the south east of the map
        with self.assertRaises(SystemExit):
            bf.Grid(self.lat[keep], self.lon[keep])


class PaintTests(unittest.TestCase):
    def one(self, mm, snow=False):
        return bf.paint(np.array([[mm]]), np.array([[snow]]))[0, 0]

    def test_nothing_below_the_floor(self):
        for mm in (0.0, 0.05, 0.1, bf.FLOOR):
            self.assertEqual(self.one(mm)[3], 0)

    def test_fully_drawn_above_the_fade(self):
        mm = bf.FLOOR + bf.FADE
        stops = np.log([s[0] for s in bf.RAIN])
        self.assertAlmostEqual(self.one(mm)[3], 255 * np.interp(np.log(mm), stops, [s[2] for s in bf.RAIN]), delta=0.01)
        self.assertGreater(self.one(mm)[3], self.one(mm - bf.FADE / 2)[3])

    def test_opacity_never_falls_with_more_rain(self):
        for snow, scale in ((False, bf.RAIN), (True, bf.SNOW)):
            alphas = [self.one(mm, snow)[3] for mm in np.geomspace(0.01, 50, 80)]
            self.assertEqual(alphas, sorted(alphas))
            self.assertAlmostEqual(alphas[-1], 255 * scale[-1][2], delta=0.5)

    def test_legend_colours_at_the_stops(self):
        for snow, scale in ((False, bf.RAIN), (True, bf.SNOW)):
            for mm, colour, _ in scale:
                np.testing.assert_allclose(self.one(mm, snow)[:3], colour, atol=0.5)

    def test_snow_and_rain_differ(self):
        self.assertFalse(np.allclose(self.one(1.0)[:3], self.one(1.0, True)[:3]))


class ContractTests(unittest.TestCase):
    """What the installed apps hard-code: changing any of this needs an app release (or breaks the old apps)."""

    def test_legend_hues_are_the_ones_in_the_apps(self):
        # RainMapView.swift (rainColors, snowColors) and the Android RainMapDialog.kt legend
        self.assertEqual([s[1] for s in bf.RAIN], [(130, 185, 255), (80, 145, 245), (60, 90, 225), (130, 75, 215),
                                                    (200, 70, 190), (245, 195, 45)])
        self.assertEqual([s[1] for s in bf.SNOW], [(150, 230, 215), (60, 200, 180), (20, 150, 140), (10, 100, 105)])
        self.assertEqual([s[0] for s in bf.RAIN], [0.1, 0.5, 2.0, 5.0, 10.0, 20.0])
        self.assertEqual([s[0] for s in bf.SNOW], [0.1, 0.5, 2.0, 5.0])

    def test_bounds_are_the_coverage_the_apps_check(self):
        self.assertEqual(bf.BOUNDS, {"west": 25.0, "south": 35.0, "east": 45.5, "north": 43.0})
        self.assertEqual(bf.SCHEMA, 1)

    def test_frames_stay_below_what_the_apps_accept(self):
        self.assertLess(bf.LARGEST_FRAME, 600_000)


class QuantiseTests(unittest.TestCase):
    def test_levels_and_invisible_pixels(self):
        rng = np.random.default_rng(0)
        rgba = rng.uniform(0, 255, (40, 50, 4))
        rgba[:5, :, 3] = 0.4  # rounds to nothing
        for step in bf.QUANTISE:
            out = bf.quantise(rgba, step)
            self.assertEqual(out.dtype, np.uint8)
            visible = out[out[..., 3] > 0]
            self.assertTrue(((visible % step == 0) | (visible == 255)).all())
            self.assertTrue((out[out[..., 3] == 0][:, :3] == 0).all())
            self.assertLessEqual(np.abs(out.astype(float) - rgba)[out[..., 3] > 0].max(), step / 2)  # rounds, not floors


class EncodeTests(unittest.TestCase):
    def picture(self):
        rng = np.random.default_rng(2)
        water = np.clip(rng.gamma(0.5, 1.5, (386, 768)), 0, 30)
        return bf.paint(water, water < 0.3)

    def test_png_round_trip(self):
        rgba = bf.quantise(self.picture(), 2)
        np.testing.assert_array_equal(decode(bf.png(rgba)), rgba)

    def test_the_finest_step_that_fits_is_used(self):
        rgba = self.picture()
        fine, coarse = len(bf.png(bf.quantise(rgba, 2))), len(bf.png(bf.quantise(rgba, 4)))
        self.assertGreater(fine, coarse)
        old = bf.LARGEST_FRAME
        try:
            bf.LARGEST_FRAME = fine
            np.testing.assert_array_equal(decode(bf.encode(rgba)), bf.quantise(rgba, 2))
            bf.LARGEST_FRAME = fine - 1
            np.testing.assert_array_equal(decode(bf.encode(rgba)), bf.quantise(rgba, 4))
        finally:
            bf.LARGEST_FRAME = old

    def test_a_frame_that_never_fits_stops_the_build(self):
        old = bf.LARGEST_FRAME
        try:
            bf.LARGEST_FRAME = 100
            with self.assertRaises(SystemExit):
                bf.encode(self.picture())
        finally:
            bf.LARGEST_FRAME = old


class BuildTests(unittest.TestCase):
    """The whole build on made-up model data: what the installed apps check, and that each hour shows its own water."""

    def test_manifest_frames_hours_and_snow(self):
        lat, lon = cells()
        area = np.exp(-(((lon - 35) / 3) ** 2 + ((lat - 39) / 1.5) ** 2))  # one rain area
        west = lon < 35  # snow falls here, in the first three hours only

        def fake_read(path):
            name = os.path.basename(path)[:-len(".grib2")]
            if name == "CLAT":
                return lat
            if name == "CLON":
                return lon
            step = int(re.search(r"PT(\d+)H", name).group(1))
            if name.startswith("TOT_PREC"):
                return area * step ** 2  # accumulated since the run: hour s brings (2s - 1) * area mm
            return np.where(west, 0.3 * area * min(step, 3) ** 2, 0.0)  # SNOW_GSP and SNOW_CON: 0.6 of the water together

        run = dt.datetime(2026, 12, 10, 15, tzinfo=dt.timezone.utc)
        steps = (3, 4, 5, 6)  # the run is 2 h 10 min old: the running hour is the third
        real, bf.read = bf.read, fake_read
        try:
            with tempfile.TemporaryDirectory() as out:
                bf.build("unused", run, run + dt.timedelta(hours=2, minutes=10), 6, out)
                with open(os.path.join(out, "v1", "manifest.json"), encoding="utf-8") as handle:
                    manifest = json.load(handle)
                self.assertEqual(manifest["schema"], 1)
                self.assertEqual(manifest["bounds"], bf.BOUNDS)
                self.assertLessEqual(len(manifest["frames"]), 72)
                self.assertEqual([f["start"] for f in manifest["frames"]],
                                 [f"2026-12-10T{hour}:00:00Z" for hour in (17, 18, 19, 20)])
                self.assertEqual([f["path"] for f in manifest["frames"]],
                                 [f"v1/frames/2026121015_{step:02d}.png" for step in steps])
                grid = bf.Grid(lat, lon)
                water = grid.sample(area)
                for frame, step in zip(manifest["frames"], steps):
                    self.assertRegex(frame["path"], r"^v1/frames/[A-Za-z0-9_-]+\.png$")
                    with open(os.path.join(out, frame["path"]), "rb") as handle:
                        data = handle.read()
                    self.assertLess(len(data), 600_000)
                    picture = decode(data)
                    self.assertEqual(picture.shape, (386, 768, 4))
                    self.assertEqual(int(picture[0, 0, 3]), 0)  # dry corner stays transparent
                    for longitude, in_the_west in ((33, True), (37, False)):
                        row, column = divmod(int(np.argmin((grid.lon - longitude) ** 2 + (grid.lat - 39) ** 2)), grid.width)
                        hourly = (2 * step - 1) * water[row, column]  # this hour only, not the total since the run
                        expected = bf.paint(np.array([[hourly]]), np.array([[in_the_west and step <= 3]]))[0, 0]
                        np.testing.assert_allclose(picture[row, column], expected, atol=3, err_msg=f"hour {step}, {longitude}E")
        finally:
            bf.read = real

if __name__ == "__main__":
    unittest.main()
