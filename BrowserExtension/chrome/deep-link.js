"use strict";

const DOWNLINK_ACTIONS = Object.freeze(["resolve", "download"]);
const DOWNLINK_QUALITIES = Object.freeze([
  "best",
  "p2160",
  "p1080",
  "p720",
  "p480",
  "audioMP3",
  "audioM4A"
]);
const DOWNLINK_DEFAULT_QUALITY = "best";
const DOWNLINK_MENU_IDS = Object.freeze({
  page: "downlink-page",
  link: "downlink-link",
  mediaPage: "downlink-media-page",
  mediaDownload: "downlink-media-download"
});

function isWebURL(value) {
  if (typeof value !== "string" || value.length === 0) {
    return false;
  }

  try {
    const url = new URL(value);
    return (url.protocol === "http:" || url.protocol === "https:") && Boolean(url.hostname);
  } catch (_) {
    return false;
  }
}

function normalizeDownloadQuality(value, fallback = null) {
  if (typeof value !== "string") {
    return fallback;
  }

  const normalized = value.trim().toLowerCase();
  return DOWNLINK_QUALITIES.find((quality) => quality.toLowerCase() === normalized) || fallback;
}

function buildDownlinkDeepLink(action, url, quality) {
  const normalizedAction = String(action || "").trim().toLowerCase();
  if (!DOWNLINK_ACTIONS.includes(normalizedAction) || !isWebURL(url)) {
    throw new TypeError("Invalid Downlink deep link");
  }

  const query = [`url=${encodeURIComponent(url)}`];
  if (quality) {
    const normalizedQuality = normalizeDownloadQuality(quality);
    if (!normalizedQuality) {
      throw new TypeError("Invalid download quality");
    }
    query.push(`quality=${encodeURIComponent(normalizedQuality)}`);
  }

  return `downlink://${normalizedAction}?${query.join("&")}`;
}

function contextMenuRequest(info) {
  const pageURL = info.pageUrl || "";

  if (info.menuItemId === DOWNLINK_MENU_IDS.mediaDownload) {
    return isWebURL(info.srcUrl)
      ? { action: "download", url: info.srcUrl }
      : isWebURL(pageURL)
        ? { action: "resolve", url: pageURL }
        : null;
  }
  if (info.menuItemId === DOWNLINK_MENU_IDS.link) {
    return isWebURL(info.linkUrl) ? { action: "resolve", url: info.linkUrl } : null;
  }
  if (info.menuItemId === DOWNLINK_MENU_IDS.page || info.menuItemId === DOWNLINK_MENU_IDS.mediaPage) {
    return isWebURL(pageURL) ? { action: "resolve", url: pageURL } : null;
  }
  return null;
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    DOWNLINK_ACTIONS,
    DOWNLINK_DEFAULT_QUALITY,
    DOWNLINK_QUALITIES,
    DOWNLINK_MENU_IDS,
    buildDownlinkDeepLink,
    contextMenuRequest,
    isWebURL,
    normalizeDownloadQuality
  };
}
