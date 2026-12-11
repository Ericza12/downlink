const state = {
  url: "",
  title: ""
};

document.addEventListener("DOMContentLoaded", () => {
  const titleElement = document.getElementById("page-title");
  const urlElement = document.getElementById("page-url");
  const qualityElement = document.getElementById("quality");
  const resolveButton = document.getElementById("resolve");
  const downloadButton = document.getElementById("download");
  const copyButton = document.getElementById("copy-url");
  const statusElement = document.getElementById("status");

  chrome.tabs.query({ active: true, currentWindow: true }, (tabs) => {
    const tab = tabs[0];
    state.url = tab?.url || "";
    state.title = tab?.title || "当前页面";
    titleElement.textContent = state.title;
    urlElement.textContent = state.url;

    if (!isWebURL(state.url)) {
      resolveButton.disabled = true;
      downloadButton.disabled = true;
      copyButton.disabled = true;
      setStatus("这个页面不能交给 Downlink 解析。", true);
    }
  });

  resolveButton.addEventListener("click", () => {
    launch("resolve");
  });

  downloadButton.addEventListener("click", () => {
    launch("download", qualityElement.value);
  });

  copyButton.addEventListener("click", async () => {
    if (!state.url) {
      return;
    }
    try {
      await copyText(state.url);
      setStatus("页面链接已复制，可粘贴到 Downlink。", false);
    } catch (_) {
      setStatus("复制失败，请手动复制地址栏链接。", true);
    }
  });

  function launch(action, quality) {
    if (!isWebURL(state.url)) {
      setStatus("这个页面不能交给 Downlink 解析。", true);
      return;
    }

    let deepLink;
    try {
      deepLink = buildDownlinkDeepLink(action, state.url, quality);
    } catch (_) {
      setStatus("无法生成有效的 Downlink 请求。", true);
      return;
    }
    const anchor = document.createElement("a");
    anchor.href = deepLink;
    anchor.style.display = "none";
    document.body.appendChild(anchor);
    anchor.click();
    anchor.remove();

    setStatus("已发送。若浏览器询问，请允许打开 Downlink。", false);
    setTimeout(() => window.close(), 450);
  }

  function setStatus(message, isError) {
    statusElement.textContent = message;
    statusElement.classList.toggle("error", Boolean(isError));
  }
});

async function copyText(text) {
  if (navigator.clipboard?.writeText) {
    await navigator.clipboard.writeText(text);
    return;
  }

  const textarea = document.createElement("textarea");
  textarea.value = text;
  textarea.style.position = "fixed";
  textarea.style.opacity = "0";
  document.body.appendChild(textarea);
  textarea.select();
  const copied = document.execCommand("copy");
  textarea.remove();
  if (!copied) {
    throw new Error("copy failed");
  }
}
