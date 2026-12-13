const contents = document.querySelector(".contents");
const menu = contents?.querySelector("nav");
const article = document.querySelector("article");
const mobile = matchMedia("(max-width: 760px)");
const entries = menu
  ? [...menu.querySelectorAll("a")]
      .map(link => ({ link, heading: document.getElementById(link.hash.slice(1)) }))
      .filter(entry => entry.heading)
  : [];
const toggle = document.querySelector(".reference-intro button");
const commands = [...document.querySelectorAll('details[id^="cmd-"]')];
const root = document.documentElement;
let activeIndex = -1;
let active;
let pinnedTarget = Boolean(location.hash);
let frame = 0;
let pendingHighlight = false;
let pendingScroll = false;
let pendingSync = false;

function showActiveLink() {
  if (!contents?.open || !menu || !active || !menu.clientHeight) return;
  const box = menu.getBoundingClientRect();
  const navStyle = getComputedStyle(menu);
  const padTop = parseFloat(navStyle.paddingTop) || 0;
  const padBottom = parseFloat(navStyle.paddingBottom) || 0;
  let viewTop = box.top + menu.clientTop + padTop;
  let viewBottom = box.top + menu.clientTop + menu.clientHeight - padBottom;
  if (viewBottom <= viewTop) {
    viewTop = box.top + menu.clientTop;
    viewBottom = viewTop + menu.clientHeight;
  }
  const viewHeight = viewBottom - viewTop;
  const parent = active.closest(".branches")?.previousElementSibling ?? active;
  const branch = parent.nextElementSibling;
  const group = parent.previousElementSibling;
  const parentRect = parent.getBoundingClientRect();
  let top = parentRect.top;
  let bottom = branch?.matches(".branches")
    ? branch.getBoundingClientRect().bottom
    : parentRect.bottom;
  if (group?.matches("p")) {
    const groupTop = group.getBoundingClientRect().top;
    if (bottom - groupTop <= viewHeight) top = groupTop;
  }
  if (bottom - top > viewHeight) {
    if (active === parent) {
      menu.scrollTop += parentRect.top - viewTop;
      return;
    }
    ({ top, bottom } = active.getBoundingClientRect());
  }
  if (top < viewTop) menu.scrollTop += top - viewTop;
  else if (bottom > viewBottom) menu.scrollTop += bottom - viewBottom;
}

function findActiveIndex(line) {
  const last = entries.length - 1;
  if (last < 0) return -1;
  let low = 0;
  let high = last;
  if (activeIndex >= 0) {
    if (entries[activeIndex].heading.getBoundingClientRect().top <= line) {
      if (activeIndex === last || entries[activeIndex + 1].heading.getBoundingClientRect().top > line) {
        return activeIndex;
      }
      low = activeIndex + 1;
    } else {
      if (activeIndex === 0) return 0;
      high = activeIndex - 1;
    }
  }
  let result = 0;
  while (low <= high) {
    const mid = (low + high) >> 1;
    if (entries[mid].heading.getBoundingClientRect().top <= line) {
      result = mid;
      low = mid + 1;
    } else {
      high = mid - 1;
    }
  }
  return result;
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
  const index = findActiveIndex(line);
  if (index < 0) return;
  const link = entries[index].link;
  if (link === active) {
    if (forceShow) showActiveLink();
    return;
  }
  active?.removeAttribute("aria-current");
  activeIndex = index;
  active = link;
  active.setAttribute("aria-current", "location");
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
  const doHighlight = pendingHighlight;
  const doScroll = pendingScroll;
  pendingSync = false;
  pendingHighlight = false;
  pendingScroll = false;
  if (doSync) syncToggle();
  if (doHighlight) highlight(doScroll);
}

function schedule({ highlight: h = false, scroll = false, sync = false }) {
  if (h) pendingHighlight = true;
  if (scroll) pendingScroll = true;
  if (sync) pendingSync = true;
  if (frame) return;
  frame = requestAnimationFrame(flush);
}

function cancelScheduled() {
  if (!frame) return;
  cancelAnimationFrame(frame);
  frame = 0;
  pendingHighlight = false;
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
    schedule({ highlight: true });
  };
}

if (article) {
  article.addEventListener("toggle", event => {
    if (event.target instanceof HTMLDetailsElement) {
      schedule({
        highlight: true,
        sync: Boolean(toggle && event.target.id.startsWith("cmd-")),
      });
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
      contents.querySelector("summary")?.focus();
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
          schedule({ highlight: true, scroll: true });
        }
      }
    }
  }
  if (mobile.matches && contents?.open && (!target.closest(".contents") || target.closest(".contents a"))) {
    contents.open = false;
  }
});

window.addEventListener("hashchange", () => openCommand(true));
window.addEventListener("scroll", () => schedule({ highlight: true }), { passive: true });
window.addEventListener("resize", () => schedule({ highlight: true, scroll: true }), { passive: true });
window.addEventListener("load", () => schedule({ highlight: true, scroll: true }));
window.addEventListener("pageshow", event => {
  if (!event.persisted) return;
  if (contents) contents.open = !mobile.matches;
  schedule({ highlight: true, scroll: true });
});
document.fonts?.ready.then(() => schedule({ highlight: true, scroll: true }));
openCommand();
