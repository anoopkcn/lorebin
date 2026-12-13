const blocks = document.querySelectorAll(".install-command");
if (blocks.length) {
  const status = document.createElement("span");
  status.className = "hidden";
  status.setAttribute("role", "status");
  document.body.append(status);
  for (const block of blocks) {
    const code = block.querySelector("code");
    const button = document.createElement("button");
    button.type = "button";
    button.textContent = "Copy";
    button.title = code.textContent.includes("\n") ? "Copy commands" : "Copy command";
    let reset;
    button.onclick = async () => {
      try {
        await navigator.clipboard.writeText(code.textContent);
        button.textContent = "Copied";
        status.textContent = "Copied to clipboard";
      } catch {
        window.getSelection().selectAllChildren(code);
        button.textContent = "Copy manually";
        status.textContent = "Selected to copy manually";
      }
      clearTimeout(reset);
      reset = setTimeout(() => {
        button.textContent = "Copy";
        status.textContent = "";
      }, 2500);
    };
    block.append(button);
  }
}
