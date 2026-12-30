/**
 * How far a wait is: a bar, with its steps and times beneath. The Dart twin is
 * `AppProgress` in design_system.
 *
 *   <app-progress steps="Read,Sort,Save" at="1"></app-progress>
 *   <script type="module" src="progress.js"></script>
 *
 * `at` is the step that runs, from 0. `value` (0 to 1) says how much is done
 * when the steps do not. With neither, the bar moves. It counts the time
 * itself, from when it is put on the page. In a button, where no words fit, use
 * `<progress class="is-small"></progress>`.
 */

/** `seconds` as a person reads it: `7 s`, `2 min 5 s`. */
export function waitTime(seconds: number): string {
  const s = Math.max(0, Math.floor(seconds));
  return s < 60 ? `${String(s)} s` : `${String(Math.floor(s / 60))} min ${String(s % 60)} s`;
}

class AppProgress extends HTMLElement {
  static readonly observedAttributes = ["at", "steps", "value"];

  private readonly bar = document.createElement("progress");
  private readonly step = document.createElement("span");
  private readonly clock = document.createElement("span");
  private since = 0;
  private stepSince = 0;
  private timer: ReturnType<typeof setInterval> | undefined;

  private draw(): void {
    const steps = (this.getAttribute("steps") ?? "").split(",").filter((name) => name !== "");
    const at = Number(this.getAttribute("at") ?? 0);
    const value = this.getAttribute("value") ?? (steps.length > 0 ? String(at / steps.length) : null);
    this.bar.toggleAttribute("value", value !== null);
    if (value !== null) this.bar.setAttribute("value", value);
    this.bar.setAttribute("aria-label", this.getAttribute("aria-label") ?? "Busy");
    const name = steps[at];
    this.step.textContent = name === undefined ? "" : `${String(at + 1)}/${String(steps.length)} ${name}`;
    this.tick();
  }

  private tick(): void {
    const now = performance.now();
    const all = waitTime((now - this.since) / 1000);
    this.clock.textContent = this.step.textContent === "" ? all : `${waitTime((now - this.stepSince) / 1000)} / ${all}`;
  }

  attributeChangedCallback(name: string, old: null | string, value: null | string): void {
    if (!this.isConnected) return;
    if (name === "at" && old !== value) this.stepSince = performance.now();
    this.draw();
  }

  connectedCallback(): void {
    this.since = performance.now();
    this.stepSince = this.since;
    this.classList.add("progress");
    // The clock is for the eye: a screen reader would say each second.
    this.clock.setAttribute("aria-hidden", "true");
    this.replaceChildren(this.bar, this.step, this.clock);
    this.draw();
    this.timer = setInterval(() => { this.tick(); }, 1000);
  }

  disconnectedCallback(): void {
    clearInterval(this.timer);
  }
}

customElements.define("app-progress", AppProgress);
