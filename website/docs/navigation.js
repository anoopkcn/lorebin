const contents = document.querySelector(".contents");
const menu = contents?.querySelector("nav");
const contentsSummary = contents?.querySelector("summary");
const currentSection = contentsSummary?.querySelector("span");
const article = document.querySelector("article");
const mobile = matchMedia("(max-width: 920px)");
const entries = menu
  ? [...menu.querySelectorAll("a")]
      .map(link => ({ link, heading: document.getElementById(link.hash.slice(1)) }))
      .filter(entry => entry.heading)
  : [];
const toggle = document.querySelector(".reference-intro button");
const commands = [...document.querySelectorAll('details[id^="cmd-"]')];
const root = document.documentElement;
let active;
let pinnedTarget = Boolean(location.hash);
let frame = 0;
let pendingScroll = false;
let pendingSync = false;

function showActiveLink() {
  if (!contents?.open || !menu || !active || !menu.clientHeight) return;
  const box = menu.getBoundingClientRect();
  const edge = parseFloat(getComputedStyle(menu).scrollPaddingTop) || 0;
  const viewTop = box.top + edge;
  const viewBottom = box.bottom - edge;
  const { top, bottom } = active.getBoundingClientRect();
  if (bottom > viewBottom) {
    menu.scrollTop += bottom - viewBottom;
    return;
  }
  if (top >= viewTop) return;
  const group = active.previousElementSibling;
  const start = group?.matches("p") ? group : active;
  const startTop = start.getBoundingClientRect().top;
  const fits = bottom - startTop <= viewBottom - viewTop;
  menu.scrollTop += (fits ? startTop : top) - viewTop;
}

function highlight(forceShow = false) {
  if (!entries.length) return;
  const style = getComputedStyle(root);
  const top = parseFloat(style.scrollPaddingTop) || 0;
  let line = top + 2.5 * (parseFloat(style.fontSize) || 16);
  const atBottom = scrollY + innerHeight >= root.scrollHeight - 1;
  if (atBottom) {
    const target = pinnedTarget
      ? document.querySelector("article :target")?.getBoundingClientRect().top
      : undefined;
    line = target >= top - 1 ? Math.max(line, target) : innerHeight;
  } else if (document.readyState === "complete") {
    pinnedTarget = false;
  }
  let current = entries[0];
  for (let i = 1; i < entries.length; i++) {
    if (entries[i].heading.getBoundingClientRect().top > line) break;
    current = entries[i];
  }
  const link = current.link;
  if (link === active) {
    if (forceShow) showActiveLink();
    return;
  }
  active?.removeAttribute("aria-current");
  active = link;
  active.setAttribute("aria-current", "location");
  if (currentSection) currentSection.textContent = link.textContent;
  showActiveLink();
}

function syncToggle() {
  if (!toggle) return;
  const allOpen = commands.every(item => item.open);
  toggle.textContent = allOpen ? "Collapse all" : "Expand all";
  toggle.setAttribute("aria-expanded", String(allOpen));
}

function flush() {
  frame = 0;
  const doSync = pendingSync;
  const doScroll = pendingScroll;
  pendingSync = false;
  pendingScroll = false;
  if (doSync) syncToggle();
  highlight(doScroll);
}

function schedule({ scroll = false, sync = false } = {}) {
  if (scroll) pendingScroll = true;
  if (sync) pendingSync = true;
  if (frame) return;
  frame = requestAnimationFrame(flush);
}

function cancelScheduled() {
  if (!frame) return;
  cancelAnimationFrame(frame);
  frame = 0;
  pendingScroll = false;
  pendingSync = false;
}

function openCommand(fromHashChange = false) {
  const id = location.hash.slice(1);
  const command = id ? document.getElementById(id) : null;
  if (command instanceof HTMLDetailsElement && !command.open) {
    command.open = true;
    if (fromHashChange) command.scrollIntoView();
  }
  if (fromHashChange) pinnedTarget = Boolean(id);
  cancelScheduled();
  syncToggle();
  highlight(true);
}

if (toggle && commands.length) {
  toggle.hidden = false;
  toggle.onclick = () => {
    const open = !commands.every(item => item.open);
    for (const item of commands) item.open = open;
    syncToggle();
    schedule();
  };
}

if (article) {
  article.addEventListener("toggle", event => {
    if (event.target instanceof HTMLDetailsElement) {
      schedule({ sync: event.target.id.startsWith("cmd-") });
    }
  }, true);
}

if (contents) {
  contents.open = !mobile.matches;
  mobile.addEventListener("change", () => {
    contents.open = !mobile.matches;
  });
  contents.addEventListener("toggle", showActiveLink);
  contents.addEventListener("keydown", event => {
    if (event.key === "Escape" && mobile.matches && contents.open) {
      contents.open = false;
      contentsSummary?.focus({ preventScroll: true });
    }
  });
}

document.addEventListener("click", event => {
  const target = event.target instanceof Element ? event.target : null;
  if (!target) return;
  if (
    !event.defaultPrevented &&
    event.button === 0 &&
    !event.metaKey &&
    !event.ctrlKey &&
    !event.shiftKey &&
    !event.altKey
  ) {
    const hashLink = target.closest('a[href^="#"]');
    if (hashLink) {
      const id = hashLink.hash.slice(1);
      if (id) {
        pinnedTarget = true;
        const command = document.getElementById(id);
        if (command instanceof HTMLDetailsElement && !command.open) {
          command.open = true;
          syncToggle();
        }
        if (hashLink.hash === location.hash) {
          schedule({ scroll: true });
        }
      }
    }
  }
  if (mobile.matches && contents?.open && (!target.closest(".contents") || target.closest(".contents a"))) {
    contents.open = false;
  }
});

window.addEventListener("hashchange", () => openCommand(true));
window.addEventListener("scroll", () => schedule(), { passive: true });
window.addEventListener("resize", () => schedule({ scroll: true }), { passive: true });
window.addEventListener("load", () => schedule({ scroll: true }));
window.addEventListener("pageshow", event => {
  if (!event.persisted) return;
  if (contents) contents.open = !mobile.matches;
  schedule({ scroll: true });
});
document.fonts?.ready.then(() => schedule({ scroll: true }));
openCommand();
