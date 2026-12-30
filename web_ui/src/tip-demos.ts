/** The short drawings of what a click does, and how one moment of them is drawn (used by tips.ts). */

type Color = "a" | "b" | "g" | "p" | "s";
/** Time (0 to 1), x, y, width, height, opacity, colour. */
type Moment = readonly [number, number, number, number, number, number, Color];
type Shape = readonly [string, readonly Moment[]];
type Table = Readonly<Record<string, readonly Shape[]>>;

export const WIDTH = 144;
export const HEIGHT = 52;

/*
 * A mark is lines in a unit box: x, y, x, y ... A shape is its kind and its
 * moments; between two moments it moves, before the first and after the last it
 * stands. The same table is in design_system/lib/src/app_demo_table.dart (a
 * test compares them).
 */
/* eslint-disable perfectionist/sort-objects */
const TABLE: { marks: Readonly<Record<string, readonly (readonly number[])[]>>; samples: Table } =
/* table */
{
  "marks": {
    "plus": [
      [0.5, 0, 0.5, 1],
      [0, 0.5, 1, 0.5]
    ],
    "cross": [
      [0, 0, 1, 1],
      [1, 0, 0, 1]
    ],
    "check": [
      [0, 0.55, 0.35, 0.9, 1, 0.1]
    ],
    "slash": [
      [0, 0, 1, 1]
    ],
    "undo": [
      [0.3, 0, 0, 0.3, 0.3, 0.6],
      [0, 0.3, 0.6, 0.3, 0.9, 0.45, 1, 0.7, 0.85, 1, 0.3, 1]
    ],
    "redo": [
      [0.7, 0, 1, 0.3, 0.7, 0.6],
      [1, 0.3, 0.4, 0.3, 0.1, 0.45, 0, 0.7, 0.15, 1, 0.7, 1]
    ],
    "down": [
      [0.5, 0, 0.5, 1],
      [0, 0.55, 0.5, 1, 1, 0.55]
    ],
    "up": [
      [0.5, 1, 0.5, 0],
      [0, 0.45, 0.5, 0, 1, 0.45]
    ],
    "right": [
      [0, 0.5, 1, 0.5],
      [0.55, 0, 1, 0.5, 0.55, 1]
    ],
    "tray": [
      [0, 0, 0, 1, 1, 1, 1, 0]
    ],
    "play": [
      [0.1, 0, 1, 0.5, 0.1, 1, 0.1, 0]
    ],
    "letter": [
      [0, 0, 1, 0, 1, 1, 0, 1, 0, 0],
      [0, 0, 0.5, 0.6, 1, 0]
    ],
    "loupe": [
      [0.35, 0, 0.6, 0.1, 0.7, 0.35, 0.6, 0.6, 0.35, 0.7, 0.1, 0.6, 0, 0.35, 0.1, 0.1, 0.35, 0],
      [0.6, 0.6, 1, 1]
    ],
    "eye": [
      [0, 0.5, 0.2, 0.2, 0.5, 0.05, 0.8, 0.2, 1, 0.5, 0.8, 0.8, 0.5, 0.95, 0.2, 0.8, 0, 0.5],
      [0.38, 0.5, 0.5, 0.32, 0.62, 0.5, 0.5, 0.68, 0.38, 0.5]
    ],
    "arch": [
      [0, 1, 0, 0.4, 0.15, 0.1, 0.5, 0, 0.85, 0.1, 1, 0.4, 1, 1]
    ]
  },
  "samples": {
    "add": [
      ["bar", [[0, 8, 9, 96, 8, 1, "p"]]],
      ["bar", [[0, 8, 22, 72, 8, 1, "p"]]],
      ["bar", [[0.25, 8, 35, 0, 8, 1, "g"], [0.6, 8, 35, 84, 8, 1, "g"]]],
      ["plus", [[0.1, 122, 32, 14, 14, 0, "g"], [0.25, 122, 32, 14, 14, 1, "g"]]]
    ],
    "remove": [
      ["bar", [[0, 8, 9, 96, 8, 1, "p"]]],
      ["bar", [[0.2, 8, 22, 84, 8, 1, "p"], [0.35, 8, 22, 84, 8, 1, "b"], [0.6, 8, 22, 0, 8, 1, "b"]]],
      ["bar", [[0.6, 8, 35, 60, 8, 1, "p"], [0.75, 8, 22, 60, 8, 1, "p"]]],
      ["cross", [[0.2, 122, 19, 14, 14, 0, "b"], [0.35, 122, 19, 14, 14, 1, "b"], [0.6, 122, 19, 14, 14, 1, "b"], [0.75, 122, 19, 14, 14, 0, "b"]]]
    ],
    "edit": [
      ["bar", [[0, 8, 9, 96, 8, 1, "p"]]],
      ["bar", [[0, 8, 22, 40, 8, 1, "p"]]],
      ["bar", [[0.2, 52, 22, 48, 8, 1, "a"], [0.4, 52, 22, 0, 8, 1, "a"]]],
      ["bar", [[0.4, 52, 22, 0, 8, 1, "g"], [0.7, 52, 22, 64, 8, 1, "g"]]],
      ["bar", [[0.2, 103, 19, 2, 14, 1, "a"], [0.4, 55, 19, 2, 14, 1, "a"], [0.7, 119, 19, 2, 14, 1, "a"]]],
      ["bar", [[0, 8, 35, 72, 8, 1, "p"]]]
    ],
    "copy": [
      ["bar", [[0, 8, 9, 96, 8, 1, "p"]]],
      ["bar", [[0, 8, 22, 84, 8, 1, "a"]]],
      ["bar", [[0.25, 8, 22, 84, 8, 1, "a"], [0.6, 8, 35, 84, 8, 1, "g"]]]
    ],
    "undo": [
      ["bar", [[0, 8, 9, 96, 8, 1, "p"]]],
      ["bar", [[0.3, 8, 22, 0, 8, 1, "a"], [0.6, 8, 22, 84, 8, 1, "a"]]],
      ["bar", [[0.15, 8, 22, 60, 8, 1, "p"], [0.3, 8, 35, 60, 8, 1, "p"]]],
      ["undo", [[0.1, 118, 18, 18, 16, 0, "a"], [0.25, 118, 18, 18, 16, 1, "a"]]]
    ],
    "redo": [
      ["bar", [[0, 8, 9, 96, 8, 1, "p"]]],
      ["bar", [[0.3, 8, 22, 0, 8, 1, "a"], [0.6, 8, 22, 84, 8, 1, "a"]]],
      ["bar", [[0.15, 8, 22, 60, 8, 1, "p"], [0.3, 8, 35, 60, 8, 1, "p"]]],
      ["redo", [[0.1, 118, 18, 18, 16, 0, "a"], [0.25, 118, 18, 18, 16, 1, "a"]]]
    ],
    "sort": [
      ["bar", [[0.25, 8, 9, 40, 8, 1, "p"], [0.65, 8, 35, 40, 8, 1, "p"]]],
      ["bar", [[0.25, 8, 22, 112, 8, 1, "a"], [0.65, 8, 9, 112, 8, 1, "a"]]],
      ["bar", [[0.25, 8, 35, 76, 8, 1, "p"], [0.65, 8, 22, 76, 8, 1, "p"]]]
    ],
    "drag": [
      ["bar", [[0.35, 8, 9, 96, 8, 1, "p"], [0.55, 8, 22, 96, 8, 1, "p"]]],
      ["bar", [[0.45, 8, 22, 60, 8, 1, "p"], [0.65, 8, 35, 60, 8, 1, "p"]]],
      ["bar", [[0.15, 8, 35, 84, 8, 1, "a"], [0.3, 16, 35, 84, 8, 1, "a"], [0.6, 16, 9, 84, 8, 1, "a"], [0.7, 8, 9, 84, 8, 1, "a"]]]
    ],
    "filter": [
      ["bar", [[0.25, 8, 9, 96, 8, 1, "p"], [0.5, 8, 9, 96, 8, 0.2, "p"]]],
      ["bar", [[0.25, 8, 22, 84, 8, 1, "p"], [0.5, 8, 22, 84, 8, 1, "a"]]],
      ["bar", [[0.25, 8, 35, 60, 8, 1, "p"], [0.5, 8, 35, 60, 8, 0.2, "p"]]]
    ],
    "search": [
      ["bar", [[0, 8, 9, 96, 8, 1, "p"]]],
      ["bar", [[0.45, 8, 22, 84, 8, 1, "p"], [0.6, 8, 22, 84, 8, 1, "a"]]],
      ["bar", [[0, 8, 35, 60, 8, 1, "p"]]],
      ["loupe", [[0.05, 112, 2, 20, 20, 1, "a"], [0.45, 96, 17, 20, 20, 1, "a"]]]
    ],
    "sync": [
      ["box", [[0, 8, 5, 52, 42, 1, "p"]]],
      ["box", [[0, 84, 5, 52, 42, 1, "p"]]],
      ["bar", [[0, 16, 14, 36, 8, 1, "a"]]],
      ["bar", [[0.15, 16, 14, 36, 8, 1, "a"], [0.45, 92, 14, 36, 8, 1, "a"]]],
      ["bar", [[0, 92, 30, 36, 8, 1, "g"]]],
      ["bar", [[0.35, 92, 30, 36, 8, 1, "g"], [0.65, 16, 30, 36, 8, 1, "g"]]]
    ],
    "send": [
      ["letter", [[0.2, 12, 12, 44, 28, 1, "a"], [0.6, 104, 12, 44, 28, 0, "a"]]],
      ["check", [[0.55, 62, 16, 20, 20, 0, "g"], [0.7, 62, 16, 20, 20, 1, "g"]]]
    ],
    "download": [
      ["tray", [[0, 44, 30, 56, 16, 1, "p"]]],
      ["down", [[0.05, 64, 2, 16, 18, 0, "a"], [0.2, 64, 2, 16, 18, 1, "a"], [0.6, 64, 20, 16, 18, 1, "a"]]]
    ],
    "upload": [
      ["tray", [[0, 44, 30, 56, 16, 1, "p"]]],
      ["up", [[0.1, 64, 20, 16, 18, 1, "a"], [0.6, 64, 2, 16, 18, 1, "a"]]]
    ],
    "done": [
      ["box", [[0, 8, 16, 20, 20, 1, "p"]]],
      ["check", [[0.25, 14, 22, 8, 8, 0, "g"], [0.38, 7, 15, 22, 22, 1, "g"], [0.48, 10, 18, 16, 16, 1, "g"]]],
      ["bar", [[0.4, 38, 22, 92, 8, 1, "p"], [0.65, 38, 22, 92, 8, 0.4, "p"]]]
    ],
    "play": [
      ["play", [[0, 10, 16, 20, 20, 1, "a"]]],
      ["bar", [[0, 38, 24, 98, 4, 0.4, "p"]]],
      ["bar", [[0.1, 38, 24, 0, 4, 1, "a"], [0.8, 38, 24, 98, 4, 1, "a"]]],
      ["bar", [[0.1, 34, 21, 10, 10, 1, "a"], [0.8, 130, 21, 10, 10, 1, "a"]]]
    ],
    "hide": [
      ["bar", [[0, 8, 9, 96, 8, 1, "p"]]],
      ["bar", [[0.3, 8, 22, 84, 8, 1, "a"], [0.55, 8, 22, 84, 8, 0, "a"]]],
      ["bar", [[0, 8, 35, 60, 8, 1, "p"]]],
      ["eye", [[0, 114, 18, 22, 16, 1, "p"]]],
      ["slash", [[0.15, 117, 18, 16, 16, 0, "b"], [0.3, 117, 18, 16, 16, 1, "b"]]]
    ],
    "show": [
      ["bar", [[0, 8, 9, 96, 8, 1, "p"]]],
      ["bar", [[0.3, 8, 22, 84, 8, 0, "a"], [0.55, 8, 22, 84, 8, 1, "a"]]],
      ["bar", [[0, 8, 35, 60, 8, 1, "p"]]],
      ["eye", [[0.1, 114, 18, 22, 16, 0.3, "a"], [0.3, 114, 18, 22, 16, 1, "a"]]]
    ],
    "pin": [
      ["bar", [[0.3, 8, 9, 96, 8, 1, "p"], [0.6, 8, 22, 96, 8, 1, "p"]]],
      ["bar", [[0.3, 8, 22, 60, 8, 1, "p"], [0.6, 8, 35, 60, 8, 1, "p"]]],
      ["bar", [[0.2, 8, 35, 84, 8, 1, "p"], [0.3, 8, 35, 84, 8, 1, "a"], [0.65, 8, 9, 84, 8, 1, "a"]]],
      ["bar", [[0.6, 124, 8, 10, 10, 0, "a"], [0.7, 124, 8, 10, 10, 1, "a"]]]
    ],
    "open": [
      ["box", [[0.2, 8, 18, 30, 16, 1, "a"], [0.55, 8, 4, 128, 44, 1, "a"]]],
      ["bar", [[0.5, 18, 12, 0, 8, 0, "p"], [0.7, 18, 12, 96, 8, 1, "p"]]],
      ["bar", [[0.55, 18, 28, 0, 8, 0, "p"], [0.75, 18, 28, 64, 8, 1, "p"]]]
    ],
    "close": [
      ["box", [[0.35, 8, 4, 128, 44, 1, "a"], [0.7, 8, 18, 30, 16, 1, "a"]]],
      ["bar", [[0.2, 18, 12, 96, 8, 1, "p"], [0.4, 18, 12, 0, 8, 0, "p"]]],
      ["bar", [[0.15, 18, 28, 64, 8, 1, "p"], [0.35, 18, 28, 0, 8, 0, "p"]]]
    ],
    "select": [
      ["box", [[0, 8, 6, 12, 12, 1, "p"]]],
      ["check", [[0.15, 10, 8, 8, 8, 0, "g"], [0.27, 9, 7, 10, 10, 1, "g"]]],
      ["bar", [[0.15, 28, 8, 88, 8, 1, "p"], [0.27, 28, 8, 88, 8, 1, "a"]]],
      ["box", [[0, 8, 20, 12, 12, 1, "p"]]],
      ["check", [[0.33, 10, 22, 8, 8, 0, "g"], [0.45, 9, 21, 10, 10, 1, "g"]]],
      ["bar", [[0.33, 28, 22, 64, 8, 1, "p"], [0.45, 28, 22, 64, 8, 1, "a"]]],
      ["box", [[0, 8, 34, 12, 12, 1, "p"]]],
      ["check", [[0.51, 10, 36, 8, 8, 0, "g"], [0.63, 9, 35, 10, 10, 1, "g"]]],
      ["bar", [[0.51, 28, 36, 76, 8, 1, "p"], [0.63, 28, 36, 76, 8, 1, "a"]]]
    ],
    "lock": [
      ["block", [[0, 60, 24, 24, 18, 1, "a"]]],
      ["arch", [[0.25, 64, 4, 16, 20, 1, "a"], [0.45, 64, 10, 16, 16, 1, "a"]]],
      ["check", [[0.45, 96, 18, 16, 16, 0, "g"], [0.6, 96, 18, 16, 16, 1, "g"]]]
    ],
    "unlock": [
      ["block", [[0, 60, 24, 24, 18, 1, "a"]]],
      ["arch", [[0.25, 64, 10, 16, 16, 1, "a"], [0.5, 76, 6, 16, 18, 1, "a"]]]
    ],
    "later": [
      ["box", [[0, 8, 8, 56, 36, 1, "p"]]],
      ["box", [[0, 80, 8, 56, 36, 1, "p"]]],
      ["bar", [[0.2, 16, 22, 40, 8, 1, "a"], [0.6, 88, 22, 40, 8, 1, "a"]]],
      ["right", [[0.1, 66, 20, 12, 12, 0.2, "a"], [0.4, 66, 20, 12, 12, 1, "a"]]]
    ],
    "toggle": [
      ["bar", [[0.3, 50, 15, 44, 22, 1, "p"], [0.55, 50, 15, 44, 22, 1, "g"]]],
      ["bar", [[0.3, 53, 18, 16, 16, 1, "s"], [0.55, 75, 18, 16, 16, 1, "s"]]]
    ],
    "merge": [
      ["bar", [[0.2, 8, 9, 60, 8, 1, "p"], [0.5, 28, 22, 60, 8, 1, "a"]]],
      ["bar", [[0.2, 8, 35, 60, 8, 1, "p"], [0.5, 64, 22, 60, 8, 1, "a"]]]
    ],
    "split": [
      ["bar", [[0.2, 28, 22, 60, 8, 1, "a"], [0.5, 8, 9, 60, 8, 1, "a"]]],
      ["bar", [[0.2, 64, 22, 60, 8, 1, "a"], [0.5, 8, 35, 60, 8, 1, "g"]]]
    ],
    "zoom": [
      ["box", [[0.2, 52, 16, 40, 20, 1, "a"], [0.6, 16, 4, 112, 44, 1, "a"]]],
      ["bar", [[0.2, 60, 23, 24, 6, 1, "p"], [0.6, 32, 19, 80, 14, 1, "p"]]]
    ],
    "timer": [
      ["bar", [[0, 8, 24, 128, 4, 0.4, "p"]]],
      ["bar", [[0.05, 8, 24, 128, 4, 1, "a"], [0.8, 8, 24, 0, 4, 1, "a"]]],
      ["bar", [[0.05, 131, 21, 10, 10, 1, "a"], [0.8, 3, 21, 10, 10, 1, "a"], [0.82, 3, 21, 10, 10, 1, "g"]]]
    ]
  }
}
/* end */;
/* eslint-enable perfectionist/sort-objects */

/** Names a drawing: what a click does. */
export const demoNames: readonly string[] = Object.keys(TABLE.samples);

interface Placed {
  readonly from: Color;
  readonly h: number;
  readonly mix: number;
  readonly opacity: number;
  readonly to: Color;
  readonly w: number;
  readonly x: number;
  readonly y: number;
}

/** Draws the sample `name` as it is at the time `t`, 0 to 1. */
export function drawDemo(
  context: CanvasRenderingContext2D,
  name: string,
  t: number,
  colors: Readonly<Record<Color, string>>,
): void {
  context.clearRect(0, 0, WIDTH, HEIGHT);
  context.lineCap = "round";
  context.lineJoin = "round";
  const shapes = TABLE.samples[name];
  if (shapes === undefined) return;
  for (const [kind, moments] of shapes) {
    const at = placeAt(moments, t);
    if (at === null || at.opacity <= 0 || at.w <= 0) continue;
    const paint = (color: Color, share: number): void => {
      context.globalAlpha = at.opacity * share * (color === "p" ? 0.6 : 1);
      context.fillStyle = colors[color];
      context.strokeStyle = colors[color];
      drawShape(context, kind, at);
    };
    paint(at.from, 1);
    // A second layer makes the colour on the way to the next one.
    if (at.from !== at.to) paint(at.to, at.mix);
  }
  context.globalAlpha = 1;
}

/** Where a shape is at the time `t`. */
export function placeAt(moments: readonly Moment[], t: number): null | Placed {
  const index = moments.findIndex((moment) => moment[0] > t);
  const next = moments.at(index);
  const last = index > 0 ? moments[index - 1] : next;
  if (next === undefined || last === undefined) return null;
  const part = next === last ? 0 : (t - last[0]) / (next[0] - last[0]);
  const mix = part * part * (3 - 2 * part);
  const between = (from: number, to: number): number => from + (to - from) * mix;
  return {
    from: last[6],
    h: between(last[4], next[4]),
    mix,
    opacity: between(last[5], next[5]),
    to: next[6],
    w: between(last[3], next[3]),
    x: between(last[1], next[1]),
    y: between(last[2], next[2]),
  };
}

function drawShape(context: CanvasRenderingContext2D, kind: string, at: Placed): void {
  const { h, w, x, y } = at;
  if (["bar", "block", "box"].includes(kind)) {
    context.beginPath();
    context.roundRect(x, y, w, h, kind === "bar" ? Math.min(w, h) / 2 : 4);
    if (kind === "box") {
      context.lineWidth = 1.5;
      context.stroke();
    } else context.fill();
    return;
  }
  const lines = TABLE.marks[kind];
  if (lines === undefined) return;
  context.lineWidth = 2.4;
  for (const line of lines) {
    context.beginPath();
    for (let index = 0; index + 1 < line.length; index += 2) {
      context.lineTo(x + (line[index] ?? 0) * w, y + (line[index + 1] ?? 0) * h);
    }
    context.stroke();
  }
}
