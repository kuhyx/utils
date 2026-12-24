// Second script of every page in the Android app (site_app/android.py); the browser version does not have it.
// A WebView drops downloads of blob: links and refuses the clipboard, and it cannot colour the system bars.
(() => {
  "use strict";
  const app = window.KuhyAndroid;
  if (!app) return;
  const LIVE = "https://kuhy.duckdns.org"; // a copied link to the app's own page must open on any device
  const CHUNK = 3 * 128 * 1024; // a multiple of 3, so the base64 pieces have no padding inside

  const base64 = (bytes) => {
    let text = "";
    for (let at = 0; at < bytes.length; at += 0x8000) {
      text += String.fromCharCode(...bytes.subarray(at, at + 0x8000));
    }
    return btoa(text);
  };

  // The fetch starts before the caller goes on, so a page may revoke the URL right after its click.
  const save = async (link) => {
    const name = link.getAttribute("download") || link.href.split("/").pop() || "file";
    try {
      const blob = await (await fetch(link.href)).blob();
      const id = app.begin(name, blob.type);
      if (id < 0) return;
      for (let at = 0; at < blob.size; at += CHUNK) {
        app.write(id, base64(new Uint8Array(await blob.slice(at, at + CHUNK).arrayBuffer())));
      }
      app.end(id);
    } catch (error) {
      app.failed(name, String(error));
    }
  };
  const click = HTMLAnchorElement.prototype.click;
  HTMLAnchorElement.prototype.click = function () {
    if (this.hasAttribute("download")) save(this);
    else click.call(this);
  };
  document.addEventListener("click", (event) => {
    const link = event.target instanceof Element ? event.target.closest("a[download]") : null;
    if (!link || event.defaultPrevented) return;
    event.preventDefault();
    save(link);
  });

  const real = navigator.clipboard;
  Object.defineProperty(navigator, "clipboard", {
    configurable: true,
    value: {
      writeText: async (text) => app.copy(String(text).replaceAll(location.origin + "/", LIVE + "/")),
      readText: async () => app.paste(),
      write: (items) => real.write(items),
      read: () => real.read(),
    },
  });

  // The strips behind the status and navigation bar take the page's own colour, whatever syntax it is written in.
  const pen = document.createElement("canvas").getContext("2d", { willReadFrequently: true });
  let last = -1;
  const paint = () => {
    if (!document.body) return;
    const dark = matchMedia("(prefers-color-scheme: dark)").matches;
    const canvas = getComputedStyle(document.documentElement);
    pen.fillStyle = dark && canvas.colorScheme.includes("dark") ? "#121212" : "#fff";
    pen.fillRect(0, 0, 1, 1);
    for (const element of [document.documentElement, document.body]) {
      pen.fillStyle = getComputedStyle(element).backgroundColor;
      pen.fillRect(0, 0, 1, 1);
    }
    const [red, green, blue] = pen.getImageData(0, 0, 1, 1).data;
    const colour = (red << 16) | (green << 8) | blue;
    if (colour !== last) app.paint((last = colour));
  };
  const watch = () => {
    paint();
    const seen = new MutationObserver(() => requestAnimationFrame(paint));
    for (const element of [document.documentElement, document.body]) seen.observe(element, { attributes: true });
  };
  document.addEventListener("DOMContentLoaded", watch);
  window.addEventListener("load", paint);
  window.addEventListener("transitionend", paint);
})();
