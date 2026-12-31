"""Run only against a fresh disposable loopback schema with fake providers."""
import argparse
import tempfile
from pathlib import Path

import isolated

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--php", type=Path, required=True)
    parser.add_argument("--mysql-bin", type=Path, required=True)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="m2-kyc-") as work:
        isolated.run(Path(work), args.php.resolve(), args.mysql_bin.resolve(), ["kyc_apply"])
