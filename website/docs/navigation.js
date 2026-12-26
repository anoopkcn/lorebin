const contents = document.querySelector(".contents");
const summary = contents.querySelector("summary");
const currentSection = summary.querySelector("span");
const menu = contents.querySelector("nav");
const sections = [...menu.querySelectorAll("a")].map(link => ({
  link,
  heading: document.getElementById(link.hash.slice(1)),
}));
const mobile = matchMedia("(max-width: 920px)");
let active;

function showActiveLink() {
  if (!contents.open || !active) return;
  const box = menu.getBoundingClientRect();
  const { top, bottom } = active.getBoundingClientRect();
  const padding = parseFloat(getComputedStyle(menu).scrollPaddingTop);
  if (bottom > box.bottom - padding) {
    menu.scrollTop += bottom - box.bottom + padding;
  } else if (top < box.top + padding) {
    const item = active.parentElement;
    const group = item.parentElement.previousElementSibling;
    const start = group && !item.previousElementSibling ? group.getBoundingClientRect().top : top;
    menu.scrollTop += start - box.top - padding;
  }
}

function highlight() {
  const offset = parseFloat(getComputedStyle(document.documentElement).scrollPaddingTop);
  const atEnd = scrollY + innerHeight >= document.documentElement.scrollHeight - 1;
  const line = atEnd ? innerHeight : offset + 40;
  const section = sections.findLast(({ heading }) => heading.getBoundingClientRect().top <= line);
  const link = (section ?? sections[0]).link;
  if (active === link) return;
  active?.removeAttribute("aria-current");
  active = link;
  active.setAttribute("aria-current", "location");
  currentSection.textContent = active.textContent;
  showActiveLink();
}

function syncMenu() {
  contents.open = !mobile.matches;
}

function openLinkedDetails() {
  const target = document.getElementById(location.hash.slice(1));
  if (target instanceof HTMLDetailsElement) target.open = true;
}

contents.addEventListener("toggle", showActiveLink);
contents.addEventListener("keydown", event => {
  if (event.key === "Escape" && mobile.matches && contents.open) {
    contents.open = false;
    summary.focus({ preventScroll: true });
  }
});
document.addEventListener("click", event => {
  if (mobile.matches && !summary.contains(event.target)) contents.open = false;
});
mobile.addEventListener("change", syncMenu);
window.addEventListener("hashchange", openLinkedDetails);
window.addEventListener("scroll", highlight, { passive: true });
window.addEventListener("resize", () => {
  highlight();
  showActiveLink();
});
window.addEventListener("pageshow", highlight);
document.fonts.ready.then(highlight);
syncMenu();
openLinkedDetails();
