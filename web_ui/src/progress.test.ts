import { waitTime } from "./progress.ts";

const bar = (): HTMLProgressElement => document.querySelector("progress")!;
const words = (): string[] => [...document.querySelectorAll("app-progress > span")].map((span) => span.textContent);

function show(attributes: Record<string, string>): HTMLElement {
  const element = document.createElement("app-progress");
  for (const [name, value] of Object.entries(attributes)) element.setAttribute(name, value);
  document.body.replaceChildren(element);
  return element;
}

beforeEach(() => {
  vi.useFakeTimers();
});

afterEach(() => {
  document.body.replaceChildren();
  vi.useRealTimers();
});

describe("app-progress", () => {
  it("reads a time like a person says it", () => {
    expect([waitTime(7.9), waitTime(125), waitTime(-3)]).toEqual(["7 s", "2 min 5 s", "0 s"]);
  });

  it("says the step, its time and the whole time", () => {
    const element = show({ at: "0", steps: "Read,Sort,Save,Show" });
    vi.advanceTimersByTime(3000);
    expect(words()).toEqual(["1/4 Read", "3 s / 3 s"]);
    element.setAttribute("at", "1");
    vi.advanceTimersByTime(2000);
    expect(words()).toEqual(["2/4 Sort", "2 s / 5 s"]);
    expect(bar().getAttribute("value")).toBe("0.25");
    element.setAttribute("value", "0.4");
    expect(bar().getAttribute("value")).toBe("0.4");
  });

  it("moves without steps, and stops its clock when it goes", () => {
    const element = show({ "aria-label": "Loading" });
    vi.advanceTimersByTime(61_000);
    expect(bar().hasAttribute("value")).toBe(false);
    expect(bar().getAttribute("aria-label")).toBe("Loading");
    expect(words()).toEqual(["", "1 min 1 s"]);
    element.remove();
    element.setAttribute("steps", "Read");
    expect(vi.getTimerCount()).toBe(0);
  });
});
