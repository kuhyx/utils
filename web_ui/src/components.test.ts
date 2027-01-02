// @vitest-environment node
import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

const read = (name: string): string => readFileSync(new URL(name, import.meta.url), "utf8");
const sources = ["components-controls.css", "components-content.css", "components-surfaces.css"].map((name) => read(name)).join("");
const css = sources.replaceAll(/\/\*[\s\S]*?\*\//g, "");
const tokens = read("tokens.css");

describe("components.css", () => {
  it.each([
    "btn", "btn-primary", "btn-quiet", "icon-btn", "fab", "chip",
    "segmented", "tabs", "card", "dialog", "sheet", "actions", "menu", "list-row", "pill",
    "badge", "toast", "progress", "field", "page-actions", "panel", "bottom-bar",
    "tap", "photo", "viewer", "well", "mono", "dot", "quote", "tooltip", "empty", "sticky-head",
  ])("styles .%s, which DOCS-components.md promises", (name) => {
    expect(css).toMatch(new RegExp(String.raw`\.${name}\b`));
  });

  // kuhy, 2027-01-02: "after wcag changes I do not want to have MORE components AND variants".
  // A new need is met by a part that is here. A name may only go away from this list.
  it("has no class that was not there", () => {
    const known = new Set([
      "actions", "badge", "bare", "bottom-bar", "btn", "btn-primary", "btn-quiet", "card", "chip", "dialog", "dot",
      "empty", "fab", "field", "has-tone", "icon-btn", "is-danger", "is-hollow", "is-info", "is-on", "is-small",
      "is-success", "is-warning",
      "list-row", "menu", "mono", "page-actions", "panel", "photo", "pill", "progress", "quote", "scrim", "segmented",
      "sheet", "sticky-head", "tabs", "tap", "toast", "tooltip", "viewer", "well",
    ]);
    const now = css.matchAll(/\.([a-z][\w-]*)/g).map(([, name]) => name!).toArray();
    expect(now).toContain("btn-primary");
    expect(now.filter((name) => !known.has(name))).toEqual([]);
  });

  it("has no banner, and no bar in the color of a group", () => {
    expect(css).not.toMatch(/\.(?:banner|bar)\b(?!-)/);
  });

  it("draws an icon alone that is the main action: the fill of the button, the square of the icon", () => {
    const [icon, ...filled] = [".icon-btn {", ".btn-primary {"].map((rule) => css.indexOf(`\n\n${rule}`));
    expect(icon).toBeGreaterThan(0);
    for (const place of filled) expect(place).toBeGreaterThan(icon!);
  });

  it("has one size of button, 32 px to see and 48 px to hit", () => {
    expect(css).not.toMatch(/\.btn-(?:big|small|large|sm|lg)\b/);
    expect(css).toMatch(/\.fab \{[^}]*min-height: 32px;[^}]*font: 500 var\(--text-label\)/);
    expect(css).toMatch(/:where\(button:not\(\.bare\)[^)]*\)::after \{[^}]*inset: min\(0px, \(100% - 48px\) \/ 2\);/);
  });

  it.each(["spinner", "side-bar", "stepper"])("has no .%s any more", (name) => {
    expect(css).not.toMatch(new RegExp(String.raw`\.${name}\b`));
  });

  it("moves a bar without a value, and shows a choice as high as a button", () => {
    expect(css).toMatch(/progress:indeterminate \{[^}]*animation: ui-wait/);
    expect(css).toMatch(/select:where\([^{]*\{[^}]*min-height: 48px;\s*margin-block: -8px;/);
  });

  it.each(["summary", "pre", "kbd", "blockquote", "table"])("styles a bare <%s>", (name) => {
    expect(css).toMatch(new RegExp(String.raw`^${name}(?: \{|,$)`, "m"));
  });

  it("marks a picked, a sorted and a sticky part of a table", () => {
    expect(css).toMatch(/tr:is\(\[aria-selected="true"\], \.is-on\) > :is\(td, th\) \{\s*background-color: var\(--accent\);/);
    expect(css).toMatch(/th\[aria-sort="descending"\] > button::before/);
    expect(css).toMatch(/\.sticky-head > thead > tr > th \{\s*position: sticky;/);
  });

  it("takes the colour of a category as --tone wherever a tone fits", () => {
    expect(css.match(/\.has-tone, \.is-info/g)).toHaveLength(3);
    expect(css.match(/var\(--tone, var\(--(?:accent|text-muted)\)\)/g)).toHaveLength(3);
  });

  it("uses only tokens that tokens.css declares", () => {
    const used = new Set(css.matchAll(/var\((--[\w-]+)/g).map((m) => m[1] ?? ""));
    used.delete("--tone"); // set by .is-info and friends, or by the page beside .has-tone
    used.delete("--film"); // set by a fill, else the text colour
    expect([...used].filter((name) => !tokens.includes(`${name}:`))).toEqual([]);
  });

  it("has no colour of its own", () => {
    // The scrim is the ink token with an alpha, which a custom property cannot give.
    expect(css.match(/#[\da-f]{3,8}\b/gi)).toBeNull();
    expect(new Set(css.match(/rgb\([\d ]+\d/g))).toEqual(new Set(["rgb(33 29 27"]));
  });

  it("leaves the thumbs of a RangeSlider alone, which are buttons but no 48 px ones", () => {
    expect(read("RangeSlider.astro")).toContain("class={`bare slider-thumb ");
    expect(read("range-slider-element.ts")).toContain('make("button", `bare slider-thumb ');
  });

  it("is what dist holds, which is the copy that a pinned page gets", () => {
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
    // An inset line is the edge of a select, not a shadow.
    expect((css.match(/box-shadow: [^;]+/g) ?? []).filter((rule) => !/: (?:none$|inset 0 0 0 \dpx var)/.test(rule))).toEqual([]);
  });
});
