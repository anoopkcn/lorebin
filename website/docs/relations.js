const picker = document.querySelector(".relation-picker");
const [source, target] = picker.querySelectorAll("select");
const reverse = picker.querySelector("button");
const verb = picker.querySelector("strong");
const example = picker.querySelector("output");
const matrix = document.querySelector(".matrix");
const rows = matrix.querySelector("tbody").rows;

for (const row of rows) source.add(new Option(row.cells[0].textContent));
for (const cell of matrix.querySelectorAll("thead th:not(:first-child)")) {
  target.add(new Option(cell.textContent));
}
source.value = "Rule";
target.value = "Fact";

function showRelation() {
  const row = rows[source.selectedIndex];
  const cell = row.cells[target.selectedIndex + 1];
  matrix.querySelector(".selected")?.classList.remove("selected");
  cell.classList.add("selected");
  matrix.scrollLeft = cell.offsetLeft - row.cells[0].offsetWidth;
  verb.textContent = cell.textContent;
  example.value = cell.dataset.example;
  reverse.disabled = source.value === target.value;
}

picker.onchange = showRelation;
reverse.onclick = () => {
  [source.value, target.value] = [target.value, source.value];
  showRelation();
};
showRelation();
picker.hidden = false;
