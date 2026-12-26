"""Exercise the SQLite index through the CLI with a real model and README."""

import hashlib
import json
import pathlib
import sqlite3
import subprocess
import sys
import tempfile
import time


def check_interrupted_sync(binary, model):
    with tempfile.TemporaryDirectory(prefix="vmarkdown-resume-") as directory:
        base = pathlib.Path(directory).resolve()
        workspace = base / "workspace"
        workspace.mkdir()
        checkpoint = workspace / "01-completed.md"
        checkpoint.write_text("这份文档已经建立索引，可以作为断点续建的检查标记。\n", encoding="utf-8")
        interrupted = workspace / "02-in-progress.md"
        interrupted.write_text(
            "\n\n".join(
                f"## 水声传感器 {i}\n\n第 {i} 组试验记录了独立的海底设备参数和采样结果。"
                for i in range(48)
            ),
            encoding="utf-8",
        )
        database = base / "index.sqlite"
        response = base / "response.json"
        progress = response.with_suffix(".json.progress")
        with (base / "helper.log").open("w+") as log:
            # Launch the same helper entry point used by Desktop, then
            # simulate the process going away in the middle of a file.
            with subprocess.Popen(
                [binary, "--desktop", model, workspace, database, response, "", "sync"],
                stderr=log,
            ) as process:
                try:
                    deadline = time.monotonic() + 90
                    while time.monotonic() < deadline and process.poll() is None:
                        try:
                            state = json.loads(progress.read_text(encoding="utf-8"))
                        except (FileNotFoundError, json.JSONDecodeError):
                            time.sleep(0.015)
                            continue
                        if (state.get("file") == interrupted.name
                                and state.get("embedded", 0) > 0):
                            break
                        time.sleep(0.015)
                    else:
                        log.seek(0)
                        detail = response.read_text(encoding="utf-8") if response.exists() else log.read()
                        raise AssertionError(f"did not reach a partially indexed file: {detail}")
                finally:
                    if process.poll() is None:
                        process.kill()
                    process.wait()

        with sqlite3.connect(database) as db:
            assert db.execute("SELECT path FROM documents").fetchall() == [(str(checkpoint),)]
            assert db.execute("SELECT count(*) FROM passages").fetchone() == (1,)
            ordinals = db.execute(
                "SELECT ordinal FROM pending_passages WHERE path = ? ORDER BY ordinal",
                (str(interrupted),),
            ).fetchall()
            checkpoint_count = len(ordinals)
            assert checkpoint_count > 0
            assert ordinals == [(i,) for i in range(checkpoint_count)]
            assert db.execute("SELECT count(*) FROM vectors").fetchone()[0] > 1

        resumed = subprocess.run(
            [binary, model, "--sync", workspace, database],
            text=True,
            capture_output=True,
        )
        assert resumed.returncode == 0, resumed.stderr
        counts = json.loads(resumed.stdout)
        assert counts["unchanged_files"] == 1 and counts["updated_files"] == 1, counts
        assert counts["new_vectors"] > 0, counts
        with sqlite3.connect(database) as db:
            assert db.execute("SELECT count(*) FROM documents").fetchone() == (2,)
            total = db.execute("SELECT count(*) FROM passages WHERE path = ?", (str(interrupted),)).fetchone()[0]
            assert counts["new_vectors"] + counts["reused_vectors"] == total - checkpoint_count, counts
            assert db.execute("SELECT count(*) FROM pending_passages").fetchone() == (0,)
            assert db.execute("PRAGMA foreign_key_check").fetchall() == []
            assert db.execute("PRAGMA integrity_check").fetchone() == ("ok",)
        print(f"PASS: interrupted Desktop sync skipped {checkpoint_count} committed passages: {counts}")


def run_checks(binary, model, readme):
    with tempfile.TemporaryDirectory(prefix="vmarkdown-index-") as directory:
        workspace = pathlib.Path(directory).resolve()
        database = workspace / "index.sqlite"
        manual = workspace / "README.md"
        manual.write_bytes(pathlib.Path(readme).read_bytes())
        guide = workspace / "运维手册.md"
        guide.write_text(
            "# 海底光缆\n\n蓝鲸协议通过水声信道传输遥测数据。\n",
            encoding="utf-8",
        )

        def cli(action, *args, succeeds=True):
            result = subprocess.run(
                [binary, model, action, workspace, database, *args],
                text=True,
                capture_output=True,
            )
            if not succeeds:
                assert result.returncode != 0, result.stdout
                return result.stderr
            assert result.returncode == 0, result.stderr
            return json.loads(result.stdout)

        def verify_source(hit):
            source = pathlib.Path(hit["path"]).read_bytes()
            start, end = hit["start"], hit["end"]
            assert source[start:end].decode("utf-8") == hit["text"]
            assert source[:start].count(b"\n") + 1 == hit["line"]
            assert len(source[:start].rsplit(b"\n", 1)[-1].decode("utf-8")) + 1 == hit["column"]
            assert hashlib.sha256(source).hexdigest() == hit["digest"]

        def query(text):
            hits = cli("--search", text)
            assert all(hits[i]["score"] >= hits[i + 1]["score"] for i in range(len(hits) - 1))
            for hit in hits:
                verify_source(hit)
            return hits

        def guide_hit(path, marker):
            return next(hit for hit in query(marker) if hit["path"] == str(path) and marker in hit["text"])

        initial = cli("--sync")
        assert initial["updated_files"] == 2 and initial["new_vectors"] > 2, initial
        # Simulate an interrupted version B followed by a revert to published A.
        with sqlite3.connect(database) as db:
            db.execute("INSERT INTO vectors VALUES ('abandoned', X'00')")
            db.execute("INSERT INTO pending_passages VALUES (?, 'version-b', 0, 0, 1, 1, 1, 'abandoned')",
                       (str(guide),))
        unchanged = cli("--sync")
        with sqlite3.connect(database) as db:
            assert not db.execute("SELECT 1 FROM pending_passages").fetchall()
            assert not db.execute("SELECT 1 FROM vectors WHERE key = 'abandoned'").fetchall()
        assert unchanged["unchanged_files"] == 2 and unchanged["new_vectors"] == 0, unchanged
        assert any(
            hit["path"] == str(manual) and "systemd" in hit["text"]
            for hit in query("怎么让服务器进程随系统开机启动？")
        )
        original_hit = guide_hit(guide, "蓝鲸协议")

        guide.write_text(
            "# 海底光缆\n\n这份手册在维护窗口更新。\n\n蓝鲸协议通过水声信道传输遥测数据。\n"
            "\n红珊瑚协议使用光纤中继。\n",
            encoding="utf-8",
        )
        assert all(hit["path"] != str(guide) for hit in query("蓝鲸协议"))
        saved = cli("--sync")
        assert saved["updated_files"] == 1 and saved["unchanged_files"] == 1, saved
        assert saved["new_vectors"] == 2 and saved["reused_vectors"] == 2, saved
        shifted_hit = guide_hit(guide, "蓝鲸协议")
        assert shifted_hit["start"] > original_hit["start"]
        assert shifted_hit["line"] == original_hit["line"] + 2
        guide_hit(guide, "红珊瑚协议")

        archive = workspace / "归档"
        archive.mkdir()
        renamed = archive / "海底 '光缆'.markdown"
        guide.rename(renamed)
        moved = cli("--sync")
        assert moved["updated_files"] == 1 and moved["removed_files"] == 1, moved
        assert moved["new_vectors"] == 0 and moved["reused_vectors"] == 4, moved
        moved_hit = guide_hit(renamed, "蓝鲸协议")
        assert moved_hit["start"] == shifted_hit["start"]
        assert all(hit["path"] != str(guide) for hit in query("蓝鲸协议"))

        with sqlite3.connect(database) as db:
            old_digest = db.execute(
                "SELECT digest FROM documents WHERE path = ?", (str(renamed),)
            ).fetchone()
            db.execute(
                "CREATE TRIGGER fail_passage BEFORE INSERT ON passages "
                "BEGIN SELECT RAISE(ABORT, 'simulated write failure'); END"
            )
        renamed.write_text("# 海底光缆\n\n第三次修订。\n", encoding="utf-8")
        assert "simulated write failure" in cli("--sync", succeeds=False)
        with sqlite3.connect(database) as db:
            assert db.execute(
                "SELECT digest FROM documents WHERE path = ?", (str(renamed),)
            ).fetchone() == old_digest
            assert db.execute(
                "SELECT count(*) FROM passages WHERE path = ?", (str(renamed),)
            ).fetchone() == (4,)
            assert db.execute(
                "SELECT ordinal FROM pending_passages WHERE path = ? ORDER BY ordinal",
                (str(renamed),),
            ).fetchall() == [(0,), (1,)]
            db.execute("DROP TRIGGER fail_passage")
        updated = cli("--sync")
        assert updated["updated_files"] == 1 and updated["new_vectors"] == 0 and updated["reused_vectors"] == 0, updated
        guide_hit(renamed, "第三次修订")

        renamed.unlink()
        removed = cli("--sync")
        assert removed["removed_files"] == 1 and removed["unchanged_files"] == 1, removed
        assert all(hit["path"] == str(manual) for hit in query("海底光缆"))
        manual.unlink()
        assert cli("--sync")["removed_files"] == 1
        assert query("vhttpd") == []
        with sqlite3.connect(database) as db:
            assert db.execute("PRAGMA foreign_key_check").fetchall() == []
            for table in ("documents", "passages", "pending_passages", "vectors"):
                assert db.execute(f"SELECT count(*) FROM {table}").fetchone() == (0,)

        print("PASS: persistence across processes, no-op sync, incremental save, rename reuse, "
              "transaction rollback, deletion, and Unicode source coordinates")
        print(json.dumps({"initial": initial, "saved": saved, "renamed": moved, "deleted": removed}))


if __name__ == "__main__":
    if len(sys.argv) != 4:
        raise SystemExit("usage: check_index.py <semantic-bench> <model.gguf> <vhttpd/README.md>")
    check_interrupted_sync(*sys.argv[1:3])
    run_checks(*sys.argv[1:])
