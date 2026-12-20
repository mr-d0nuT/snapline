const HOST_NAME = "app.snapline.capture";

async function captureActivePage() {
  const heading = document.getElementById("heading");
  const status = document.getElementById("status");
  const page = document.getElementById("page");

  try {
    const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
    if (!tab?.url || !/^https?:\/\//i.test(tab.url)) {
      throw new Error("Open an http or https web page to hang it on Snapline.");
    }
    const label = tab.title || new URL(tab.url).hostname;
    page.textContent = label;

    const videoBox = await locateLargestVideo(tab.id);
    const fullCapture = await chrome.tabs.captureVisibleTab(tab.windowId, { format: "png" });
    const finalPNG = videoBox ? await cropDataURL(fullCapture, videoBox) : fullCapture;

    const reply = await chrome.runtime.sendNativeMessage(HOST_NAME, {
      title: label,
      url: tab.url,
      screenshot: finalPNG.replace(/^data:image\/png;base64,/, "")
    });
    if (!reply?.ok) throw new Error(reply?.error || "Bridge declined capture.");

    heading.textContent = "Hung on Snapline.";
    status.textContent = videoBox
      ? "Saved the visible video player frame locally."
      : "Sent locally to Snapline — click its card anytime to return.";
    await chrome.action.setBadgeText({ text: "✓", tabId: tab.id });
    await chrome.action.setBadgeBackgroundColor({ color: "#0ea5e9", tabId: tab.id });
  } catch (err) {
    heading.textContent = "Action needed";
    const msg = String(err?.message || err);
    status.textContent = /native|host|forbidden/i.test(msg)
      ? "Open Snapline → Connect Chrome → Install Host, then try again."
      : msg;
    status.classList.add("err");
  }
}

async function locateLargestVideo(tabId) {
  try {
    const [result] = await chrome.scripting.executeScript({
      target: { tabId },
      func: () => {
        const best = [...document.querySelectorAll("video")]
          .map((el) => {
            const r = el.getBoundingClientRect();
            const cs = getComputedStyle(el);
            const left = Math.max(0, r.left);
            const top = Math.max(0, r.top);
            const w = Math.max(0, Math.min(window.innerWidth, r.right) - left);
            const h = Math.max(0, Math.min(window.innerHeight, r.bottom) - top);
            const shown = cs.display !== "none" && cs.visibility !== "hidden" && Number(cs.opacity) > 0;
            return { left, top, width: w, height: h, area: shown ? w * h : 0 };
          })
          .filter((v) => v.width >= 240 && v.height >= 135)
          .sort((a, b) => b.area - a.area)[0];
        if (!best) return null;
        return { ...best, vw: window.innerWidth, vh: window.innerHeight };
      }
    });
    return result?.result || null;
  } catch {
    return null;
  }
}

async function cropDataURL(dataURL, box) {
  const blob = await (await fetch(dataURL)).blob();
  const bitmap = await createImageBitmap(blob);
  const sx = bitmap.width / Math.max(box.vw, 1);
  const sy = bitmap.height / Math.max(box.vh, 1);
  const x = Math.max(0, Math.round(box.left * sx));
  const y = Math.max(0, Math.round(box.top * sy));
  const w = Math.min(bitmap.width - x, Math.round(box.width * sx));
  const h = Math.min(bitmap.height - y, Math.round(box.height * sy));
  if (w < 240 || h < 135) return dataURL;
  const canvas = document.createElement("canvas");
  canvas.width = w;
  canvas.height = h;
  canvas.getContext("2d").drawImage(bitmap, x, y, w, h, 0, 0, w, h);
  return canvas.toDataURL("image/png");
}

captureActivePage();
