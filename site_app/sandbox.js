// Injected first into every page under /apps/<name>/ by site_app/publish.py.
//
// All apps share one origin, so they would share one localStorage and one set
// of IndexedDB databases: two Flutter apps both write "flutter.settings". This
// gives each app its own names, "app:<name>:<key>", without the app knowing.
// The app list on /apps/ relies on that prefix to clear one app's data.
//
// Workers do not run this file: a worker that opens IndexedDB or OPFS must use
// a name that starts with "app:<name>:" itself.
(() => {
  "use strict";
  const match = /^\/apps\/([a-z0-9-]+)\//.exec(location.pathname);
  if (!match) return;
  const prefix = `app:${match[1]}:`;

  const wrapStorage = (real) => {
    const names = () => {
      const out = [];
      for (let i = 0; i < real.length; i += 1) {
        const key = real.key(i);
        if (key !== null && key.startsWith(prefix)) out.push(key.slice(prefix.length));
      }
      return out;
    };
    const api = {
      getItem: (key) => real.getItem(prefix + key),
      setItem: (key, value) => real.setItem(prefix + key, value),
      removeItem: (key) => real.removeItem(prefix + key),
      clear: () => names().forEach((key) => real.removeItem(prefix + key)),
      key: (index) => names()[index] ?? null,
    };
    return new Proxy(real, {
      get(_target, prop) {
        if (prop === "length") return names().length;
        if (typeof prop === "symbol") return Reflect.get(real, prop, real);
        if (Object.hasOwn(api, prop)) return api[prop];
        const value = real.getItem(prefix + prop);
        if (value !== null) return value;
        const inherited = Reflect.get(Storage.prototype, prop, real);
        return typeof inherited === "function" ? inherited.bind(real) : inherited;
      },
      set(_target, prop, value) {
        real.setItem(prefix + String(prop), value);
        return true;
      },
      deleteProperty(_target, prop) {
        real.removeItem(prefix + String(prop));
        return true;
      },
      has: (_target, prop) =>
        prop in Storage.prototype || real.getItem(prefix + String(prop)) !== null,
      ownKeys: () => names(),
      getOwnPropertyDescriptor(_target, prop) {
        const value = typeof prop === "string" ? real.getItem(prefix + prop) : null;
        if (value === null) return undefined;
        return { value, writable: true, enumerable: true, configurable: true };
      },
    });
  };

  for (const area of ["localStorage", "sessionStorage"]) {
    try {
      const wrapped = wrapStorage(window[area]);
      Object.defineProperty(window, area, { configurable: true, get: () => wrapped });
    } catch {
      // Storage is off in this browser: the app meets the same error itself.
    }
  }

  if (window.IDBFactory) {
    const proto = IDBFactory.prototype;
    const { open, deleteDatabase, databases } = proto;
    const scoped = (name) => (String(name).startsWith(prefix) ? String(name) : prefix + name);
    proto.open = function (name, ...rest) {
      return open.call(this, scoped(name), ...rest);
    };
    proto.deleteDatabase = function (name) {
      return deleteDatabase.call(this, scoped(name));
    };
    if (databases) {
      proto.databases = async function () {
        const all = await databases.call(this);
        return all
          .filter((db) => db.name?.startsWith(prefix))
          .map((db) => ({ ...db, name: db.name.slice(prefix.length) }));
      };
    }
  }

  if (window.CacheStorage) {
    const proto = CacheStorage.prototype;
    for (const method of ["open", "has", "delete"]) {
      const real = proto[method];
      proto[method] = function (name) {
        return real.call(this, prefix + name);
      };
    }
    const { keys } = proto;
    proto.keys = async function () {
      const all = await keys.call(this);
      return all.filter((k) => k.startsWith(prefix)).map((k) => k.slice(prefix.length));
    };
  }

  // The Flutter engine asks Google for Roboto and its Noto fallbacks by URL.
  // site_app/fonts.py keeps the same files on this site.
  const google = "https://fonts.gstatic.com/s/";
  const realFetch = window.fetch;
  window.fetch = (input, init) => {
    const url = typeof input === "string" || input instanceof URL ? String(input) : "";
    return url.startsWith(google)
      ? realFetch(`/apps/shared/fonts/${url.slice(google.length)}`, init)
      : realFetch(input, init);
  };

  // Chromium grants this without a prompt; Firefox would ask, so it is left out.
  if (navigator.userAgentData && navigator.storage?.persist) {
    navigator.storage.persist().catch(() => {});
  }
})();
