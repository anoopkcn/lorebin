const systemDark = matchMedia("(prefers-color-scheme: dark)");
const root = document.documentElement;

const icons = {
  moon: '<svg aria-hidden="true" viewBox="0 0 24 24"><path d="M21 13A9 9 0 0 1 11 3a9 9 0 1 0 10 10Z"/></svg>',
  sun: '<svg aria-hidden="true" viewBox="0 0 24 24"><circle cx="12" cy="12" r="4"/><path d="M12 1v2m0 18v2M1 12h2m18 0h2M4.2 4.2l1.5 1.5m12.6 12.6 1.5 1.5m0-15.6-1.5 1.5M5.7 18.3l-1.5 1.5"/></svg>',
  copy: '<svg aria-hidden="true" viewBox="0 0 24 24"><rect x="8" y="8" width="12" height="13" rx="2"/><path d="M5 16h-.5A1.5 1.5 0 0 1 3 14.5V5a2 2 0 0 1 2-2h10a1.5 1.5 0 0 1 1.5 1.5V5"/></svg>',
  check: '<svg aria-hidden="true" viewBox="0 0 24 24"><path d="m4 12 5 5L20 6"/></svg>',
};

function systemTheme() {
  return systemDark.matches ? "dark" : "light";
}

function preferredTheme() {
  try {
    const saved = localStorage.getItem("theme");
    if (saved === "light" || saved === "dark") return saved;
  } catch {}
  return systemTheme();
}

root.style.colorScheme = preferredTheme();

const favicon = document.querySelector('link[rel="icon"]');
const lightIcon = favicon.href;
const darkIcon = new URL("lorebin-dark.svg", lightIcon).href;

function applyFavicon() {
  favicon.href = systemDark.matches ? darkIcon : lightIcon;
}

systemDark.addEventListener("change", applyFavicon);
applyFavicon();

function setupTheme() {
  const button = document.querySelector(".theme");
  function apply(theme) {
    root.style.colorScheme = theme;
    button.innerHTML = theme === "dark" ? icons.sun : icons.moon;
    button.ariaLabel = theme === "dark" ? "Switch to light mode" : "Switch to dark mode";
  }
  function refresh() {
    apply(preferredTheme());
  }
  button.onclick = () => {
    const theme = root.style.colorScheme === "dark" ? "light" : "dark";
    apply(theme);
    try {
      if (theme === systemTheme()) localStorage.removeItem("theme");
      else localStorage.setItem("theme", theme);
    } catch {}
  };
  systemDark.addEventListener("change", refresh);
  window.addEventListener("storage", refresh);
  window.addEventListener("pageshow", event => {
    if (event.persisted) refresh();
  });
  apply(root.style.colorScheme);
  button.hidden = false;
}

function setupCopy() {
  const status = document.createElement("span");
  status.className = "hidden";
  status.setAttribute("role", "status");
  document.body.append(status);
  let active;
  let timer;

  function reset() {
    clearTimeout(timer);
    if (active) active.innerHTML = icons.copy;
    active = null;
    status.textContent = "";
  }

  for (const code of document.querySelectorAll(".commands code")) {
    const button = document.createElement("button");
    button.innerHTML = icons.copy;
    button.title = button.ariaLabel = code.textContent.includes("\n") ? "Copy commands" : "Copy command";
    button.onclick = async () => {
      reset();
      active = button;
      try {
        await navigator.clipboard.writeText(code.textContent);
        if (active !== button) return;
        button.innerHTML = icons.check;
        status.textContent = "Copied to clipboard";
      } catch {
        if (active !== button) return;
        window.getSelection().selectAllChildren(code);
        status.textContent = "Selected to copy manually";
      }
      timer = setTimeout(reset, 2500);
    };
    code.after(button);
  }
}

document.addEventListener("DOMContentLoaded", () => {
  setupTheme();
  setupCopy();
});
