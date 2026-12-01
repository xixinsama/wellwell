"""Verify the foreground dashed-line patterns from real rendered frames.

Takes three captures of the same frozen frame (sheet hidden / sand shown / water
shown) and diffs each sheet against the hidden one, so every counted pixel is the
curtain itself. Then reports:

  * the column period (which x are solid lines, and the gap between them),
  * the vertical run lengths down a line (the dash on/off lengths),
  * the fall direction check between two frames.
"""

import sys
from pathlib import Path

import numpy as np
from PIL import Image

USER = Path(r"C:/Users/Xixin_Sama/AppData/Roaming/Godot/app_userdata/wellwell")


def load(name: str) -> np.ndarray:
    return np.asarray(Image.open(USER / name).convert("RGB")).astype(np.int16)


def mask_diff(base: np.ndarray, with_sheet: np.ndarray, rect, threshold=10) -> np.ndarray:
    x0, y0, x1, y1 = rect
    delta = np.abs(with_sheet[y0:y1, x0:x1] - base[y0:y1, x0:x1]).max(axis=2)
    return delta > threshold


def column_profile(mask: np.ndarray) -> tuple[list[int], int]:
    """Which local columns hold the curtain, and the smallest gap between them."""
    counts = mask.sum(axis=0)
    solid = [i for i, c in enumerate(counts) if c > mask.shape[0] * 0.25]
    gaps = []
    for a, b in zip(solid, solid[1:]):
        gaps.append(b - a)
    period = max(set(gaps), key=gaps.count) if gaps else 0
    return solid, period


def run_lengths(column: np.ndarray) -> list[int]:
    runs = []
    current = int(column[0])
    length = 1
    for value in column[1:]:
        value = int(value)
        if value == current:
            length += 1
        else:
            runs.append((current, length))
            current = value
            length = 1
    runs.append((current, length))
    # Drop the leading/trailing partial runs.
    return [length for flag, length in runs[1:-1]]


def report(name: str, rect, solid_expected: int, dash_expected: int) -> None:
    base = load("fg_off.png")
    sheet = load(f"fg_{name}.png")
    mask = mask_diff(base, sheet, rect)
    x0, y0, x1, y1 = rect
    print(f"\n== {name} == rect=({x0},{y0})-({x1},{y1})")
    print(f"   curtain pixels: {int(mask.sum())} / {mask.size}")
    solid, period = column_profile(mask)
    print(f"   solid columns (local x): {solid[:12]}{'...' if len(solid) > 12 else ''}")
    print(f"   count={len(solid)}  period={period}  (expected {solid_expected})")
    # Pick the densest solid column and read its runs.
    counts = mask.sum(axis=0)
    best = int(np.argmax(counts))
    col = mask[:, best]
    runs = run_lengths(col)
    print(f"   column {best} runs: {runs[:10]}")
    if runs:
        on = [r for r in runs if r > 0]
        print(f"   median run={int(np.median(on))}  (expected ~{dash_expected})")
    # Horizontal gap: distance between the ends of two neighbouring lines.
    row = mask[mask.shape[0] // 2]
    print("   middle row: " + "".join("#" if v else "." for v in row[:60]))


def main() -> int:
    # Room pixel + 1: the game SubViewport is 322x182 for a 320x184 room.
    sand_rect = (40 + 1, 112 + 1, 88 + 1, 164 + 1)
    water_rect = (96 + 1, 92 + 1, 126 + 1, 164 + 1)
    report("sand", sand_rect, 2, 2)
    report("water", water_rect, 6, 16)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
