#!/usr/bin/env python3
"""Run the Godot test suite with isolated application data."""
from __future__ import annotations

import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


def find_engine(explicit: str | None) -> str:
    if explicit:
        return explicit
    if os.environ.get("GODOT"):
        return os.environ["GODOT"]
    for command in ("godot", "godot4"):
        found = shutil.which(command)
        if found:
            return found
    downloads = Path.home() / "Downloads"
    candidates = sorted(downloads.glob("Godot_v4.8*/*console.exe"), reverse=True)
    if candidates:
        return str(candidates[0])
    raise SystemExit("Godot was not found. Use --godot PATH or set the GODOT environment variable.")


def prepare_project(engine: str, project: Path, env: dict[str, str]) -> int:
    cache = project / ".godot" / "global_script_class_cache.cfg"
    if cache.exists():
        return 0
    print("Preparing Godot project cache...")
    command = [engine, "--headless", "--path", str(project), "--import"]
    try:
        result = subprocess.run(command, cwd=project, env=env, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, text=True, timeout=150)
    except subprocess.TimeoutExpired as error:
        if error.output:
            print(error.output)
        print("Godot project import timed out.")
        return 1
    if result.returncode != 0:
        print(result.stdout)
        print("Godot project import failed.")
        return result.returncode
    if not cache.exists():
        print(result.stdout)
        print("Godot project import did not create the script class cache.")
        return 1
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", help="Path to the Godot 4.8 executable")
    parser.add_argument("--graphical", action="store_true", help="Run with rendering instead of --headless")
    args = parser.parse_args()
    project = Path(__file__).resolve().parents[1]
    engine = find_engine(args.godot)
    with tempfile.TemporaryDirectory(prefix="booktovn-tests-") as temporary:
        root = Path(temporary)
        appdata = root / "appdata"
        work = root / "work"
        appdata.mkdir()
        work.mkdir()
        env = dict(
            os.environ,
            APPDATA=str(appdata),
            XDG_DATA_HOME=str(root / "xdg"),
            BOOKTOVN_TEST_ROOT=str(work),
            GODOT_SILENCE_ROOT_WARNING="1",
        )
        if os.name != "nt":
            env["HOME"] = str(root / "home")
        prepared = prepare_project(engine, project, env)
        if prepared != 0:
            return prepared
        command = [engine, "--path", str(project), "tests/run_tests.tscn", "--quit-after", "10000"]
        command += ["--audio-driver", "Dummy"] if args.graphical else ["--headless"]
        try:
            result = subprocess.run(command, cwd=project, env=env, stdout=subprocess.PIPE,
                                    stderr=subprocess.STDOUT, text=True, timeout=150)
        except subprocess.TimeoutExpired as error:
            if error.output:
                print(error.output)
            print("Test run timed out.")
            return 1
        print(result.stdout)
        if "SCRIPT ERROR:" in result.stdout or "ERROR:" in result.stdout:
            return 1
        return result.returncode


if __name__ == "__main__":
    raise SystemExit(main())
