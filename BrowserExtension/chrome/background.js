importScripts("deep-link.js");

chrome.runtime.onInstalled.addListener(() => {
  chrome.contextMenus.removeAll(() => {
    chrome.contextMenus.create({
      id: DOWNLINK_MENU_IDS.page,
      title: "用 Downlink 解析此页面",
      contexts: ["page"]
    });
    chrome.contextMenus.create({
      id: DOWNLINK_MENU_IDS.link,
      title: "用 Downlink 解析此链接",
      contexts: ["link"]
    });
    chrome.contextMenus.create({
      id: DOWNLINK_MENU_IDS.mediaPage,
      title: "用 Downlink 解析此页面",
      contexts: ["video", "audio"]
    });
    chrome.contextMenus.create({
      id: DOWNLINK_MENU_IDS.mediaDownload,
      title: "用 Downlink 下载此媒体",
      contexts: ["video", "audio"]
    });
  });
});

chrome.contextMenus.onClicked.addListener((info, tab) => {
  const request = contextMenuRequest({ ...info, pageUrl: info.pageUrl || tab?.url });
  if (!request) return;
  try {
    handOff(buildDownlinkDeepLink(request.action, request.url), tab);
  } catch (_) {}
});

async function handOff(deepLink, tab) {
  if (tab?.id != null) {
    try {
      await chrome.scripting.executeScript({
        target: { tabId: tab.id },
        func: (link) => {
          const anchor = document.createElement("a");
          anchor.href = link;
          anchor.style.display = "none";
          document.documentElement.appendChild(anchor);
          anchor.click();
          anchor.remove();
        },
        args: [deepLink]
      });
      return;
    } catch (_) {
      // Restricted pages cannot be scripted; use the tab hand-off below.
    }
  }

  chrome.tabs.create({ url: deepLink, active: false }, (createdTab) => {
    if (!createdTab?.id) {
      return;
    }
    setTimeout(() => {
      chrome.tabs.remove(createdTab.id, () => void chrome.runtime.lastError);
    }, 1500);
  });
}
