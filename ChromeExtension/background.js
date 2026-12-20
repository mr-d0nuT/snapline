const HOST_NAME = "app.snapline.capture";

chrome.runtime.onInstalled.addListener(async () => {
  await chrome.contextMenus.removeAll();
  chrome.contextMenus.create({
    id: "snapline-hang-link",
    title: "Hang link on Snapline",
    contexts: ["link"],
    targetUrlPatterns: ["http://*/*", "https://*/*"]
  });
});

chrome.contextMenus.onClicked.addListener(async (info, tab) => {
  if (info.menuItemId !== "snapline-hang-link" || !info.linkUrl) return;
  try {
    const parsed = new URL(info.linkUrl);
    if (!["http:", "https:"].includes(parsed.protocol)) return;
    const reply = await chrome.runtime.sendNativeMessage(HOST_NAME, {
      title: parsed.hostname,
      url: parsed.href
    });
    if (!reply?.ok) throw new Error(reply?.error || "Failed to hang link");
    await setBadge(tab?.id, "✓", "#0ea5e9", "Sent to Snapline");
  } catch (err) {
    await setBadge(tab?.id, "!", "#ef4444", "Connect Chrome inside Snapline first");
  }
});

async function setBadge(tabId, text, color, title) {
  if (tabId == null) return;
  await chrome.action.setBadgeText({ text, tabId });
  await chrome.action.setBadgeBackgroundColor({ color, tabId });
  await chrome.action.setTitle({ title, tabId });
}
