"""M4 only. Extend the existing disposable harness, never an external URL."""
import argparse
import base64
import os
import subprocess
from contextlib import contextmanager
from pathlib import Path
import secrets
import shutil
import tempfile
from unittest.mock import patch

import isolated


def main():
    cli = argparse.ArgumentParser()
    cli.add_argument("--mysql-bin", type=Path, required=True)
    cli.add_argument("--php", type=Path, required=True)
    cli.add_argument("--unavailable", action="store_true")
    cli.add_argument("--flutter", type=Path)
    args = cli.parse_args()
    if args.flutter and args.unavailable:
        cli.error("capture requires the normal fake profile")
    php = args.php.resolve(strict=True)
    mysql = args.mysql_bin.resolve(strict=True)
    start = isolated.server
    with tempfile.TemporaryDirectory(prefix="m4-doc-") as tmp:
        root = Path(tmp).resolve()
        web = root / "app/web_preview_local/legal"

        @contextmanager
        def fixture(command, cwd, env, port, log):
            # Keep the original database and server lifecycle and all network guards.
            if "-S" in command:
                if (isolated.HOST != "127.0.0.1" or Path(cwd).resolve() != root / "app"
                        or env["USTANOMI_ENV"] != "test"
                        or env["USTANOMI_PAYMENT_PROVIDER"] != "fake"
                        or env["USTANOMI_SMS_PROVIDER"] != "fake"
                        or env["DB_HOST"] != isolated.HOST
                        or env["E2E_BASE"] != f"http://127.0.0.1:{port}"
                        or not env["DB_NAME"].startswith("ustanomi_e2e_")
                        or "USTANOMI_PAYOUT_KEY" in env):
                    raise RuntimeError("unexpected profile")
                shutil.copytree(isolated.ROOT / "legal", web)
                if args.unavailable:
                    env["E2E_EXPECT_UNAVAILABLE"] = "1"
                else:
                    env["USTANOMI_PAYOUT_KEY"] = base64.b64encode(secrets.token_bytes(32)).decode("ascii")
            with start(command, cwd, env, port, log) as process:
                yield process

        with patch.object(isolated, "server", fixture):
            isolated.run(root, php, mysql, ["payout_documents"])
        if args.flutter:
            # Replay the synthetic envelopes only after the loopback services have stopped.
            sample = (root / "profile-sample.json").resolve(strict=True)
            env = dict(os.environ, M4_PROFILE_SAMPLE=str(sample))
            cmd = [str(args.flutter.resolve(strict=True)), "test", "--no-pub", "-r", "expanded",
                   "--dart-define=M4_PROFILE_REPLAY=true", "test/ust150_m4_test.dart"]
            print("Flutter replay:", *cmd, flush=True)
            subprocess.run(cmd, check=True, cwd=isolated.ROOT / "flutter_app", env=env, timeout=180)


if __name__ == "__main__":
    main()
