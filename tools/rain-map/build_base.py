"""The parts of the rain map that never change: the relief and the shore line. Both apps carry them.

    python tools/rain-map/build_base.py --out <directory>

Run by hand on GitHub (.github/workflows/rain-map-base.yml); the result is committed to both apps:
- `relief/<z>/<x>/<y>.webp`: Web Mercator tiles of 512 pixels, black shade that is clear where the land lies flat or faces
  the light, and over the sea. Made from NOAA's ETOPO 2022 (public domain).
- `coast.json`: `{"lines": [[...], ...]}`, each line in whole thousandths of a degree: the first point (longitude, latitude),
  then the steps from point to point (`RainMapLines` in both apps). From the land polygons of OpenStreetMap
  (© OpenStreetMap contributors, ODbL).
"""
import argparse
import json
import math
import os
import urllib.request
import zipfile

import numpy as np

# A good way beyond the rain (25-45.5 E, 35-43 N); the relief fades out over the last FADE degrees.
WEST, SOUTH, EAST, NORTH = 22.0, 33.0, 48.5, 45.0
FADE = 0.8
ZOOMS = (5, 6, 7)
TILE = 512
RADIUS = 6378137.0
WORLD = 2 * math.pi * RADIUS

ELEVATION = ("https://www.ngdc.noaa.gov/mgg/global/relief/ETOPO2022/data/15s/15s_surface_elev_gtif/"
             "ETOPO_2022_v1_15s_{}_surface.tif")
ELEVATION_TILES = ("N45E015", "N45E030", "N45E045")  # north-west corners; 15 by 15 degrees
LAND = "https://osmdata.openstreetmap.de/download/simplified-land-polygons-complete-3857.zip"

LIGHT_FROM = 315.0  # north-west, as on printed maps
LIGHT_HEIGHT = 45.0
STEEPER = {5: 9.0, 6: 7.0, 7: 5.5}  # the relief is drawn this much steeper: the far view has averaged the slopes away
DARKEST = 0.5
QUALITY = 60

STRAY = 120.0  # metres a simplified shore line may stray (in the middle of the map)
SMALLEST_ISLAND = 2.5e6  # square metres


def x_of(lon):
    return math.radians(lon) * RADIUS


def y_of(lat):
    return math.log(math.tan(math.pi / 4 + math.radians(lat) / 2)) * RADIUS


def degrees(x, y):
    return np.degrees(x / RADIUS), np.degrees(2 * np.arctan(np.exp(y / RADIUS)) - np.pi / 2)


def tiles(zoom):
    """Column and row ranges of the tiles that cover the area."""
    size = WORLD / 2 ** zoom
    columns = range(int((x_of(WEST) + WORLD / 2) // size), int(math.ceil((x_of(EAST) + WORLD / 2) / size)))
    rows = range(int((WORLD / 2 - y_of(NORTH)) // size), int(math.ceil((WORLD / 2 - y_of(SOUTH)) / size)))
    return columns, rows


def grid(zoom):
    """Left and top edge in metres, metres per pixel, height and width of the picture of all the tiles of a zoom."""
    size = WORLD / 2 ** zoom
    columns, rows = tiles(zoom)
    return columns[0] * size - WORLD / 2, WORLD / 2 - rows[0] * size, size / TILE, len(rows) * TILE, len(columns) * TILE


def shade(height, metres, zoom):
    """0 where the ground is flat or faces the light, up to DARKEST on the steepest slopes away from it.

    `height`: metres above the sea, north up. `metres`: the real width of a pixel in each row."""
    steep = STEEPER[zoom] / metres[:, None]
    east = np.gradient(height, axis=1) * steep
    north = -np.gradient(height, axis=0) * steep
    azimuth, altitude = math.radians(LIGHT_FROM), math.radians(LIGHT_HEIGHT)
    towards = east * math.sin(azimuth) + north * math.cos(azimuth)  # how fast the ground rises towards the light
    flat = math.sin(altitude)
    light = (flat - towards * math.cos(altitude)) / np.sqrt(1 + east ** 2 + north ** 2)
    return np.clip((flat - np.clip(light, 0, None)) / flat, 0, 1) * DARKEST


def edge(lon, lat):
    """1 inside, falling to 0 at the rim of the area."""
    inside = np.minimum(np.minimum(lon - WEST, EAST - lon)[None, :], np.minimum(lat - SOUTH, NORTH - lat)[:, None])
    return np.clip(inside / FADE, 0, 1)


def write_tiles(alpha, zoom, out):
    """Tiles with nothing on them are left out. Returns the bytes written."""
    from PIL import Image

    columns, rows = tiles(zoom)
    total = 0
    for j, row in enumerate(rows):
        for i, column in enumerate(columns):
            part = np.rint(alpha[j * TILE:(j + 1) * TILE, i * TILE:(i + 1) * TILE] * 255).astype(np.uint8)
            if part.max() < 3:
                continue
            picture = np.zeros((TILE, TILE, 4), np.uint8)
            picture[..., 3] = part
            path = os.path.join(out, "relief", str(zoom), str(column), f"{row}.webp")
            os.makedirs(os.path.dirname(path), exist_ok=True)
            Image.fromarray(picture).save(path, quality=QUALITY, alpha_quality=QUALITY, method=6)
            total += os.path.getsize(path)
    return total


def shores(polygons):
    """The outlines of the land inside the area, without the straight cuts along its rim, as simplified lines."""
    from shapely import clip_by_rect
    from shapely.geometry import LineString, MultiLineString, box
    from shapely.ops import linemerge

    area = (x_of(WEST), y_of(SOUTH), x_of(EAST), y_of(NORTH))
    rim = box(*area).exterior
    inside = box(*area).buffer(-1)
    found = []
    for polygon in polygons:
        cut = clip_by_rect(polygon, *area)
        if cut.is_empty or cut.area < SMALLEST_ISLAND:
            continue
        for part in getattr(cut, "geoms", [cut]):
            if part.geom_type != "Polygon" or part.area < SMALLEST_ISLAND:
                continue
            for ring in [part.exterior, *part.interiors]:
                line = LineString(ring.coords)
                if line.distance(rim) < 1:
                    line = line.intersection(inside)
                    if isinstance(line, MultiLineString):
                        line = linemerge(line)
                found += [l for l in getattr(line, "geoms", [line]) if l.geom_type == "LineString" and l.length > 2 * STRAY]
    return [line.simplify(STRAY / math.cos(math.radians(39))) for line in found]


def coded(line):
    """Whole thousandths of a degree: the first point, then the steps."""
    lon, lat = degrees(*np.array(line.coords).T)
    points = np.column_stack([np.rint(lon * 1000), np.rint(lat * 1000)]).astype(int)
    points = points[np.append(True, (points[1:] != points[:-1]).any(axis=1))]
    return np.vstack([points[:1], np.diff(points, axis=0)]).ravel().tolist() if len(points) > 1 else None


def fetch(url, path):
    request = urllib.request.Request(url, headers={"User-Agent": "map-base-builder/1.0"})
    with urllib.request.urlopen(request, timeout=300) as answer, open(path, "wb") as handle:
        while block := answer.read(1 << 20):
            handle.write(block)
    print(f"{url.rsplit('/', 1)[1]}: {os.path.getsize(path) // 1024} KB")
    return path


def main():
    import rasterio
    import shapefile
    from rasterio.enums import Resampling
    from rasterio.features import rasterize
    from rasterio.merge import merge
    from rasterio.transform import from_origin
    from rasterio.warp import reproject
    from shapely.geometry import box, shape

    parser = argparse.ArgumentParser()
    parser.add_argument("--out", required=True)
    parser.add_argument("--downloads", required=True)
    options = parser.parse_args()
    os.makedirs(options.downloads, exist_ok=True)
    os.makedirs(options.out, exist_ok=True)

    sources = [rasterio.open(fetch(ELEVATION.format(name), os.path.join(options.downloads, f"{name}.tif"))) for name in ELEVATION_TILES]
    margin = 0.5
    heights, transform = merge(sources, bounds=(WEST - margin, SOUTH - margin, EAST + margin, NORTH))
    print("heights", heights.shape, float(heights.min()), float(heights.max()))

    with zipfile.ZipFile(fetch(LAND, os.path.join(options.downloads, "land.zip"))) as archive:
        archive.extractall(os.path.join(options.downloads, "land"))
    path = next(os.path.join(folder, name) for folder, _, names in os.walk(os.path.join(options.downloads, "land"))
                for name in names if name.endswith(".shp"))
    area = box(x_of(WEST), y_of(SOUTH), x_of(EAST), y_of(NORTH))
    with shapefile.Reader(path) as reader:
        land = [polygon if polygon.is_valid else polygon.buffer(0) for polygon in
                (shape(record.__geo_interface__) for record in reader.iterShapes() if box(*record.bbox).intersects(area))]
    print(f"{len(land)} land polygons")

    for zoom in ZOOMS:
        left, top, pixel, rows, columns = grid(zoom)
        target = from_origin(left, top, pixel, pixel)
        height = np.zeros((rows, columns), np.float32)
        reproject(heights[0].astype(np.float32), height, src_transform=transform, src_crs="EPSG:4326", dst_transform=target,
                  dst_crs="EPSG:3857", resampling=Resampling.average if zoom < 7 else Resampling.bilinear)
        lon, _ = degrees(left + (np.arange(columns) + 0.5) * pixel, np.zeros(columns))
        _, lat = degrees(np.zeros(rows), top - (np.arange(rows) + 0.5) * pixel)
        ground = rasterize(land, out_shape=(rows, columns), transform=target, dtype=np.uint8)
        alpha = shade(np.maximum(height, 0), pixel * np.cos(np.radians(lat)), zoom) * ground * edge(lon, lat)
        print(f"zoom {zoom}: {columns}x{rows}, {write_tiles(alpha, zoom, options.out) // 1024} KB")

    lines = sorted(filter(None, map(coded, shores(land))), key=len, reverse=True)
    with open(os.path.join(options.out, "coast.json"), "w", encoding="ascii") as handle:
        json.dump({"lines": lines}, handle, separators=(",", ":"))
    print(f"coast: {len(lines)} lines, {sum(map(len, lines)) // 2} points, "
          f"{os.path.getsize(os.path.join(options.out, 'coast.json')) // 1024} KB")


if __name__ == "__main__":
    main()
