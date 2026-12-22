"""Download pinned Linux wheels for Glue into vendor/wheels, on Linux or Windows."""
from pathlib import Path
import subprocess
import sys
root = Path(__file__).resolve().parents[1]
dst = root / "vendor/wheels"
dst.mkdir(parents=True, exist_ok=True)
for v in ("39", "311"):
    subprocess.run([sys.executable, "-m", "pip", "download", "--only-binary=:all:",
        "--no-deps", "--platform", "manylinux2014_x86_64", "--implementation", "cp",
        "--python-version", v, "--abi", "cp"+v, "--dest", str(dst),
        "psycopg2-binary==2.9.10"], check=True)
for v in ("39", "311"):
    expected = dst / f"psycopg2_binary-2.9.10-cp{v}-cp{v}-manylinux_2_17_x86_64.manylinux2014_x86_64.whl"
    if not expected.is_file():
        raise RuntimeError(f"Expected wheel missing: {expected.name}")
