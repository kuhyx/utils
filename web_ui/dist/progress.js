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
export function waitTime(seconds) {
    const s = Math.max(0, Math.floor(seconds));
    return s < 60 ? `${String(s)} s` : `${String(Math.floor(s / 60))} min ${String(s % 60)} s`;
}
class AppProgress extends HTMLElement {
    static observedAttributes = ["at", "steps", "value"];
    bar = document.createElement("progress");
    step = document.createElement("span");
    clock = document.createElement("span");
    since = 0;
    stepSince = 0;
    timer;
    draw() {
        const steps = (this.getAttribute("steps") ?? "").split(",").filter((name) => name !== "");
        const at = Number(this.getAttribute("at") ?? 0);
        const value = this.getAttribute("value") ?? (steps.length > 0 ? String(at / steps.length) : null);
        if (value === null)
            this.bar.removeAttribute("value");
        else
            this.bar.setAttribute("value", value);
        this.bar.setAttribute("aria-label", this.getAttribute("aria-label") ?? "Busy");
        const name = steps[at];
        this.step.textContent = name === undefined ? "" : `${String(at + 1)}/${String(steps.length)} ${name}`;
        this.tick();
    }
    tick() {
        const now = performance.now();
        const all = waitTime((now - this.since) / 1000);
        this.clock.textContent = this.step.textContent === "" ? all : `${waitTime((now - this.stepSince) / 1000)} / ${all}`;
    }
    attributeChangedCallback(name, old, value) {
        if (!this.isConnected)
            return;
        if (name === "at" && old !== value)
            this.stepSince = performance.now();
        this.draw();
    }
    connectedCallback() {
        this.since = performance.now();
        this.stepSince = this.since;
        this.classList.add("progress");
        // The clock is for the eye: a screen reader would say each second.
        this.clock.setAttribute("aria-hidden", "true");
        this.replaceChildren(this.bar, this.step, this.clock);
        this.draw();
        this.timer = setInterval(() => { this.tick(); }, 1000);
    }
    disconnectedCallback() {
        clearInterval(this.timer);
    }
}
customElements.define("app-progress", AppProgress);
//# sourceMappingURL=progress.js.map