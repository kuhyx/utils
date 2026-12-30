/** The short drawings of what a click does, and how one moment of them is drawn (used by tips.ts). */
type Color = "a" | "b" | "g" | "p" | "s";
/** Time (0 to 1), x, y, width, height, opacity, colour. */
type Moment = readonly [number, number, number, number, number, number, Color];
export declare const WIDTH = 144;
export declare const HEIGHT = 52;
/** Names a drawing: what a click does. */
export declare const demoNames: readonly string[];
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
export declare function drawDemo(context: CanvasRenderingContext2D, name: string, t: number, colors: Readonly<Record<Color, string>>): void;
/** Where a shape is at the time `t`. */
export declare function placeAt(moments: readonly Moment[], t: number): null | Placed;
export {};
//# sourceMappingURL=tip-demos.d.ts.map