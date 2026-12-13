const contents = document.querySelector(".contents");
const menu = contents.querySelector("nav");
const mobile = matchMedia("(max-width: 760px)");
const links = [...menu.querySelectorAll("a")];
const headings = links.map(link => document.getElementById(link.hash.slice(1)));
const toggle = document.querySelector(".reference-intro button");
const commands = [...document.querySelectorAll('details[id^="cmd-"]')];
let active;

function showActiveLink() {
  const box = menu.getBoundingClientRect();
  const item = active.getBoundingClientRect();
  if (item.top < box.top || item.bottom > box.bottom) {
    menu.scrollTop += item.top - box.top - box.height / 2;
  }
}

function highlight() {
  const style = getComputedStyle(document.documentElement);
  const top = parseFloat(style.scrollPaddingTop);
  let line = top + 2.5 * parseFloat(style.fontSize);
  if (scrollY + innerHeight >= document.documentElement.scrollHeight - 1) {
    const target = document.querySelector("article :target")?.getBoundingClientRect().top;
    line = target >= top ? target : innerHeight;
  }
  const index = headings.findLastIndex(heading => heading.getBoundingClientRect().top <= line);
  const link = links[Math.max(index, 0)];
  if (link === active) return;
  active?.removeAttribute("aria-current");
  active = link;
  active.setAttribute("aria-current", "location");
  if (contents.open) showActiveLink();
}

function syncToggle() {
  if (!toggle) return;
  const allOpen = commands.every(item => item.open);
  toggle.textContent = allOpen ? "Collapse all" : "Expand all";
  toggle.setAttribute("aria-expanded", String(allOpen));
}

function openCommand() {
  const command = document.getElementById(location.hash.slice(1));
  if (command instanceof HTMLDetailsElement) command.open = true;
  syncToggle();
  highlight();
}

if (toggle && commands.length) {
  toggle.hidden = false;
  toggle.onclick = () => {
    const open = !commands.every(item => item.open);
    for (const item of commands) item.open = open;
    syncToggle();
  };
  for (const item of commands) item.addEventListener("toggle", syncToggle);
}

contents.open = !mobile.matches;
mobile.onchange = () => { contents.open = !mobile.matches; };
contents.ontoggle = () => { if (contents.open) showActiveLink(); };
document.addEventListener("click", event => {
  if (mobile.matches && !event.target.closest(".contents summary")) contents.open = false;
});
contents.addEventListener("keydown", event => {
  if (event.key === "Escape" && mobile.matches) {
    contents.open = false;
    contents.querySelector("summary").focus();
  }
});
window.addEventListener("hashchange", openCommand);
window.addEventListener("scroll", highlight);
window.addEventListener("resize", highlight);
openCommand();
