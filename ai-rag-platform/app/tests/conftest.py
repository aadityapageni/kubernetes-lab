import sys
from pathlib import Path

LAB_ROOT = Path(__file__).resolve().parents[2]
for extra_path in (LAB_ROOT / "app", LAB_ROOT / "scripts"):
    path_str = str(extra_path)
    if path_str not in sys.path:
        sys.path.insert(0, path_str)
