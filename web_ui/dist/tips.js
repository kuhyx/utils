/**
 * The one bubble that names a control: one word, and a short looping drawing
 * of what a click does. The Dart twin is `AppTip` in design_system.
 *
 *   <button aria-label="Copy" data-tip data-demo="copy">...</button>
 *   <script type="module" src="tips.js"></script>
 *
 * `data-tip` holds the word; empty: the `aria-label` is shown. It opens on
 * hover, on keyboard focus, and while a finger stays on the control. A
 * site without a bundler can serve this file and tip-demos.js as they are.
 */
import { demoNames, drawDemo, HEIGHT, WIDTH } from "./tip-demos.js";
const LOOP_MS = 1500;
const HOVER_MS = 150;
const PRESS_MS = 400;
/** Time to cross the gap to the bubble, which stays while the pointer is on it. */
const LEAVE_MS = 150;
const GAP = 6;
function makeBubble() {
    const root = document.createElement("div");
    root.setAttribute("class", "tooltip");
    // Over dialogs too; a screen reader reads the control itself.
    root.setAttribute("popover", "manual");
    root.setAttribute("aria-hidden", "true");
    root.style.cssText = "inset:auto;margin:0;position:fixed;text-align:center";
    const canvas = document.createElement("canvas");
    canvas.style.cssText =
        `background:var(--surface-1);border-radius:var(--radius-sm);height:${String(HEIGHT)}px;` +
            `margin-bottom:4px;width:${String(WIDTH)}px`;
    const word = document.createElement("span");
    root.append(canvas, word);
    document.body.append(root);
    return { canvas, root, word };
}
function place(root, target, isAbove) {
    const at = target.getBoundingClientRect();
    const { height, width } = root.getBoundingClientRect();
    const over = at.top - GAP - height;
    const under = at.bottom + GAP;
    const hasRoomOver = over >= GAP;
    const isUnder = !hasRoomOver || (!isAbove && under + height <= window.innerHeight - GAP);
    const centered = at.left + at.width / 2 - width / 2;
    const left = Math.max(GAP, Math.min(centered, window.innerWidth - width - GAP));
    root.style.left = `${String(left)}px`;
    root.style.top = `${String(isUnder ? under : over)}px`;
}
function tipOf(event) {
    return event.target instanceof Element
        ? event.target.closest("[data-tip]")
        : null;
}
/** The page's one bubble. */
class Tips {
    bubble = null;
    frame = 0;
    timer;
    /** The control the bubble now names. */
    shown = null;
    play(canvas, name) {
        const context = canvas.getContext("2d");
        if (context === null)
            return;
        const scale = Math.max(1, window.devicePixelRatio);
        canvas.width = WIDTH * scale;
        canvas.height = HEIGHT * scale;
        context.scale(scale, scale);
        const style = getComputedStyle(canvas);
        const color = (token) => {
            const value = style.getPropertyValue(token).trim();
            return value === "" ? style.color : value;
        };
        const colors = {
            a: color("--accent"),
            b: color("--danger"),
            g: color("--success"),
            p: color("--text-muted"),
            s: color("--surface-1"),
        };
        // With reduced motion the last moment stands still: it says enough.
        if (matchMedia("(prefers-reduced-motion: reduce)").matches) {
            drawDemo(context, name, 1, colors);
            return;
        }
        const start = performance.now();
        const step = (now) => {
            drawDemo(context, name, (Math.max(0, now - start) % LOOP_MS) / LOOP_MS, colors);
            this.frame = requestAnimationFrame(step);
        };
        step(start);
    }
    hide() {
        clearTimeout(this.timer);
        cancelAnimationFrame(this.frame);
        if (this.shown === null)
            return;
        this.shown = null;
        this.bubble?.root.hidePopover();
    }
    show(target, isAbove) {
        this.hide();
        const { demo = "", tip = "" } = target.dataset;
        const text = tip === "" ? (target.getAttribute("aria-label") ?? "") : tip;
        const hasDemo = demoNames.includes(demo);
        if (!target.isConnected || (text === "" && !hasDemo))
            return;
        if (this.bubble?.root.isConnected !== true)
            this.bubble = makeBubble();
        const { canvas, root, word } = this.bubble;
        word.textContent = text;
        canvas.style.display = hasDemo ? "block" : "none";
        root.showPopover();
        this.shown = target;
        place(root, target, isAbove);
        if (hasDemo)
            this.play(canvas, demo);
    }
    /** Whether the pointer is on the bubble itself. */
    holds(event) {
        return event.target instanceof Node && this.bubble?.root.contains(event.target) === true;
    }
    /** Closes the bubble in a moment, unless the pointer comes back. */
    leave() {
        clearTimeout(this.timer);
        this.timer = setTimeout(() => {
            this.hide();
        }, LEAVE_MS);
    }
    /** Keeps the bubble that is open. */
    keep() {
        clearTimeout(this.timer);
    }
    /** Opens the bubble of `target` after `ms`. */
    wait(target, ms, isAbove) {
        clearTimeout(this.timer);
        this.timer = setTimeout(() => {
            this.show(target, isAbove);
        }, ms);
    }
}
const tips = new Tips();
/** Closes the bubble. */
export function hideTip() {
    tips.hide();
}
/** Opens the bubble of `target`; `isAbove`: a finger hides what is below. */
export function showTip(target, isAbove = false) {
    tips.show(target, isAbove);
}
document.addEventListener("pointerover", (event) => {
    if (event.pointerType !== "mouse")
        return;
    const target = tipOf(event);
    if (tips.holds(event) || (target !== null && target === tips.shown)) {
        tips.keep();
    }
    else if (target === null) {
        tips.leave();
    }
    else {
        tips.hide();
        tips.wait(target, HOVER_MS, false);
    }
});
document.addEventListener("pointerdown", (event) => {
    tips.hide();
    const target = tipOf(event);
    if (target !== null && event.pointerType !== "mouse")
        tips.wait(target, PRESS_MS, true);
});
const letGo = (event) => {
    if (event.pointerType !== "mouse")
        tips.hide();
};
document.addEventListener("pointerup", letGo);
document.addEventListener("pointercancel", letGo);
// A long press only names the control: no menu opens over it.
document.addEventListener("contextmenu", (event) => {
    if (tips.shown !== null && tipOf(event) === tips.shown)
        event.preventDefault();
});
document.addEventListener("focusin", (event) => {
    const target = tipOf(event);
    if (target?.matches(":focus-visible") === true)
        tips.show(target, false);
});
document.addEventListener("focusout", hideTip);
document.addEventListener("scroll", hideTip, { capture: true, passive: true });
document.addEventListener("keydown", (event) => {
    if (event.key === "Escape")
        tips.hide();
});
//# sourceMappingURL=tips.js.map