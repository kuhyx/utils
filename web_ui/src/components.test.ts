// @vitest-environment node
import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

const read = (name: string): string => readFileSync(new URL(name, import.meta.url), "utf8");
const css = `${read("components-controls.css")}${read("components-surfaces.css")}`.replaceAll(/\/\*[\s\S]*?\*\//g, "");
const tokens = read("tokens.css");

describe("components.css", () => {
  it.each([
    "btn", "btn-primary", "btn-quiet", "btn-danger", "btn-big", "btn-small", "icon-btn", "fab", "chip",
    "segmented", "tabs", "card", "dialog", "sheet", "actions", "menu", "list-row", "pill",
    "badge", "banner", "toast", "spinner", "field", "top-bar", "bottom-bar", "side-bar",
  ])("styles .%s, which DOCS-components.md promises", (name) => {
    expect(css).toMatch(new RegExp(String.raw`\.${name}\b`));
  });

  it("uses only tokens that tokens.css declares", () => {
    const used = new Set(css.matchAll(/var\((--[\w-]+)/g).map((m) => m[1] ?? ""));
    used.delete("--tone"); // set by .is-info and friends, in this file
    expect([...used].filter((name) => !tokens.includes(`${name}:`))).toEqual([]);
  });

  it("has no colour of its own", () => {
    // The scrim is the ink token with an alpha, which a custom property cannot give.
    expect(css.match(/#[\da-f]{3,8}\b/gi)).toBeNull();
    expect(new Set(css.match(/rgb\([\d ]+/g))).toEqual(new Set(["rgb(33 29 27 "]));
  });

  it("leaves the thumbs of a RangeSlider alone, which are buttons but no 48 px ones", () => {
    expect(read("RangeSlider.astro")).toContain("class={`bare slider-thumb ");
    expect(read("range-slider-element.ts")).toContain('make("button", `bare slider-thumb ');
  });

  it("is what dist holds, which is the copy that a pinned page gets", () => {
    const sources = ["components-controls.css", "components-surfaces.css"].map((name) => read(name)).join("");
    expect(read("../dist/components.css")).toBe(sources);
    expect(read("../dist/tokens.css")).toBe(tokens);
    expect(read("../dist/ui.css")).toBe(`${tokens}${sources}`);
  });

  it("draws the name of a picked file in the shared font", () => {
    expect(css).toMatch(/input:where\(\[type="file"\]\) \{[^}]*font: 400 var\(--text-label\) \/ 1\.5 var\(--font-sans\);/);
  });

  it("gives a card on a dialog or on a card another fill, and leaves the states above it", () => {
    expect(css).toMatch(/:where\(dialog, \.dialog, \.card\) \.card \{\s*background-color: var\(--bg\);/);
    expect(css.indexOf(":where(dialog, .dialog, .card) .card")).toBeGreaterThan(css.indexOf("button.card {"));
  });

  it("casts no shadow", () => {
    expect(new Set(css.match(/box-shadow: [^;]+/g))).toEqual(new Set(["box-shadow: none"]));
  });
});
