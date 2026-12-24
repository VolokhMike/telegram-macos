import sys
from pathlib import Path

root, cache = Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve()
sys.path.insert(0, str(root / "tools/portable-client"))
from generated import generated_sources

cache.mkdir(parents=True, exist_ok=True)
print(generated_sources(root / "submodules/telegram-ios", cache))
