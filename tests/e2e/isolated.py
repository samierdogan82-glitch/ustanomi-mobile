"""Run the local HTTP scenarios in disposable, loopback-only MySQL and PHP processes."""
import argparse
import base64
import os
import secrets
import shutil
import socket
import subprocess as sp
import tempfile
import time
from contextlib import ExitStack, contextmanager
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HOST = "127.0.0.1"


def free_port():
    with socket.socket() as sock:
        sock.bind((HOST, 0))
        return sock.getsockname()[1]


@contextmanager
def server(command, cwd, env, port, log):
    with log.open("wb") as output:
        proc = sp.Popen(command, cwd=cwd, env=env, stdout=output, stderr=sp.STDOUT)
        try:
            for _ in range(200):
                if proc.poll() is not None:
                    raise RuntimeError(f"{command[0]} exited early")
                try:
                    with socket.create_connection((HOST, port), timeout=0.2):
                        break
                except OSError:
                    time.sleep(0.1)
            else:
                raise TimeoutError(f"Local service on {port} did not start")
            yield proc
        except Exception:
            for line in log.read_text(errors="replace").splitlines()[-20:]:
                if any(k in line.lower() for k in ("error", "exception", "fatal", "warning", "failed")):
                    print(line[:320])
            raise
        finally:
            if proc.poll() is None:
                proc.terminate()
            proc.wait(timeout=15)


def n03_upgrade(mysql, tmp, admin, schema):
    """Prove upgrade behavior on synthetic rows inside the disposable DB."""
    sql = (ROOT / "database/migrations/2027_01_14_n03_auth.sql").read_text(encoding="utf8")
    ddl = sql[sql.index("-- N03. Multiple"):sql.index("START TRANSACTION;")].strip()
    original = schema.decode("utf8").replace("\r\n", "\n")
    assert original.count(ddl) == 1

    def apply(source, *, blocked=False):
        result = sp.run(mysql, input=source.encode("utf8"), cwd=tmp, env=admin, timeout=60,
                        stdout=sp.PIPE, stderr=sp.PIPE, check=False)
        if blocked:
            assert result.returncode and b"3819" in result.stderr, "expected preflight rejection"
        elif result.returncode:
            raise RuntimeError(result.stderr.decode("utf8", errors="replace")[:300])

    apply(original.replace(ddl, "") + """
        INSERT INTO users(email,phone,password_hash,full_name) VALUES
          ('905550000101@phone.ustanomi.invalid','0(555) 000-01-01','!','Legacy OTP'),
          ('review@test.invalid','+905550000101','!','Unproven'),
          ('a@test.invalid','','!','Apple A'), ('b@test.invalid','','!','Apple B'),
          ('gone@test.invalid','del_5','!','Deleted');
        INSERT INTO security_audit_logs(action,target_type,target_id,ip_address)
          VALUES ('OTP_USER_CREATED','USER','1','127.0.0.1');
        INSERT INTO password_reset_tokens(user_id,token_sha256,used_at,expires_at,request_ip)
          VALUES (1,SHA2('old',256),UTC_TIMESTAMP(),NOW()+INTERVAL 1 DAY,'127.0.0.1'),
                 (2,SHA2('pending',256),NULL,NOW()+INTERVAL 1 DAY,'127.0.0.1');
        INSERT INTO auth_sessions(user_id,token_hash,expires_at) VALUES
          (1,SHA2('first',256),NOW()+INTERVAL 1 DAY), (1,SHA2('second',256),NOW()+INTERVAL 1 DAY),
          (2,SHA2('unrelated',256),NOW()+INTERVAL 1 DAY);
    """)
    apply(sql, blocked=True)
    apply("UPDATE users SET phone='not-a-number' WHERE id=2")
    apply(sql, blocked=True)
    apply("UPDATE users SET phone='+905550000104' WHERE id=2;\n" + sql)
    print("PASS N03 upgrade rejects collisions and invalid phones, then migrates", flush=True)


def run(tmp, php, mysql_bin, scenario):
    # No inherited database, gateway, SMS, proxy or push credentials. Never load a host .env.
    env = {k: os.environ[k] for k in ("SystemRoot", "WINDIR", "PATH", "COMSPEC", "SystemDrive")
           if k in os.environ}
    env.update(TMP=str(tmp), TEMP=str(tmp), TMPDIR=str(tmp), USTANOMI_ENV_FILE=str(tmp / "empty.env"))
    (tmp / "empty.env").touch()
    # Three independent roots. Only the disposable test profile gets a database process.
    for mode, name in (("development", "ustanomi_dev"), ("test", "ustanomi_e2e_local"),
                       ("production", "ustanomi_db")):
        deploy = tmp / mode
        code = deploy / "app"
        (code / "uploads").mkdir(parents=True)
        (code / "tests/e2e").mkdir(parents=True)
        (code / "includes").mkdir()
        (deploy / ".ustanomi-profile").write_text(mode, encoding="ascii")
        shutil.copy(ROOT / "tests/e2e/profiles.php", code / "tests/e2e")
        shutil.copy(ROOT / "includes/runtime-environment.php", code / "includes")
        live = mode == "production"
        config = dict(env, USTANOMI_PUBLIC_BASE_URL="https://example.invalid", USTANOMI_ENV=mode, DB_NAME=name, DB_HOST=HOST, PAYTR_TEST_MODE="0",
                      USTANOMI_PAYMENT_PROVIDER="paytr" if live else "fake",
                      USTANOMI_SMS_PROVIDER="fake", ALLOW_FAKE_GATEWAY="0" if live else "1",
                      USTANOMI_UPLOAD_ROOT=str(code / "uploads"))
        sp.run([str(php), "tests/e2e/profiles.php"], cwd=code, env=config, check=True, timeout=10)
    app = tmp / "app"
    for folder in ("api", "includes", "tests/e2e", "scripts"):
        shutil.copytree(ROOT / folder, app / folder, ignore=shutil.ignore_patterns("__pycache__"))
    if "checkout_refund" in scenario or "payments" in scenario:
        # Inject only in the disposable copy, with outbound HTTP disabled on the API.
        factory = app / "includes/payments/gateway_factory.php"
        src = factory.read_text(encoding="utf8")
        start = "    $provider = strtolower("
        assert src.count(start) == 1
        fixture = '''    if (is_file(getenv('E2E_TMP') . '/mock-paytr')) {
        require_once __DIR__ . '/../../tests/e2e/mock_paytr.php';
        return fixture_paytr();
    }
'''
        factory.write_text(src.replace(start, fixture + start), encoding="utf8")
    (app / "uploads").mkdir()
    export = scenario == ["payout_export"]
    (tmp / ".ustanomi-profile").write_text("production" if export else "test", encoding="ascii")
    data = tmp / "data"
    dbname = ("bank_fixture_" if export else "ustanomi_e2e_") + secrets.token_hex(5)
    dbport = free_port()
    password = secrets.token_hex(24)
    mysql = [str(mysql_bin / "mysql"), "--no-defaults", "--protocol=tcp", "--host=" + HOST,
             f"--port={dbport}", "--user=root", "--default-character-set=utf8mb4"]
    daemon = [str(mysql_bin / "mysqld"), "--no-defaults", "--basedir=" + str(mysql_bin.parent),
              "--datadir=" + str(data), "--console", "--mysqlx=OFF", "--skip-log-bin",
              "--innodb-buffer-pool-size=64M", "--bind-address=" + HOST, f"--port={dbport}"]
    sp.run(daemon + ["--initialize-insecure"], cwd=tmp, env=env, check=True, timeout=100)
    init = tmp / "init.sql"
    init.write_text(f"ALTER USER 'root'@'localhost' IDENTIFIED BY '{password}';\n"
                    f"CREATE DATABASE {dbname} CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;\n"
                    f"CREATE USER 'pilot'@'127.0.0.1' IDENTIFIED BY '{password}';\n"
                    f"GRANT SELECT, INSERT, UPDATE, DELETE ON {dbname}.* TO 'pilot'@'127.0.0.1';\n")
    with server(daemon + ["--init-file=" + str(init)], tmp, env, dbport, tmp / "mysql.log") as db:
        admin = dict(env, MYSQL_PWD=password)
        try:
            schema = (ROOT / "database/schema.sql").read_bytes()
            schedule = (ROOT / "database/migrations/2027_01_12_lead_schedule.sql").read_text(encoding="utf8").strip()
            base = schema.decode("utf8").replace("\r\n", "\n")
            fp = (ROOT / "database/migrations/2027_01_19_finans_para.sql").read_text(encoding="utf8").strip()
            fa = (ROOT / "database/migrations/2027_01_20_finans_admin.sql").read_text(encoding="utf8").strip()
            assert base.count(fa) == 1 and base.endswith(fa + "\n")
            base = base.removesuffix(fa + "\n")
            assert base.count(fp) == 1
            base = base.replace(fp, "")
            assert base.count(schedule) == 1
            versions = (ROOT / "database/migrations/2027_01_13_offer_versions.sql").read_text(encoding="utf8").strip()
            assert base.count(versions) == 1
            schema = base.replace(schedule, "").replace(versions, "").encode("utf8")
            if "pilot" in scenario:
                migration = (ROOT / "database/migrations/2027_01_11_service_support.sql").read_text(encoding="utf8").strip()
                base = schema.decode("utf8").replace("\r\n", "\n")
                assert base.count(migration) == 1
                schema = (base.replace(migration, "") + "\n" + migration).encode("utf8")
            if "settlement" in scenario:
                migration = (ROOT / "database/migrations/2027_01_10_finance_settlements.sql").read_text(encoding="utf8").strip()
                base = schema.decode("utf8").replace("\r\n", "\n")
                assert base.count(migration) == 1
                schema = (base.replace(migration, "") + "\n" + migration).encode("utf8")
            if "payments" in scenario:
                migration = (ROOT / "database/migrations/2027_01_09_paytr_amounts.sql").read_text(encoding="utf8").strip()
                base = schema.decode("utf8").replace("\r\n", "\n")
                assert base.count(migration) == 1
                schema = (base.replace(migration, "") + "\n" + migration).encode("utf8")
            if "appointment" in scenario:
                schema = b"\n".join(line for line in schema.splitlines() if not line.startswith(b"  visit_"))
                schema += b"\n" + (ROOT / "database/migrations/2027_01_06_paid_visits.sql").read_bytes()
                schema += b"\n" + (ROOT / "database/migrations/2027_01_07_early_start.sql").read_bytes()
            if "job_completion" in scenario:
                # Exercise the upgrade path on the previous schema, in the disposable DB only.
                schema = schema.replace(b"  review_requested_at DATETIME NULL,", b"")
                schema += b"\n" + (ROOT / "database/migrations/2027_01_05_delivery_review.sql").read_bytes()
            k3 = (ROOT / "database/migrations/2027_01_15_k3_services.sql").read_text(encoding="utf8").strip()
            assert schema.count(k3.encode("utf8")) == 1
            schema = schema.replace(k3.encode("utf8"), b"")
            schema += b"\n" + schedule.encode("utf8") + b"\n" + versions.encode("utf8") + b"\n" + k3.encode("utf8")
            schema += b"\n" + fp.encode("utf8")
            schema += b"\n" + fa.encode("utf8")
            if "n03_auth" in scenario:
                n03_upgrade(mysql + [dbname], tmp, admin, schema)
            else:
                sp.run(mysql + [dbname], input=schema, cwd=tmp, env=admin, check=True, timeout=60)
            print("PASS isolated MySQL schema", flush=True)
            if export:
                # CLI only. Use an empty disposable DB, no real merchant keys, network clients or HTTP server.
                fixture = dict(env, DB_HOST=HOST, DB_PORT=str(dbport), DB_NAME=dbname, DB_USER="pilot",
                               DB_PASS=password, USTANOMI_UPLOAD_ROOT=str(app / "uploads"), USTANOMI_ENV="production",
                               USTANOMI_PUBLIC_BASE_URL="https://example.invalid", USTANOMI_PAYMENT_PROVIDER="paytr", PAYTR_TEST_MODE="0", USTANOMI_SMS_PROVIDER="fake",
                               USTANOMI_PAYOUT_KEY=base64.b64encode(secrets.token_bytes(32)).decode(),
                               USTANOMI_ID_HASH_KEY=base64.b64encode(secrets.token_bytes(32)).decode())
                cli = [str(php), "-d", "allow_url_fopen=0", "-d", "zend.exception_ignore_args=1",
                       "-d", "disable_functions=curl_exec,curl_multi_exec,mail,fsockopen,pfsockopen,stream_socket_client",
                       "tests/e2e/payout_export.php"]
                for sample in ("eligible", "missing", "disputed"):
                    sp.run(cli + [sample], cwd=app, env=fixture, check=True, timeout=20)
                return
            if scenario == ["backup_restore"]:
                root_cnf = tmp / "root.my.cnf"
                root_cnf.write_text(f'[client]\nhost={HOST}\nport={dbport}\nuser=root\npassword="{password}"\n', encoding="utf8")
                bk_env = dict(env, DB_HOST=HOST, DB_PORT=str(dbport), DB_NAME=dbname, DB_USER="pilot",
                              DB_PASS=password, E2E_MYSQL=str(mysql_bin / "mysql"),
                              E2E_MYSQLDUMP=str(mysql_bin / "mysqldump"),
                              E2E_ROOT_CNF=str(root_cnf), E2E_ROOT_PASS=password)
                sp.run([str(php), "tests/e2e/backup_restore_age_test.php"], cwd=app, env=bk_env, check=True, timeout=90)
                return
            for test in scenario:
                port = free_port()
                phones = ",".join(f"+90555000{n:04}" for n in range(101, 105))
                otp = str(100000 + secrets.randbelow(900000))
                cfg = dict(env, DB_HOST=HOST, DB_PORT=str(dbport), DB_NAME=dbname, DB_USER="pilot",
                           DB_PASS=password, USTANOMI_UPLOAD_ROOT=str(app / "uploads"),
                           E2E_BASE=f"http://{HOST}:{port}", E2E_TMP=str(tmp),
                           E2E_PHONES=phones, E2E_OTP=otp, USTANOMI_REVIEW_PHONES=phones,
                           USTANOMI_REVIEW_OTP=otp, USTANOMI_PAYMENT_PROVIDER="fake", ALLOW_FAKE_GATEWAY="1",
                           USTANOMI_SMS_PROVIDER="fake", USTANOMI_SMS_FALLBACK="0", USTANOMI_ENV="test",
                           USTANOMI_ID_HASH_KEY=base64.b64encode(secrets.token_bytes(32)).decode())
                script = "tests/e2e/" + test + "_http.php"
                if test in ("n03_auth", "n03_saklama", "pilot", "report_receipt"):
                    cfg["ADMIN_TOTP_KEY"] = base64.b64encode(secrets.token_bytes(32)).decode("ascii")
                if test == "n03_saklama":
                    cfg["USTANOMI_PAYOUT_KEY"] = base64.b64encode(secrets.token_bytes(32)).decode("ascii")
                if test == "checkout_refund":
                    script = "tests/php_db/t1_checkout_refund_test.php"
                    (app / "tests/php_db").mkdir()
                    shutil.copy(ROOT / script, app / script)
                    cfg.update(T1_BASE_URL=cfg["E2E_BASE"], USTANOMI_REVIEW_PHONES="+905559999999",
                               ADMIN_TOTP_KEY=base64.b64encode(secrets.token_bytes(32)).decode("ascii"))
                cmd = [str(php), "-d", 'session.save_path="' + tmp.as_posix() + '"',
                       "-d", 'upload_tmp_dir="' + tmp.as_posix() + '"',
                       "-d", "zend.exception_ignore_args=1", "-d", "display_errors=0"]
                modules = sp.check_output([str(php), "-m"], cwd=app, env=cfg, text=True).splitlines()
                for module in ("fileinfo", "gd") if test in ("pilot", "story_highlights") else ("fileinfo",):
                    if module not in modules:
                        cmd.extend(["-d", "extension=" + module])
                if test == "pilot":
                    for tool in ("ffmpeg", "ffprobe"):
                        key = "USTANOMI_" + tool.upper()
                        binary = os.environ.get(key) or shutil.which(tool)
                        if not binary:
                            raise RuntimeError("Pilot requires " + tool)
                        cfg[key] = str(Path(binary).resolve(strict=True))
                    # Tag only the disposable fixture and verify removal over HTTP.
                    sp.run([cfg["USTANOMI_FFMPEG"], "-v", "error", "-y", "-i", str(ROOT / "tests/e2e/pilot.mp4"),
                            "-c", "copy", "-metadata", "title=N03_TEST_LOCATION",
                            str(app / "tests/e2e/pilot.mp4")], env=cfg, check=True, timeout=15)
                # Disable external HTTP clients on the API process only. The test client needs loopback curl.
                api = cmd + ["-d", "disable_functions=curl_exec,curl_multi_exec,mail", "-d", "allow_url_fopen=0",
                             "-S", f"{HOST}:{port}", "-t", ".", "scripts/dev-router.php"]
                with ExitStack() as stack:
                    stack.enter_context(server(api, app, cfg, port, tmp / "http.log"))
                    if test in ("appointment", "pilot", "report_receipt"):
                        extra = free_port()
                        second = [f"{HOST}:{extra}" if arg == f"{HOST}:{port}" else arg for arg in api]
                        stack.enter_context(server(second, app, cfg, extra, tmp / "second.log"))
                        cfg["E2E_SECOND"] = f"http://{HOST}:{extra}"
                    sp.run(cmd + [script], cwd=app, env=cfg, check=True, timeout=90)
        finally:
            if db.poll() is None:
                sp.run(mysql + ["-e", "SHUTDOWN"], env=admin, cwd=tmp, timeout=15, check=True)
                db.wait(timeout=20)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--mysql-bin", required=True, type=Path)
    parser.add_argument("--php", required=True, type=Path)
    parser.add_argument("--scenario", choices=["report_receipt", "pilot", "story_highlights", "n03_auth", "n03_saklama", "t10_account_logout", "backup_restore", "job_completion", "appointment", "checkout_refund", "payments", "settlement", "payout_export"], default="pilot")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="ustanomi-test-") as work:
        run(Path(work), args.php.resolve(), args.mysql_bin.resolve(), [args.scenario])
