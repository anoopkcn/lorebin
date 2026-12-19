function storedTheme() {
  try {
    const theme = localStorage.getItem("theme");
    return theme === "light" || theme === "dark" ? theme : "system";
  } catch {
    return "system";
  }
}

function applyTheme(theme) {
  document.documentElement.dataset.theme = theme;
  const choice = document.querySelector(`.theme [value="${theme}"]`);
  if (choice) choice.checked = true;
}

applyTheme(storedTheme());
document.addEventListener("readystatechange", () => applyTheme(storedTheme()), { once: true });
document.addEventListener("change", event => {
  if (!event.target.matches(".theme input")) return;
  const theme = event.target.value;
  try {
    if (theme === "system") localStorage.removeItem("theme");
    else localStorage.setItem("theme", theme);
  } catch {}
  applyTheme(theme);
});
window.addEventListener("storage", () => applyTheme(storedTheme()));
window.addEventListener("pageshow", event => {
  if (event.persisted) applyTheme(storedTheme());
});
