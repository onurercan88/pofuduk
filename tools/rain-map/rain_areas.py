"""The areas of rain, sleet and snow the apps draw on the map: contour shapes instead of pictures.

One file for the six-hour periods (`v2/periods.json`, with the totals of four periods in a row) and one for the hours
(`v2/hours.json`). A shape is painted over the one of the level below it, so the shapes of a kind are nested:
"level 2" is everything with at least LEVELS[...][2] millimetres. Read by `RainMapFile` in PofudukCore and on Android.
"""
import datetime as dt
import math

import numpy as np
from contourpy import FillType, contour_generator
from scipy.ndimage import gaussian_filter

SCHEMA = 2
# Millimetres (snow as the water it melts to) at which a deeper colour begins; the apps' legends show these numbers.
HOUR_LEVELS = [0.2, 0.5, 1, 2.5, 5, 10]
PERIOD_LEVELS = [0.2, 1, 2.5, 5, 10, 20]
TOTAL_LEVELS = [0.2, 2.5, 5, 10, 25, 50]
PERIOD = 6  # hours; periods begin at 00, 06, 12 and 18 o'clock in Turkey
TURKEY = dt.timedelta(hours=3)
TOTAL_PERIODS = 4
SLEET = (0.2, 0.8)  # share of snow in the water: less is rain, more is snow
SMOOTH = 1.2  # pixels (about 2.3 km each): rounds the corners of the 6.5 km cells, adds no detail
SMOOTH_SHARE = 2.0
SMALLEST = 9  # square pixels, about one model cell: smaller specks and holes are left out
TOLERANCE = 0.12  # pixels a simplified outline may stray (about 300 m)
SCALE = 1000  # coordinates are whole thousandths of a degree (about 100 m)
LARGEST_FILE = 6_000_000  # the apps refuse files over 8 000 000 bytes


def simplified(ring, tolerance):
    """Douglas-Peucker for a closed ring (first point = last point)."""
    keep = np.zeros(len(ring), dtype=bool)
    far = int(np.argmax(((ring - ring[0]) ** 2).sum(axis=1)))  # a closed ring needs a second fixed point
    keep[[0, far, -1]] = True
    todo = [(0, far), (far, len(ring) - 1)]
    while todo:
        first, last = todo.pop()
        if last - first < 2:
            continue
        way = ring[last] - ring[first]
        away = ring[first + 1:last] - ring[first]
        length = math.hypot(*way)
        distance = np.abs(away[:, 0] * way[1] - away[:, 1] * way[0]) / length if length > 0 else np.hypot(*away.T)
        worst = int(np.argmax(distance))
        if distance[worst] > tolerance:
            middle = first + 1 + worst
            keep[middle] = True
            todo += [(first, middle), (middle, last)]
    return ring[keep]


def area(ring):
    return abs(np.dot(ring[:-1, 0], ring[1:, 1]) - np.dot(ring[1:, 0], ring[:-1, 1])) / 2


def coded(ring, grid):
    """The ring as whole numbers: the first point, then the steps from point to point; the closing point is left out."""
    lon, lat = grid.degrees(ring[:-1, 0], ring[:-1, 1])
    points = np.column_stack([np.rint(lon * SCALE), np.rint(lat * SCALE)]).astype(int)
    points = points[np.append(True, (points[1:] != points[:-1]).any(axis=1))]
    if len(points) < 3:
        return None
    return np.vstack([points[:1], np.diff(points, axis=0)]).ravel().tolist()


def areas(water, frozen, levels, grid):
    """The shapes of one frame, each kind from its lightest to its deepest level."""
    root = gaussian_filter(np.sqrt(np.clip(water, 0, None)), SMOOTH)  # the root keeps small and large amounts apart
    share = gaussian_filter(frozen, SMOOTH_SHARE) / np.maximum(gaussian_filter(water, SMOOTH_SHARE), 0.02)
    kinds = (("rain", SLEET[0] - share), ("sleet", np.minimum(share - SLEET[0], SLEET[1] - share)), ("snow", share - SLEET[1]))
    found = []
    for kind, inside in kinds:
        for level, millimetres in enumerate(levels):
            field = np.minimum(root - math.sqrt(millimetres), inside)
            if field.max() <= 0:
                continue
            shapes = []
            polygons, offsets = contour_generator(z=field, fill_type=FillType.OuterOffset).filled(0, np.inf)
            for points, ends in zip(polygons, offsets):
                rings = [points[a:z] for a, z in zip(ends[:-1], ends[1:])]
                if area(rings[0]) < SMALLEST:
                    continue
                shape = [coded(simplified(ring, TOLERANCE), grid) for ring in rings if area(ring) >= SMALLEST]
                if shape[0] is not None:
                    shapes.append([ring for ring in shape if ring is not None])
            if shapes:
                found.append({"kind": kind, "level": level, "shapes": shapes})
    return found


def periods(run, now, last):
    """(first step, last step) of the six-hour periods from the running one on. A period that began before the run
    begins with the run instead; one that the run does not reach the end of is left out."""
    local = now + TURKEY
    start = local.replace(hour=local.hour // PERIOD * PERIOD, minute=0, second=0, microsecond=0) - TURKEY
    first = round((start - run).total_seconds() / 3600)
    spans = [(max(a, 0), a + PERIOD) for a in range(first, last - PERIOD + 1, PERIOD)]
    return [(a, z) for a, z in spans if z > a]


def totals(spans):
    return [(spans[i][0], spans[i + TOTAL_PERIODS - 1][1]) for i in range(len(spans) - TOTAL_PERIODS + 1)]
