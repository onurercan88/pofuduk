#!/usr/bin/env python3
"""Builds the precipitation forecast map the app shows (.github/workflows/rain-map.yml).

Downloads the newest complete ICON-EU run from DWD open data (CC BY 4.0) and writes one transparent Web Mercator
PNG per hour over Turkey, plus a manifest (`RainMapManifest` in PofudukCore). Model output, not radar.

    python build_frames.py --out OUT [--published URL] [--force]
    python build_frames.py --out OUT --data DIR --run 2026-12-10T15:00 --last 24      # files already downloaded
"""
import argparse
import datetime as dt
import json
import math
import os
import re
import struct
import sys
import tempfile
import time
import urllib.request
import zlib

import eccodes
import numpy as np
from scipy.spatial import Delaunay

SOURCE = "https://opendata.dwd.de/weather/nwp/v1/m/icon-eu/p"
SCHEMA = 1
BOUNDS = {"west": 25.0, "south": 35.0, "east": 45.5, "north": 43.0}  # RainMap.coverage
WIDTH = 768  # ~2.3 km per pixel for a 6.5 km model grid: more pixels add memory in the apps, not detail
LAST_STEP = 36  # hours after the run: a day ahead, also when the run is half a day old
VARIABLES = ("TOT_PREC", "SNOW_GSP", "SNOW_CON")
ATTRIBUTION = "Veri: Deutscher Wetterdienst (ICON-EU), CC BY 4.0"
# millimetres per hour -> colour and opacity; the legend in RainMapView and the Android legend use the same colours
# (a new hue needs an app release), the opacity is free to change
RAIN = [(0.1, (130, 185, 255), 0.55), (0.5, (80, 145, 245), 0.75), (2.0, (60, 90, 225), 0.86),
        (5.0, (130, 75, 215), 0.90), (10.0, (200, 70, 190), 0.92), (20.0, (245, 195, 45), 0.95)]
SNOW = [(0.1, (150, 230, 215), 0.60), (0.5, (60, 200, 180), 0.80), (2.0, (20, 150, 140), 0.88),
        (5.0, (10, 100, 105), 0.94)]
FLOOR, FADE = 0.15, 0.08  # below FLOOR mm/h nothing is drawn, fully drawn from FLOOR + FADE: drizzle is not a haze
# The installed apps refuse images over 600 000 bytes (RainMap.largestImage): stay well below, drop colour levels if needed.
LARGEST_FRAME = 450_000
QUANTISE = (2, 4, 6, 8, 12)


def fetch(url, attempts=3):
    request = urllib.request.Request(url, headers={"User-Agent": "rain-map-job"})
    for attempt in range(attempts):
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                return response.read()
        except OSError:
            if attempt == attempts - 1:
                raise
            time.sleep(5 * (attempt + 1))


def folder(variable, run):
    return f"{SOURCE}/{variable}/r/{run:%Y-%m-%dT%H:%M}/s/"


def newest_complete_run(last):
    listing = fetch(f"{SOURCE}/TOT_PREC/r/").decode()
    runs = sorted((dt.datetime.strptime(name.replace("%3A", ":"), "%Y-%m-%dT%H:%M").replace(tzinfo=dt.timezone.utc)
                   for name in re.findall(r'href="(\d{4}-\d\d-\d\dT\d\d(?:%3A|:)00)/"', listing)), reverse=True)
    for run in runs:
        try:
            if all(f"PT{last:03d}H00M.grib2" in fetch(folder(v, run), attempts=1).decode() for v in VARIABLES):
                return run
        except OSError:
            continue
    raise SystemExit("no complete run found")


def published_run(url):
    """The run already published, or None."""
    try:
        manifest = json.loads(fetch(url.rstrip("/") + "/v1/manifest.json", attempts=1))
        if manifest.get("schema") != SCHEMA:
            return None
        return dt.datetime.fromisoformat(manifest["run"].replace("Z", "+00:00"))
    except (OSError, ValueError, KeyError):
        return None


def download(run, last, target):
    files = [(f"{v}_PT{step:03d}H00M.grib2", folder(v, run) + f"PT{step:03d}H00M.grib2")
             for v in VARIABLES for step in range(last + 1)]
    files += [(f"{v}.grib2", folder(v, run) + "PT000H00M.grib2") for v in ("CLAT", "CLON")]
    for name, url in files:
        with open(os.path.join(target, name), "wb") as handle:
            handle.write(fetch(url))


def read(path):
    with open(path, "rb") as handle:
        message = eccodes.codes_grib_new_from_file(handle)
        values = eccodes.codes_get_values(message)
        eccodes.codes_release(message)
    return values


def mercator(degrees):
    return np.log(np.tan(np.pi / 4 + np.radians(degrees) / 2))


class Grid:
    """Linear interpolation over the model's triangular cells: every pixel blends the three cell centres around it."""

    def __init__(self, lat, lon, width=WIDTH):
        west, south, east, north = (BOUNDS[k] for k in ("west", "south", "east", "north"))
        top, bottom = float(mercator(north)), float(mercator(south))
        self.width = width
        self.height = round(width * (top - bottom) / math.radians(east - west))
        columns = west + (np.arange(width) + 0.5) / width * (east - west)
        rows = np.degrees(2 * np.arctan(np.exp(top - (np.arange(self.height) + 0.5) / self.height * (top - bottom))) - np.pi / 2)
        self.lon, self.lat = (a.ravel() for a in np.meshgrid(columns, rows))

        margin = 0.3  # cells just outside the map still shape its edge
        cells = np.nonzero((lon > west - margin) & (lon < east + margin) & (lat > south - margin) & (lat < north + margin))[0]
        if cells.size < 10_000:
            raise SystemExit(f"only {cells.size} model cells over the map")
        shrink = math.cos(math.radians((south + north) / 2))  # a degree of longitude is shorter than one of latitude
        triangles = Delaunay(np.column_stack([lon[cells] * shrink, lat[cells]]))
        points = np.column_stack([self.lon * shrink, self.lat])
        found = triangles.find_simplex(points)
        if (found < 0).any():  # a hole in the map would be published as "dry"
            raise SystemExit(f"{int((found < 0).sum())} pixels lie outside the model cells")
        transform = triangles.transform[found]
        weights = np.einsum("nij,nj->ni", transform[:, :2], points - transform[:, 2])
        weights = np.column_stack([weights, 1 - weights.sum(axis=1)])
        if not np.all(np.isfinite(weights)):
            raise SystemExit("the model cells do not form a usable mesh")
        self.sources = cells[triangles.simplices[found]]
        self.weights = weights.astype(np.float32)

    def sample(self, field):
        return (field[self.sources] * self.weights).sum(axis=1).reshape(self.height, self.width)


def paint(water, snowing):
    """Colour and opacity of one hour (floats, 0-255): rain colours, snow colours where most of it falls as snow."""
    colour = np.zeros(water.shape + (3,))
    alpha = np.zeros(water.shape)
    for mask, scale in ((~snowing, RAIN), (snowing, SNOW)):
        stops = np.log([s[0] for s in scale])
        value = np.log(np.clip(water, scale[0][0], scale[-1][0]))
        colour[mask] = np.stack([np.interp(value, stops, [s[1][c] for s in scale]) for c in range(3)], axis=-1)[mask]
        alpha[mask] = np.interp(value, stops, [s[2] for s in scale])[mask]
    alpha *= np.clip((water - FLOOR) / FADE, 0, 1)  # fades in; the map stays readable underneath
    return np.concatenate([colour, alpha[..., None] * 255], axis=-1)


def quantise(rgba, step):
    """Fewer levels per channel: a smaller file with little visible change."""
    levels = np.minimum((rgba.astype(np.int16) + step // 2) // step * step, 255).astype(np.uint8)
    levels[levels[..., 3] == 0, :3] = 0  # invisible pixels: their colour would only cost bytes
    return levels


def encode(rgba):
    """The PNG of one hour, with the fewest colour levels dropped that keep it under LARGEST_FRAME."""
    for step in QUANTISE:
        data = png(quantise(rgba, step))
        if len(data) <= LARGEST_FRAME:
            return data
    raise SystemExit(f"a frame is {len(data)} bytes even with colour steps of {QUANTISE[-1]}")


def png(rgba):
    height, width, _ = rgba.shape
    up = rgba.copy()
    up[1:] -= rgba[:-1]  # the "up" filter
    raw = b"".join(b"\x02" + row.tobytes() for row in up)

    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))

    header = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")


def stamp(moment):
    return moment.strftime("%Y-%m-%dT%H:%M:%SZ")


def build(data, run, now, last, out):
    def field(name):
        values = read(os.path.join(data, name + ".grib2"))
        if not np.all(np.isfinite(values)):
            raise SystemExit(f"{name}: not a number in the data")
        return values

    lat, lon = field("CLAT"), field("CLON")
    grid = Grid(lat, lon)
    first = max(1, int((now - run).total_seconds() // 3600) + 1)  # the running hour
    if first > last:
        raise SystemExit("the run no longer reaches the present hour")

    def accumulated(step):
        total = field(f"TOT_PREC_PT{step:03d}H00M")
        snow = field(f"SNOW_GSP_PT{step:03d}H00M") + field(f"SNOW_CON_PT{step:03d}H00M")
        if total.shape != lat.shape or snow.shape != lat.shape or total.max() > 3000:
            raise SystemExit(f"step {step}: unexpected data")
        return total, snow

    os.makedirs(os.path.join(out, "v1", "frames"), exist_ok=True)
    frames = []
    before = accumulated(first - 1)
    for step in range(first, last + 1):
        after = accumulated(step)
        water = np.clip(grid.sample(after[0] - before[0]), 0, None)
        frozen = np.clip(grid.sample(after[1] - before[1]), 0, None)
        before = after
        path = f"v1/frames/{run:%Y%m%d%H}_{step:02d}.png"
        with open(os.path.join(out, path), "wb") as handle:
            handle.write(encode(paint(water, frozen >= 0.5 * water)))
        frames.append({"start": stamp(run + dt.timedelta(hours=step - 1)), "path": path})

    manifest = {"schema": SCHEMA, "run": stamp(run), "publishedAt": stamp(now), "bounds": BOUNDS,
                "attribution": ATTRIBUTION, "frames": frames}
    with open(os.path.join(out, "v1", "manifest.json"), "w", encoding="utf-8") as handle:
        json.dump(manifest, handle, ensure_ascii=False)
    with open(os.path.join(out, "README.md"), "w", encoding="utf-8") as handle:
        handle.write("# Rain map data\n\nGenerated automatically; replaced on every update. Hourly precipitation over "
                     "Turkey from the ICON-EU model, drawn as transparent images. Not radar, not an official forecast "
                     f"or warning.\n\nData basis: Deutscher Wetterdienst, CC BY 4.0 (processed).\n{ATTRIBUTION}\n")
    sizes = [os.path.getsize(os.path.join(out, f["path"])) for f in frames]
    print(f"run {stamp(run)}: {len(frames)} frames {grid.width}x{grid.height}, "
          f"{sum(sizes) // 1024} KB, largest {max(sizes) // 1024} KB")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", required=True)
    parser.add_argument("--published", help="address of the published folder: nothing is built if it has this run")
    parser.add_argument("--force", action="store_true", help="build even if --published already has this run")
    parser.add_argument("--data", help="folder with downloaded GRIB files (skips the download)")
    parser.add_argument("--run", help="run time of --data, UTC, e.g. 2026-12-10T15:00")
    parser.add_argument("--last", type=int, default=LAST_STEP)
    args = parser.parse_args()
    now = dt.datetime.now(dt.timezone.utc)
    if args.data:
        run = dt.datetime.fromisoformat(args.run).replace(tzinfo=dt.timezone.utc)
        return build(args.data, run, now, args.last, args.out)
    run = newest_complete_run(args.last)
    if args.published and not args.force and published_run(args.published) == run:
        print(f"run {stamp(run)} is already published")
        return
    with tempfile.TemporaryDirectory() as data:
        download(run, args.last, data)
        build(data, run, now, args.last, args.out)


if __name__ == "__main__":
    sys.exit(main())
