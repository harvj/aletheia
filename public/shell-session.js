"use strict";

const disclosure = document.querySelector(".shell-session");
const opener = disclosure.querySelector("summary");
const group = disclosure.querySelector(".shell-applications");
const destinations = group.querySelector("ul");
const context = disclosure.dataset.context;
const sessions = typeof BroadcastChannel === "function" ? new BroadcastChannel("continuum-session") : null;
let pending;
let expiry;
let expiresAt = 0;
let suspended = false;
const iconIds = new Set(["muzeum", "remote-gaming", "remote-gaming-development", "continuum", "continuum-engine"]);

function clearDestinations() {
  clearTimeout(expiry);
  expiresAt = 0;
  if (destinations.contains(document.activeElement)) opener.focus();
  group.hidden = true;
  destinations.replaceChildren();
}

async function refreshDestinations() {
  if (pending || suspended || document.hidden) return;
  const request = new AbortController();
  pending = request;
  const started = performance.now();
  const timeout = setTimeout(() => request.abort(), 12000);

  try {
    const response = await fetch("/shell/destinations", {
      cache: "no-store", mode: "same-origin", redirect: "error",
      headers: { "X-Continuum-Shell": context }, signal: request.signal
    });
    if (request !== pending) return;
    if (response.status === 401) {
      clearDestinations();
      window.location.reload();
      return;
    }
    if (response.status !== 200) {
      clearDestinations();
      return;
    }
    const result = await response.json();
    if (request !== pending || request.signal.aborted) return;
    const remaining = Math.min(result.ttl_ms, 60000) - (performance.now() - started);
    if (!(remaining > 0) || !Array.isArray(result.destinations) || !result.destinations.length) {
      clearDestinations();
      return;
    }
    disclosure.querySelector(".shell-session-name").textContent = result.username;
    const items = result.destinations.map(destination => {
      const item = document.createElement("li");
      const link = document.createElement("a");
      const url = new URL(destination.canonical_url);
      if (url.protocol !== "https:" || typeof destination.name !== "string") throw new Error("Invalid destination");
      if (destination.entry_url) {
        const entry = new URL(destination.entry_url);
        if (entry.href !== url.href + "login") throw new Error("Invalid authenticated entry");
        link.href = entry.href;
      } else {
        link.href = url.href;
      }
      if (iconIds.has(destination.id)) {
        const icon = document.createElement("img");
        icon.className = "shell-application-icon";
        icon.alt = "";
        icon.src = "/identity/application-icons/" + destination.id + ".svg";
        icon.addEventListener("error", () => icon.remove(), {once:true});
        link.append(icon);
      }
      link.append(document.createTextNode(destination.id === "remote-gaming" ? "Remote Gaming" : destination.name));
      item.append(link);
      return item;
    });
    const existing = [...destinations.querySelectorAll("a")];
    if (existing.length !== items.length || existing.some((link, index) =>
      link.href !== items[index].firstChild.href || link.textContent !== items[index].textContent)) {
      if (destinations.contains(document.activeElement)) opener.focus();
      destinations.replaceChildren(...items);
    }
    group.hidden = false;
    expiresAt = performance.now() + remaining;
    clearTimeout(expiry);
    expiry = setTimeout(clearDestinations, remaining);
  } catch {
    // A transport failure cannot extend the validated snapshot.
  } finally {
    clearTimeout(timeout);
    if (pending === request) pending = null;
  }
}

function closeDisclosure() {
  if (!disclosure.open) return;
  if (disclosure.contains(document.activeElement)) opener.focus();
  disclosure.open = false;
}

disclosure.addEventListener("toggle", () => {
  if (!disclosure.open) return;
  if (expiresAt <= performance.now()) clearDestinations();
  const start = performance.now();
  requestAnimationFrame(() => {
    if (disclosure.open) performance.measure("shell-account:open-to-visible", {start});
  });
});
function blockExpiredDestination(event) {
  if (expiresAt > performance.now()) return;
  event.preventDefault();
  clearDestinations();
}
group.addEventListener("click", blockExpiredDestination);
group.addEventListener("auxclick", blockExpiredDestination);
const refreshTimer = setInterval(refreshDestinations, 15000);
refreshDestinations();
disclosure.addEventListener("keydown", event => {
  if (event.key === "Escape" && disclosure.open) {
    event.preventDefault();
    closeDisclosure();
  }
});
document.addEventListener("pointerdown", event => {
  if (!disclosure.contains(event.target)) closeDisclosure();
});
document.addEventListener("visibilitychange", () => {
  if (document.hidden) closeDisclosure();
  else refreshDestinations();
});
window.addEventListener("pagehide", () => {
  suspended = true;
  pending?.abort();
  pending = null;
  clearInterval(refreshTimer);
  clearDestinations();
  closeDisclosure();
});
window.addEventListener("pageshow", event => {
  if (event.persisted) window.location.reload();
});

sessions?.addEventListener("message", event => {
  if (event.data !== context) {
    suspended = true;
    pending?.abort();
    pending = null;
    clearDestinations();
    closeDisclosure();
    window.location.reload();
  }
});
sessions?.postMessage(context);
