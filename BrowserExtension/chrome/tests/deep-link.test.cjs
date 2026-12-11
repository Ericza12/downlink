const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const test = require("node:test");
const vm = require("node:vm");
const {
  DOWNLINK_QUALITIES,
  buildDownlinkDeepLink,
  contextMenuRequest,
  isWebURL,
  normalizeDownloadQuality
} = require("../deep-link.js");

function seededRandom(seed) {
  let state = seed >>> 0;
  return () => {
    state = (state * 1664525 + 1013904223) >>> 0;
    return state / 0x100000000;
  };
}

test("deep links round-trip generated web URLs, actions, and qualities", () => {
  const random = seededRandom(0xD01A11);
  const actions = ["resolve", "download"];

  for (let index = 0; index < 256; index += 1) {
    const payload = Array.from({ length: 18 }, () =>
      String.fromCharCode(32 + Math.floor(random() * 90))
    ).join("");
    const sourceURL = `https://example.com/watch?payload=${encodeURIComponent(payload)}&n=${index}#${encodeURIComponent(payload)}`;

    for (const action of actions) {
      for (const quality of DOWNLINK_QUALITIES) {
        const deepLink = new URL(buildDownlinkDeepLink(action, sourceURL, quality));
        assert.equal(deepLink.protocol, "downlink:");
        assert.equal(deepLink.hostname, action);
        assert.equal(deepLink.searchParams.get("url"), sourceURL);
        assert.equal(deepLink.searchParams.get("quality"), quality);
      }
    }
  }
});

test("web URL validation rejects unsupported or hostless schemes", () => {
  for (const value of ["", "not a URL", "file:///tmp/movie.mp4", "blob:https://example.com/id", "https://"]) {
    assert.equal(isWebURL(value), false, value);
  }
  assert.equal(isWebURL("HTTP://example.com/video"), true);
  assert.equal(isWebURL("https://example.com/video"), true);
});

test("quality lookup is case insensitive and rejects unknown values", () => {
  for (const quality of DOWNLINK_QUALITIES) {
    assert.equal(normalizeDownloadQuality(quality.toUpperCase()), quality);
  }
  assert.equal(normalizeDownloadQuality("unknown"), null);
  assert.equal(normalizeDownloadQuality("unknown", "best"), "best");
  assert.throws(() => buildDownlinkDeepLink("download", "https://example.com", "unknown"));
});

test("context-menu intent matches its label and falls back for page-only media", () => {
  assert.deepEqual(contextMenuRequest({
    menuItemId: "downlink-media-download",
    srcUrl: "https://cdn.example.com/video.mp4",
    pageUrl: "https://example.com/watch"
  }), { action: "download", url: "https://cdn.example.com/video.mp4" });

  assert.deepEqual(contextMenuRequest({
    menuItemId: "downlink-media-download",
    srcUrl: "blob:https://example.com/media-id",
    pageUrl: "https://example.com/watch"
  }), { action: "resolve", url: "https://example.com/watch" });

  assert.deepEqual(contextMenuRequest({
    menuItemId: "downlink-link",
    linkUrl: "https://example.com/linked-video",
    pageUrl: "https://example.com/watch"
  }), { action: "resolve", url: "https://example.com/linked-video" });

  assert.equal(contextMenuRequest({ menuItemId: "unknown", pageUrl: "https://example.com" }), null);
});

function bootPopup(pageURL) {
  const elements = new Map();
  const element = (id) => {
    if (!elements.has(id)) {
      elements.set(id, {
        id,
        textContent: "",
        value: "best",
        disabled: false,
        classList: {
          toggle(name, force) {
            this[name] = Boolean(force);
          }
        },
        addEventListener() {},
        appendChild() {},
        remove() {},
        click() {},
        style: {}
      });
    }
    return elements.get(id);
  };

  const document = {
    addEventListener(type, handler) {
      if (type === "DOMContentLoaded") {
        this.ready = handler;
      }
    },
    createElement: () => element(`created-${elements.size}`),
    getElementById: element,
    body: { appendChild() {} }
  };
  const context = {
    document,
    chrome: {
      tabs: {
        query(_query, callback) {
          callback([{ url: pageURL, title: "Test page" }]);
        }
      }
    },
    navigator: {},
    window: { close() {} },
    setTimeout(callback) {
      callback();
    },
    URL,
    console
  };

  const source = [
    fs.readFileSync(path.join(__dirname, "..", "deep-link.js"), "utf8"),
    fs.readFileSync(path.join(__dirname, "..", "popup.js"), "utf8")
  ].join("\n");
  vm.runInNewContext(source, context, { filename: "popup-bundle.js" });
  document.ready();
  return {
    resolve: element("resolve"),
    download: element("download"),
    copy: element("copy-url"),
    status: element("status")
  };
}

test("popup boots and disables actions for non-web pages", () => {
  const invalid = bootPopup("chrome://extensions");
  assert.equal(invalid.resolve.disabled, true);
  assert.equal(invalid.download.disabled, true);
  assert.equal(invalid.copy.disabled, true);
  assert.equal(invalid.status.classList.error, true);

  const valid = bootPopup("https://example.com/watch?v=1");
  assert.equal(valid.resolve.disabled, false);
  assert.equal(valid.download.disabled, false);
  assert.equal(valid.copy.disabled, false);
});
