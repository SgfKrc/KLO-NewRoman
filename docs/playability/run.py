"""Run isolated Godot playability observations and retain output under tmp/."""

import argparse
import os
from pathlib import Path
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[2]
PROBE = Path(__file__).with_name("probe.gd").resolve()
CASES = (
    "opening", "actual", "actual_dlc", "league_back", "ranks", "growth",
    "plans", "quests", "arena", "economy", "territory", "bosses", "saved",
    "replay", "balance", "random_teams",
)
EXTRA_CASES = ("actual_hard", "actual_hard_dlc", "actual_insane", "actual_insane_dlc")


def observe(executable, directory, case):
    sandbox = directory / case
    sandbox.mkdir()
    environment = dict(os.environ, APPDATA=str(sandbox), XDG_DATA_HOME=str(sandbox),
                       KLO_AUDIT_DIR=str(sandbox))
    command = [executable, "--headless", "--fixed-fps", "60", "--path", str(ROOT / "project"),
               "--script", str(PROBE), "--quit-after", "160000", "--", case]
    output = sandbox / "report.log"
    print(f"{case}  {output}", flush=True)
    try:
        with output.open("wb") as log:
            run = subprocess.run(command, env=environment, stdout=log, stderr=subprocess.STDOUT,
                                 cwd=ROOT, timeout=240, check=False)
    except subprocess.TimeoutExpired:
        print(f"{case} timed out")
        return False
    text = output.read_text(encoding="utf-8", errors="replace")
    complete = run.returncode == 0 and f'PROBE end "{case}"' in text
    errors = text.count("SCRIPT ERROR:")
    blocked = "PROBE blocked" in text or "PROBE training unavailable" in text
    if case.startswith("actual"):
        blocked = blocked or 'PROBE endless ["League",0,false]' not in text
    print(f"  complete={complete}  script_errors={errors}  blocked={blocked}", flush=True)
    return complete and not errors and not blocked


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    supported = CASES + EXTRA_CASES
    parser.add_argument("cases", nargs="*", help=", ".join(supported))
    args = parser.parse_args()
    cases = list(dict.fromkeys(args.cases)) or CASES
    if not set(cases).issubset(supported):
        parser.error("unknown case, choose from " + ", ".join(supported))
    parent = ROOT / "tmp"
    parent.mkdir(exist_ok=True)
    directory = Path(tempfile.mkdtemp(prefix="playability-", dir=parent))
    completed = [observe(args.godot, directory, case) for case in cases]
    return 0 if all(completed) else 1


if __name__ == "__main__":
    raise SystemExit(main())
