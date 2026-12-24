import importlib.machinery
import importlib.util
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SYSTEM = {"win32": "Windows", "darwin": "macOS"}.get(sys.platform, "Linux")
loader = importlib.machinery.SourceFileLoader("parsers", str(ROOT / "tools" / "test-linux-parsers"))
parsers = importlib.util.module_from_spec(importlib.util.spec_from_loader("parsers", loader))
loader.exec_module(parsers)
if SYSTEM == "macOS":
    parsers.PLATFORM = "macos"
scratch, lines, bad = Path(tempfile.mkdtemp(prefix="suites")), [], False
for entry in parsers.SUITES:
    if entry["suite"] in sys.argv[1:]:
        _, count, result = parsers.run(entry, scratch, [])
        bad |= result != "passed"
        lines.append(f"{entry['suite']}: {count} tests, {result}")
bad |= len(lines) != len(sys.argv) - 1
text = "%0A".join(lines)
print(f"::{'error' if bad else 'notice'} title=Suites on {SYSTEM}::{text}", flush=True)
sys.exit(int(bad))
