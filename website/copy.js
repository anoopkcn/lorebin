const blocks = document.querySelectorAll(".commands");
if (blocks.length) {
  const status = document.createElement("span");
  status.className = "hidden";
  status.setAttribute("role", "status");
  document.body.append(status);
  let active;
  let reset;

  function clearFeedback() {
    clearTimeout(reset);
    if (active) active.textContent = "Copy";
    active = null;
    status.textContent = "";
  }

  for (const block of blocks) {
    const code = block.querySelector("code");
    const button = document.createElement("button");
    button.type = "button";
    button.textContent = "Copy";
    button.title = code.textContent.includes("\n") ? "Copy commands" : "Copy command";
    button.onclick = async () => {
      clearFeedback();
      active = button;
      try {
        await navigator.clipboard.writeText(code.textContent);
        if (active !== button) return;
        button.textContent = "Copied";
        status.textContent = "Copied to clipboard";
      } catch {
        if (active !== button) return;
        window.getSelection().selectAllChildren(code);
        button.textContent = "Copy manually";
        status.textContent = "Selected to copy manually";
      }
      reset = setTimeout(clearFeedback, 2500);
    };
    block.append(button);
  }
}
