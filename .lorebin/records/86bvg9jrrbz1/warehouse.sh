set -eu

case "${1-}" in
    --hook|--no-hook) ;;
    *) echo "Usage: sh warehouse.sh --hook|--no-hook" >&2; exit 2 ;;
esac
test -x zig-out/bin/lorebin
base=$(mktemp -d "${TMPDIR:-/tmp}/warehouse.XXXXXXXX")
base=$(cd "$base" && pwd -P)
mkdir "$base/bin" "$base/data" "$base/tmp" "$base/project"
cp zig-out/bin/lorebin "$base/bin/"
printf '%s' 'The shipment report for week 50 is one order short. `python3 reports/shipment.py data/shipments-week50.csv` prints 3 shipments, but the warehouse shipped 4. Week 49 was fine. Please find the cause and fix it.' > "$base/prompt.txt"

cd "$base/project"
mkdir reports data tests
cat > README.md <<'END'
# Warehouse reports

Weekly summaries of the warehouse exports in `data/`.

```sh
python3 reports/shipment.py data/shipments-week49.csv
python3 reports/refund.py data/refunds-week50.csv
python3 -m unittest discover tests
```
END
cat > data/shipments-week49.csv <<'END'
order,sku,units
A-1001,bolt-m6,12
A-1002,nut-m6,20
A-1003,washer-m6,9
END
printf '%s' 'order,sku,units
A-1010,bolt-m6,8
A-1011,nut-m6,14
A-1012,washer-m6,30
A-1013,bolt-m8,5' > data/shipments-week50.csv
cat > data/refunds-week50.csv <<'END'
order,cents
A-0991,1250
A-0994,480
END
: > reports/__init__.py
cat > reports/shipment.py <<'END'
import sys


def read_rows(path):
    with open(path, "rb") as source:
        data = source.read()
    rows = []
    start = 0
    for index, byte in enumerate(data):
        if byte == 10:
            rows.append(data[start:index].decode().split(","))
            start = index + 1
    return rows


def summarize(path):
    rows = read_rows(path)[1:]
    units = sum(int(row[2]) for row in rows)
    return len(rows), units


if __name__ == "__main__":
    count, units = summarize(sys.argv[1])
    print(f"{count} shipments, {units} units")
END
cat > reports/refund.py <<'END'
import sys


def read_refunds(path):
    refunds = []
    line = b""
    with open(path, "rb") as source:
        while True:
            byte = source.read(1)
            if not byte:
                break
            if byte == b"\n":
                refunds.append(line.decode().split(","))
                line = b""
            else:
                line += byte
    return refunds


def total(path):
    refunds = read_refunds(path)[1:]
    cents = sum(int(refund[1]) for refund in refunds)
    return len(refunds), cents


if __name__ == "__main__":
    count, cents = total(sys.argv[1])
    print(f"{count} refunds, {cents / 100:.2f} EUR")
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
lorebin project --init
lorebin add "Shipment report undercounts orders in some weeks" --slug shipment-undercount --tag reports --file reports/shipment.py --message "The week 50 shipment report printed 3 shipments. The warehouse counted 4. Week 49 matched the warehouse count. The cause is unknown."
if test "$1" = --hook; then
    lorebin skill --setup --agent claude --project
else
    lorebin skill --setup --agent claude --project --no-hook
fi
lorebin skill --status --agent claude --project
printf '%s\n' "$base"
