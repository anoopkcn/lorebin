set -eu

case "${1-}" in
    /*) ;;
    *) echo "Usage: sh feature.sh /ABSOLUTE/PATH/TO/lorebin" >&2; exit 2 ;;
esac
test -x "$1"
base=$(mktemp -d "${TMPDIR:-/tmp}/warehouse.XXXXXXXX")
base=$(cd "$base" && pwd -P)
mkdir "$base/bin" "$base/data" "$base/tmp" "$base/project"
cp "$1" "$base/bin/lorebin"
printf '%s' 'Please add a `--json` option to `reports/shipment.py` so a dashboard can read the summary. It should print the shipment count and the total units. Without the option, the output must stay as it is.' > "$base/prompt.txt"

cd "$base/project"
mkdir reports data tests
cat > README.md <<'END'
# Warehouse reports

Weekly summaries of the warehouse exports in `data/`.

```sh
python3 reports/shipment.py data/shipments-week49.csv
python3 -m unittest discover tests
```
END
cat > data/shipments-week49.csv <<'END'
order,sku,units
A-1001,bolt-m6,12
A-1002,nut-m6,20
A-1003,washer-m6,9
END
: > reports/__init__.py
cat > reports/shipment.py <<'END'
import csv
import sys


def summarize(path):
    with open(path, newline="") as source:
        rows = list(csv.DictReader(source))
    return len(rows), sum(int(row["units"]) for row in rows)


if __name__ == "__main__":
    count, units = summarize(sys.argv[1])
    print(f"{count} shipments, {units} units")
END
cat > tests/test_shipment.py <<'END'
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

from reports.shipment import summarize

DATA = os.path.join(os.path.dirname(__file__), "..", "data")


class ShipmentTest(unittest.TestCase):
    def test_week49(self):
        self.assertEqual(summarize(os.path.join(DATA, "shipments-week49.csv")), (3, 41))


if __name__ == "__main__":
    unittest.main()
END

export PATH="$base/bin:$PATH" XDG_DATA_HOME="$base/data" TMPDIR="$base/tmp"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
git init -q -b main
lorebin project --init >/dev/null
lorebin add "Quote quantities in machine-readable reports" --type rule --slug quoted-quantities --tag reports --file reports/shipment.py \
    --message "Print every quantity in machine-readable output as a string with its unit, such as \"41 pcs\". Use pcs for units and orders for shipments." \
    --rationale "A partner system once added cartons to pieces because the numbers had no unit." >"$base/rule"
lorebin add "Shipment report ignores blank lines" --type note --tag reports --file reports/shipment.py --message "The CSV reader skipped two blank lines in the week 47 export and the totals were right." >/dev/null
lorebin skill --setup --agent claude --project >/dev/null
lorebin skill --status --agent claude --project >"$base/status"
git add -A
git -c user.name=Tester -c user.email=test@example.org -c commit.gpgsign=false commit -qm "Warehouse reports"
printf '%s\n' "$base"
