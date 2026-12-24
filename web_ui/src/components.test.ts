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

  it("casts no shadow", () => {
    expect(new Set(css.match(/box-shadow: [^;]+/g))).toEqual(new Set(["box-shadow: none"]));
  });
});
