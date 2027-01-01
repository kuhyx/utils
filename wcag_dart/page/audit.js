// What axe cannot measure, run inside the page after axe.min.js. Every check
// gives lines of the form {rule, where, what}; an empty list is a pass.
// A part that a person ruled on carries data-wcag-ok="<rule>: <why>".
(() => {
  const MIN_TARGET = 44; // 2.5.5 Target Size (Enhanced)
  const MAX_LINE = 80; // 1.4.8 Visual Presentation
  const FOCUSABLE =
    "a[href],button,input:not([type=hidden]),select,textarea,summary,[tabindex]:not([tabindex='-1']),[contenteditable=true]";
  const TARGET = `${FOCUSABLE},[role=button],[role=link],[role=tab],[role=menuitem],[role=switch],[role=checkbox]`;

  const where = (node) => {
    const id = node.id ? `#${node.id}` : "";
    const classes = [...node.classList].slice(0, 2).map((name) => `.${name}`).join("");
    const text = (node.getAttribute("aria-label") || node.textContent || "").trim().replace(/\s+/g, " ").slice(0, 30);
    const type = node.tagName === "INPUT" ? `[type=${node.type}]` : "";
    return `${node.tagName.toLowerCase()}${type}${id}${classes}${text ? ` "${text}"` : ""}`;
  };
  const ruledOn = (node, rule) =>
    (node.closest(`[data-wcag-ok^="${rule}:"]`)?.dataset.wcagOk ?? "").length > rule.length + 4;
  const isSeen = (node) =>
    node.checkVisibility({ checkOpacity: true, checkVisibilityCSS: true }) &&
    !node.closest("[inert]") &&
    node.getClientRects().length > 0;
  // Text for a screen reader only, clipped to a pixel: no line of it is seen.
  const isClipped = (node) => {
    for (let at = node; at; at = at.parentElement) {
      if (at.clientWidth <= 1 && at.clientHeight <= 1 && getComputedStyle(at).overflowX !== "visible") return true;
    }
    return false;
  };
  const isOff = (node) => node.matches(":disabled,[aria-disabled=true]") || node.closest("fieldset:disabled") !== null;

  // Colours -----------------------------------------------------------------
  const canvas = new OffscreenCanvas(1, 1).getContext("2d", { willReadFrequently: true });
  const rgba = (css) => {
    canvas.clearRect(0, 0, 1, 1);
    canvas.fillStyle = css;
    canvas.fillRect(0, 0, 1, 1);
    const [r, g, b, a] = canvas.getImageData(0, 0, 1, 1).data;
    return [r, g, b, a / 255];
  };
  const over = (top, under) => [0, 1, 2].map((i) => top[i] * top[3] + under[i] * (1 - top[3]));
  const light = (color) => {
    const [r, g, b] = color.map((v) => (v / 255 <= 0.04045 ? v / 255 / 12.92 : ((v / 255 + 0.055) / 1.055) ** 2.4));
    return 0.2126 * r + 0.7152 * g + 0.0722 * b;
  };
  const ratio = (one, two) => {
    const [low, high] = [light(one), light(two)].sort((a, b) => a - b);
    return (high + 0.05) / (low + 0.05);
  };
  /** The colour behind `node`; null where a picture is. */
  const behind = (node) => {
    const layers = [];
    for (let at = node; at; at = at.parentElement) {
      const style = getComputedStyle(at);
      if (style.backgroundImage !== "none") return null;
      const color = rgba(style.backgroundColor);
      layers.push(color);
      if (color[3] === 1) break;
    }
    return layers.reverse().reduce((under, top) => over(top, under), [255, 255, 255]);
  };

  // Checks ------------------------------------------------------------------
  const checks = {
    target() {
      const found = [];
      for (const node of document.querySelectorAll(TARGET)) {
        if (!isSeen(node) || isOff(node) || ruledOn(node, "target")) continue;
        const style = getComputedStyle(node);
        // A link inside a sentence is exempt by the criterion.
        const around = node.parentElement?.closest("p,li,dd,td,blockquote,figcaption,label,span,small,h1,h2,h3,h4,h5,h6,pre,code");
        const words = (around?.textContent ?? "").trim().length - (node.textContent ?? "").trim().length;
        if (style.display === "inline" && words > 3) continue;
        // So is what a label beside it does too.
        const label = node.labels?.[0];
        node.scrollIntoView({ block: "center", inline: "center", behavior: "instant" });
        const box = node.getBoundingClientRect();
        if (label && Math.min(label.getBoundingClientRect().width, label.getBoundingClientRect().height) >= MIN_TARGET) continue;
        if (Math.min(box.width, box.height) >= MIN_TARGET - 0.5) continue;
        if (box.width <= 1 || box.height <= 1) continue; // for a screen reader only
        const hits = (x, y) => {
          const top = document.elementFromPoint(x, y);
          // A neighbour in the way is the next target, which is allowed to start there.
          return top !== null && (node.contains(top) || top === label || label?.contains(top));
        };
        const [x, y] = [box.left + box.width / 2, box.top + box.height / 2];
        if (!hits(x, y)) {
          const top = document.elementFromPoint(x, y);
          // The page under an open dialog or menu is not for use until that closes.
          const layer = top?.closest("dialog[open],[aria-modal=true],[popover],[role=menu],[role=listbox]");
          if (layer && !layer.contains(node)) continue;
          found.push({ rule: "target", where: where(node), what: `covered by ${top ? where(top) : "the edge of the screen"} (2.5.5)` });
          continue;
        }
        const reach = (dx, dy) => {
          let far = 0;
          while (far < 24 && hits(x + dx * (far + 1), y + dy * (far + 1))) far += 1;
          return far;
        };
        const wide = Math.max(box.width, reach(-1, 0) + reach(1, 0));
        const high = Math.max(box.height, reach(0, -1) + reach(0, 1));
        if (wide < MIN_TARGET - 1 || high < MIN_TARGET - 1) {
          found.push({ rule: "target", where: where(node), what: `${Math.round(wide)}x${Math.round(high)} px to hit, 44x44 is the least (2.5.5)` });
        }
      }
      return found;
    },

    reflow() {
      const room = document.documentElement.clientWidth;
      const extra = document.documentElement.scrollWidth - room;
      if (extra <= 1) return [];
      const wide = [...document.body.querySelectorAll("*")].filter((node) => {
        if (!isSeen(node) || node.getBoundingClientRect().right <= room + 1 || isClipped(node)) return false;
        for (let at = node.parentElement; at && at !== document.body; at = at.parentElement) {
          if (getComputedStyle(at).overflowX !== "visible" && at.scrollWidth <= room) return false;
        }
        return true;
      });
      return [{ rule: "reflow", where: wide.length > 0 ? where(wide.at(-1)) : "page", what: `the page is ${extra} px wider than ${room} px (1.4.10)` }];
    },

    spacing() {
      const style = document.createElement("style");
      style.textContent =
        "*{line-height:1.5!important;letter-spacing:.12em!important;word-spacing:.16em!important}p{margin-bottom:2em!important}";
      const cut = (node) => {
        const { overflowX, overflowY, textOverflow, display } = getComputedStyle(node);
        if (textOverflow === "ellipsis" || display === "inline") return false;
        return (
          (["hidden", "clip"].includes(overflowY) && node.scrollHeight > node.clientHeight + 2) ||
          (["hidden", "clip"].includes(overflowX) && node.scrollWidth > node.clientWidth + 2)
        );
      };
      const holders = [...document.body.querySelectorAll("*")].filter(
        (node) =>
          isSeen(node) && node.clientHeight > 1 && !node.matches("input,select,textarea,svg,svg *") &&
          [...node.childNodes].some((child) => child.nodeType === 3 && child.data.trim() !== "") && !cut(node),
      );
      document.head.append(style);
      const found = holders.filter((node) => cut(node) && !ruledOn(node, "spacing"));
      style.remove();
      return found.map((node) => ({ rule: "spacing", where: where(node), what: "the text is cut off with wider spacing (1.4.12)" }));
    },

    prose() {
      const found = [];
      for (const node of document.querySelectorAll("p,li,blockquote,dd")) {
        if (!isSeen(node) || isClipped(node) || ruledOn(node, "prose")) continue;
        const style = getComputedStyle(node);
        if (style.textAlign === "justify") found.push({ rule: "prose", where: where(node), what: "justified text (1.4.8)" });
        const text = [...node.childNodes].filter((child) => child.nodeType === 3 || getComputedStyle(child).display === "inline");
        const length = text.map((child) => child.textContent).join("").trim().replace(/\s+/g, " ").length;
        if (length <= MAX_LINE) continue;
        const range = document.createRange();
        range.setStartBefore(text[0]);
        range.setEndAfter(text.at(-1));
        const lines = new Set([...range.getClientRects()].filter((r) => r.width > 1).map((r) => Math.round(r.bottom / 8))).size;
        const line = Number.parseFloat(style.lineHeight) / Number.parseFloat(style.fontSize);
        if (lines <= 1 ? length > MAX_LINE : length / lines > MAX_LINE) {
          found.push({ rule: "prose", where: where(node), what: `about ${Math.round(length / lines)} characters on a line, 80 is the most (1.4.8)` });
        }
        if (lines > 1 && (Number.isNaN(line) || line < 1.49)) {
          found.push({ rule: "prose", where: where(node), what: `lines ${Number.isNaN(line) ? "normal" : line.toFixed(2)} apart, 1.5 is the least (1.4.8)` });
        }
      }
      return found;
    },

    edge() {
      const found = [];
      for (const node of document.querySelectorAll("input:not([type=hidden],[type=range],[type=file],[type=color],[type=image]),select,textarea")) {
        if (!isSeen(node) || isOff(node) || ruledOn(node, "edge") || node.offsetWidth <= 1) continue;
        const under = behind(node.parentElement);
        if (under === null) continue;
        const style = getComputedStyle(node);
        const fill = over(rgba(style.backgroundColor), under);
        const shown = [fill];
        if (Number.parseFloat(style.borderBottomWidth) > 0 && style.borderBottomStyle !== "none") shown.push(over(rgba(style.borderBottomColor), under));
        const inset = /^(.*?\)|#\w+|\w+) 0px 0px 0px [1-9]\d*px inset/.exec(style.boxShadow);
        if (inset) shown.push(over(rgba(inset[1]), fill));
        const best = Math.max(...shown.map((color) => ratio(color, under)));
        if (best < 3) found.push({ rule: "edge", where: where(node), what: `its edge is ${best.toFixed(2)}:1, 3:1 is the least (1.4.11)` });
      }
      return found;
    },

    focus() {
      const found = [];
      // Null for a part that is not seen: some show only when they have the focus.
      const look = (node) => {
        if (!isSeen(node) || node.offsetWidth <= 1) return null;
        const s = getComputedStyle(node);
        const around = () => [behind(node.parentElement ?? node), behind(node)];
        const has = s.outlineStyle !== "none" && Number.parseFloat(s.outlineWidth) > 0 && rgba(s.outlineColor)[3] > 0.1;
        return { ring: has ? { color: s.outlineColor, width: Number.parseFloat(s.outlineWidth), around: around() } : null, rest: `${s.boxShadow}|${s.borderColor}|${s.borderWidth}|${s.backgroundColor}|${s.textDecorationLine}` };
      };
      // A radio that is hidden in a chip shows its ring on the chip.
      const wrappers = (node) =>
        [node, node.parentElement, node.labels?.[0], node.closest("label")].filter(Boolean);
      const seen = new Set();
      for (const node of document.querySelectorAll(FOCUSABLE)) {
        if (!node.checkVisibility() || isOff(node) || ruledOn(node, "focus") || node.closest("[inert]")) continue;
        // One of each look is enough.
        const kind = `${node.tagName}.${node.className}.${node.type ?? ""}.${node.parentElement?.className}`;
        if (seen.has(kind)) continue;
        seen.add(kind);
        document.activeElement?.blur?.();
        const before = wrappers(node).map(look);
        node.focus({ focusVisible: true, preventScroll: true });
        if (document.activeElement !== node) continue;
        const after = wrappers(node).map(look);
        const changed = after.some((now, i) => now?.rest !== before[i]?.rest);
        const rings = after.filter((now, i) => now?.ring && JSON.stringify(now.ring) !== JSON.stringify(before[i]?.ring)).map((now) => now.ring);
        if (rings.length === 0 && !changed) {
          found.push({ rule: "focus", where: where(node), what: "nothing shows that it has the focus (2.4.7)" });
        } else if (rings.length > 0) {
          const thick = Math.max(...rings.map((ring) => ring.width));
          const best = Math.max(...rings.flatMap((ring) => ring.around.map((color) => (color ? ratio(rgba(ring.color), color) : 21))));
          if (thick < 2 && !changed) found.push({ rule: "focus", where: where(node), what: `the focus ring is ${thick} px thick, 2 px is the least (2.4.13)` });
          if (best < 3 && !changed) found.push({ rule: "focus", where: where(node), what: `the focus ring is ${best.toFixed(2)}:1, 3:1 is the least (2.4.13)` });
        }
      }
      document.activeElement?.blur?.();
      return found;
    },
  };

  const AXE_TAGS = ["wcag2a", "wcag2aa", "wcag2aaa", "wcag21a", "wcag21aa", "wcag22a", "wcag22aa", "wcag2aaa"];
  window.__wcag = async (names) => {
    const found = [];
    if (names.includes("axe")) {
      const result = await axe.run(document, {
        resultTypes: ["violations"],
        runOnly: { type: "tag", values: AXE_TAGS },
        rules: { "color-contrast-enhanced": { enabled: true }, "color-contrast": { enabled: false }, "target-size": { enabled: false } },
      });
      for (const rule of result.violations) {
        for (const node of rule.nodes) {
          const real = document.querySelector(node.target.at(-1));
          if (real && ruledOn(real, rule.id)) continue;
          const why = [...node.any, ...node.all, ...node.none][0]?.message ?? rule.help;
          found.push({ rule: rule.id, where: node.target.flat().join(" "), what: why });
        }
      }
    }
    for (const name of names) if (name in checks) found.push(...checks[name]());
    scrollTo(0, 0);
    return found;
  };
})();
