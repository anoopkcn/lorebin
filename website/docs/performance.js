const plot = document.querySelector(".search-plot");
const chart = plot.querySelector("svg");
const table = document.getElementById("search-times");
const rows = [...table.tBodies[0].rows];
const sizes = rows.map(row => row.cells[0].textContent);
const ticks = [2, 5, 10, 20, 50, 100, 200, 500];
const series = [...table.tHead.rows[0].cells].slice(1).map((cell, index) => {
  const button = document.createElement("button");
  button.type = "button";
  button.textContent = cell.textContent;
  button.setAttribute("aria-pressed", "false");
  button.onclick = () => {
    const show = button.getAttribute("aria-pressed") === "false";
    for (const item of series) {
      item.button.setAttribute("aria-pressed", show && item.button === button);
    }
    draw();
  };
  plot.querySelector("div").append(button);
  const times = rows.map(row => Number(row.cells[index + 1].textContent));
  return { button, times };
});

function add(parent, name, attrs, text) {
  const node = document.createElementNS(chart.namespaceURI, name);
  for (const [key, value] of Object.entries(attrs)) node.setAttribute(key, value);
  if (text !== undefined) node.textContent = text;
  parent.append(node);
  return node;
}

function draw() {
  const width = chart.clientWidth;
  const height = chart.clientHeight;
  const x = i => 74 + (width - 106) * i / (sizes.length - 1);
  const top = ticks.at(-1);
  const y = time => 18 + (height - 72) * Math.log(top / time) / Math.log(top / ticks[0]);
  const selected = series.find(item => item.button.getAttribute("aria-pressed") === "true");
  chart.replaceChildren();
  for (const tick of ticks) {
    add(chart, "line", { x1: 60, x2: width - 18, y1: y(tick), y2: y(tick) });
    add(chart, "text", { x: 52, y: y(tick) + 4, "text-anchor": "end" }, tick + " ms");
  }
  sizes.forEach((size, i) => add(chart, "text", { x: x(i), y: height - 31 }, size));
  add(chart, "text", { x: (x(0) + x(sizes.length - 1)) / 2, y: height - 7 }, "Records");
  for (const entry of series) {
    const group = add(chart, "g", {
      color: getComputedStyle(entry.button).color,
      opacity: !selected || selected === entry ? 1 : .15
    });
    const points = entry.times.map((time, i) => [x(i), y(time)]);
    add(group, "polyline", { points: points.join(" ") });
    points.forEach(([cx, cy], i) => {
      add(group, "circle", { cx, cy, r: 4 });
      if (selected === entry) add(group, "text", { x: cx, y: cy - 11 }, entry.times[i].toFixed(2));
    });
  }
}

plot.hidden = false;
new ResizeObserver(draw).observe(chart);
