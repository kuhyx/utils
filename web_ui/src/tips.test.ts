import { demoNames, drawDemo, placeAt } from "./tip-demos.ts";
import { hideTip, showTip } from "./tips.ts";

const COLORS = { a: "a", b: "b", g: "g", p: "p", s: "s" };

function fakeContext(): { calls: string[]; ctx: CanvasRenderingContext2D } {
  const calls: string[] = [];
  const context = new Proxy({}, {
    get: (_, name) => (): void => { calls.push(String(name)); },
    set: () => true,
  }) as unknown as CanvasRenderingContext2D;
  return { calls, ctx: context };
}

function bubble(): HTMLElement | null {
  return document.querySelector<HTMLElement>(".tooltip.open");
}

function pointer(type: string, target: Element, pointerType: string): void {
  const event = new MouseEvent(type, { bubbles: true });
  Object.defineProperty(event, "pointerType", { value: pointerType });
  target.dispatchEvent(event);
}

beforeEach(() => {
  vi.useFakeTimers();
  // jsdom has no popover and no canvas.
  HTMLElement.prototype.showPopover = function (this: HTMLElement): void { this.classList.add("open"); };
  HTMLElement.prototype.hidePopover = function (this: HTMLElement): void { this.classList.remove("open"); };
  vi.spyOn(HTMLCanvasElement.prototype, "getContext").mockReturnValue(null);
  const copy = document.createElement("button");
  copy.setAttribute("aria-label", "Copy");
  Object.assign(copy.dataset, { demo: "copy", tip: "" });
  copy.append(document.createElement("i"));
  const send = document.createElement("button");
  send.id = "b";
  send.dataset.tip = "Send";
  document.body.replaceChildren(copy, send, document.createElement("p"));
});

afterEach(() => {
  hideTip();
  vi.useRealTimers();
});

const at = (selector: string): HTMLElement => {
  const found = document.querySelector<HTMLElement>(selector);
  if (found === null) throw new Error(selector);
  return found;
};

test("a shape stands before its first and after its last moment, and moves between", () => {
  const moments = [[0.2, 0, 0, 10, 8, 1, "p"], [0.6, 100, 0, 10, 8, 0, "a"]] as const;
  expect(placeAt(moments, 0)).toMatchObject({ opacity: 1, x: 0 });
  expect(placeAt(moments, 0.4)?.x).toBeCloseTo(50);
  expect(placeAt(moments, 0.4)?.opacity).toBeCloseTo(0.5);
  expect(placeAt(moments, 1)).toMatchObject({ opacity: 0, x: 100 });
  expect(placeAt([], 0)).toBeNull();
});

test("each sample draws something at its start, middle and end", () => {
  for (const name of demoNames) {
    for (const t of [0, 0.4, 1]) {
      const { calls, ctx } = fakeContext();
      drawDemo(ctx, name, t, COLORS);
      expect(calls.some((call) => call === "fill" || call === "stroke"), `${name} ${String(t)}`).toBe(true);
    }
  }
});

test("the pointer opens the word after a moment and closes it", () => {
  pointer("pointerover", at("i"), "mouse");
  expect(bubble()).toBeNull();
  vi.advanceTimersByTime(150);
  expect(bubble()?.textContent).toBe("Copy");
  expect(bubble()?.querySelector("canvas")?.style.display).toBe("block");
  pointer("pointerover", at("p"), "mouse");
  vi.advanceTimersByTime(150);
  expect(bubble()).toBeNull();
});

test("the bubble stays while the pointer is on it or comes back (WCAG 1.4.13)", () => {
  pointer("pointerover", at("i"), "mouse");
  vi.advanceTimersByTime(150);
  const open = bubble();
  if (open === null) throw new Error("no bubble");
  pointer("pointerover", at("p"), "mouse");
  pointer("pointerover", open, "mouse");
  vi.advanceTimersByTime(1000);
  expect(bubble()).not.toBeNull();
  pointer("pointerover", at("p"), "mouse");
  pointer("pointerover", at("i"), "mouse");
  vi.advanceTimersByTime(1000);
  expect(bubble()).not.toBeNull();
});

test("a finger that stays opens it, a tap does not", () => {
  pointer("pointerdown", at("#b"), "touch");
  pointer("pointerup", at("#b"), "touch");
  vi.advanceTimersByTime(1000);
  expect(bubble()).toBeNull();
  pointer("pointerdown", at("#b"), "touch");
  vi.advanceTimersByTime(400);
  expect(bubble()?.textContent).toBe("Send");
  expect(bubble()?.querySelector("canvas")?.style.display).toBe("none");
  pointer("pointerup", at("#b"), "touch");
  expect(bubble()).toBeNull();
});

test("Escape closes it, and a control that is gone gets none", () => {
  showTip(at("#b"));
  expect(bubble()).not.toBeNull();
  document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape" }));
  expect(bubble()).toBeNull();
  const gone = at("#b");
  gone.remove();
  showTip(gone);
  expect(bubble()).toBeNull();
});
