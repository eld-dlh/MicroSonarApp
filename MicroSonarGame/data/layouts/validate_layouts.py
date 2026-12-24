"""Validate all ASCII JSON dungeon layouts in MicroSonarGame/data/layouts/.

Checks every layout against the same invariants enforced by DungeonVerificationTest.gd:
- Valid JSON & non-empty uniform ASCII grid
- At least 2 non-overlapping rooms
- Exactly one walkable S (entrance) and one walkable E (exit), S != E
- All room centers and E reachable from S
- Shortest routes from S to E and all room centers stay clear of obstacles/decorations
- Closed 8-connected '#' wall border around every walkable floor cell
- At least 2 open non-decorated walkable tiles per room for ResourceSpawner
"""

import json
import os
import sys
from collections import deque

LAYOUTS_DIR = os.path.dirname(os.path.abspath(__file__))
FLOOR_CHARS = {".", "S", "E", "C", "B", "K", "X", ","}
OBSTACLE_CHARS = {"C", "B"}
DECO_CHARS = {"K", "X", ","}


def rect_center(r):
    x, y, w, h = r
    return (x + w // 2, y + h // 2)


def bfs_distances(start, walkable_set):
    dists = {start: 0}
    q = deque([start])
    while q:
        cx, cy = q.popleft()
        nd = dists[(cx, cy)] + 1
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            nb = (cx + dx, cy + dy)
            if nb in walkable_set and nb not in dists:
                dists[nb] = nd
                q.append(nb)
    return dists


def validate_file(path):
    errors = []
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)

    grid = data.get("grid", [])
    if not grid:
        return ["Empty grid"]

    row_len = len(grid[0])
    if any(len(r) != row_len for r in grid):
        errors.append("Grid rows do not all have the same width")

    floor_cells = set()
    wall_cells = set()
    obstacles = set()
    decorations = set()
    entrances = []
    exits = []

    for y, row in enumerate(grid):
        for x, ch in enumerate(row):
            pos = (x, y)
            if ch in FLOOR_CHARS:
                floor_cells.add(pos)
                if ch == "S":
                    entrances.append(pos)
                elif ch == "E":
                    exits.append(pos)
                elif ch in OBSTACLE_CHARS:
                    obstacles.add(pos)
                elif ch in DECO_CHARS:
                    decorations.add(pos)
            elif ch == "#":
                wall_cells.add(pos)
            elif ch != " ":
                errors.append(f"Unexpected character '{ch}' at {pos}")

    if len(entrances) != 1:
        errors.append(f"Expected 1 'S' entrance, found {len(entrances)}")
    if len(exits) != 1:
        errors.append(f"Expected 1 'E' exit, found {len(exits)}")

    rooms = data.get("rooms", [])
    if len(rooms) < 2:
        errors.append(f"Expected >= 2 rooms, got {len(rooms)}")

    for i in range(len(rooms)):
        ax, ay, aw, ah = rooms[i]
        for j in range(i + 1, len(rooms)):
            bx, by, bw, bh = rooms[j]
            if not (ax + aw <= bx or bx + bw <= ax or ay + ah <= by or by + bh <= ay):
                errors.append(f"Rooms {i} and {j} overlap")

    # Check 8-connected wall enclosure around all floor cells
    for fx, fy in floor_cells:
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                nb = (fx + dx, fy + dy)
                if nb not in floor_cells and nb not in wall_cells:
                    errors.append(f"Missing wall border at {nb} adjacent to floor {(fx, fy)}")
                    break

    if len(entrances) == 1 and len(exits) == 1:
        ent = entrances[0]
        ext = exits[0]
        if ent == ext:
            errors.append("Entrance and exit are the same cell")
        walkable = floor_cells - obstacles
        dists = bfs_distances(ent, walkable)
        if ext not in dists:
            errors.append(f"Exit {ext} unreachable from entrance {ent}")
        for idx, r in enumerate(rooms):
            rc = rect_center(r)
            if rc not in dists:
                errors.append(f"Room {idx} center {rc} unreachable from entrance {ent}")

        # Critical route check (mirrors DungeonVerificationTest.gd)
        targets = [ext] + [rect_center(r) for r in rooms]
        for target in targets:
            cur = target
            if cur in obstacles or cur in decorations:
                errors.append(f"Route target {cur} has obstacle/decoration")
            while cur != ent and cur in dists:
                if cur in obstacles or cur in decorations:
                    errors.append(f"Critical route blocked/decorated at {cur}")
                    break
                prev = cur
                for dx, dy in ((-1, 0), (0, -1), (1, 0), (0, 1)):
                    cand = (cur[0] + dx, cur[1] + dy)
                    if cand in dists and dists[cand] == dists[cur] - 1:
                        prev = cand
                        break
                if prev == cur:
                    break
                cur = prev

        # Check ResourceSpawner room capacity
        for idx, (rx, ry, rw, rh) in enumerate(rooms):
            open_cells = [
                (x, y)
                for x in range(rx, rx + rw)
                for y in range(ry, ry + rh)
                if (x, y) in walkable and (x, y) not in decorations and (x, y) not in (ent, ext)
            ]
            if len(open_cells) < 2:
                errors.append(f"Room {idx} has only {len(open_cells)} open tiles for resource spawning")

    return errors


def main():
    files = sorted(
        f for f in os.listdir(LAYOUTS_DIR)
        if f.startswith("layout_") and f.endswith(".json")
    )
    if not files:
        print("No layout_*.json files found.")
        sys.exit(1)

    total_errors = 0
    stats = {}
    room_counts = set()
    sizes = set()
    for fn in files:
        path = os.path.join(LAYOUTS_DIR, fn)
        with open(path, "r", encoding="utf-8") as f:
            meta = json.load(f)
        style = meta.get("style", "UNKNOWN")
        tier = meta.get("size_tier", "unknown")
        stats[style] = stats.get(style, 0) + 1
        room_counts.add(meta.get("room_count", 0))
        sizes.add((tier, meta.get("width"), meta.get("height")))

        errs = validate_file(path)
        if errs:
            total_errors += len(errs)
            print(f"[FAIL] {fn}: {errs}")

    print(f"Validated {len(files)} layouts | Errors: {total_errors}")
    print(f"Counts by style: {stats}")
    print(f"Distinct room counts: {sorted(room_counts)} | Distinct dimensions: {len(sizes)}")
    sys.exit(1 if total_errors > 0 else 0)


if __name__ == "__main__":
    main()
