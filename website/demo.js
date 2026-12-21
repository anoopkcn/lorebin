const examples = document.querySelector(".examples");
const terminal = examples.querySelector(".terminal");
const controls = terminal.querySelector(".playback");
const playButton = controls.querySelector("button");
const showAll = controls.querySelector(".skip");
const slider = controls.querySelector("input");
const clock = controls.querySelector("span");
const reduced = matchMedia("(prefers-reduced-motion: reduce)");
const fps = 25;
const played = new Range();
const output = document.createElement("code");
output.setAttribute("aria-hidden", "true");
let frames, timer, visible, paused, lastFrame;

function record(code) {
  const text = code.textContent;
  const prompt = code.querySelector(".prompt");
  const promptLength = prompt?.textContent.length ?? 0;
  const nodes = document.createTreeWalker(code, NodeFilter.SHOW_TEXT);
  let node = nodes.nextNode();
  let start = 0;
  const frames = prompt ? Array(fps).fill({ node: prompt, offset: prompt.childNodes.length, command: false }) : [];
  for (const { 0: line, index } of text.matchAll(/.+/g)) {
    if (index < promptLength) continue;
    const command = line.startsWith("$ ");
    const stride = command ? (line.length > 60 ? 2 : 1) : prompt ? 6 : line.length;
    for (let i = command ? 2 : 0; i < line.length; i += stride) {
      const offset = index + i;
      while (offset >= start + node.length) {
        start += node.length;
        node = nodes.nextNode();
      }
      const delay = i === 0 ? 4 : i === 2 ? 9 : 1;
      const frame = { node, offset: offset - start, command };
      for (let tick = 0; tick < delay; tick++) frames.push(frame);
      if (i === 0 && node.parentElement.closest("samp")) break;
    }
  }
  return frames;
}

function formatTime(ticks) {
  const seconds = Math.floor(ticks / fps);
  return Math.floor(seconds / 60) + ":" + String(seconds % 60).padStart(2, "0");
}

function render() {
  const frame = frames[slider.valueAsNumber];
  if (frame !== lastFrame) {
    lastFrame = frame;
    showAll.disabled = !frame;
    if (frame) {
      played.setEnd(frame.node, frame.offset);
      output.replaceChildren(played.cloneContents());
      output.classList.toggle("typing", frame.command);
      if (!output.isConnected) played.startContainer.before(output);
    } else {
      output.remove();
      clearInterval(timer);
    }
  }
  const elapsed = formatTime(slider.valueAsNumber) + " / " + formatTime(frames.length);
  const label = !frame ? "Replay" : paused ? "Play" : "Pause";
  if (clock.textContent !== elapsed) {
    clock.textContent = elapsed;
    slider.setAttribute("aria-valuetext", elapsed);
  }
  if (playButton.ariaLabel !== label) playButton.ariaLabel = label;
  slider.style.setProperty("--progress", slider.valueAsNumber / frames.length * 100 + "%");
}

function play() {
  clearInterval(timer);
  render();
  if (visible && !paused && slider.valueAsNumber < frames.length) {
    timer = setInterval(() => {
      slider.stepUp();
      render();
    }, 1000 / fps);
  }
}

function select() {
  output.remove();
  controls.hidden = reduced.matches;
  if (reduced.matches) {
    clearInterval(timer);
    return;
  }
  const example = examples.querySelector('input[name="example"]:checked').value;
  const role = terminal.querySelector('input[name="role"]:checked').value;
  const code = terminal.querySelector(`pre.${example}.${role} code`);
  played.selectNodeContents(code);
  frames = record(code);
  slider.max = frames.length;
  slider.value = 0;
  paused = false;
  play();
}

reduced.onchange = select;
select();
new IntersectionObserver(([entry]) => {
  visible = entry.intersectionRatio >= .25;
  if (!controls.hidden) play();
}, { threshold: .25 }).observe(terminal);

examples.addEventListener("change", event => {
  if (event.target.matches('input[type="radio"]')) select();
});
playButton.onclick = () => {
  if (slider.valueAsNumber === frames.length) {
    slider.value = 0;
    paused = false;
  } else {
    paused = !paused;
  }
  play();
};
showAll.onclick = () => {
  slider.value = slider.max;
  playButton.focus({ preventScroll: true });
  play();
};
slider.oninput = () => {
  paused = true;
  play();
};
