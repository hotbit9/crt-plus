#!/usr/bin/env python3
# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com
# https://github.com/hotbit9
"""devqa: device QA. Runs JSON tests on a simulated Apple device (in a CRT Plus
simulator pane) and an Android emulator, side by side. See README.md here.

    devqa.py run tests/                   every test in tests/
    devqa.py run tests/both_compare.json --platform ios
    devqa.py run tests/ --dry-run         check them, touch no device
    devqa.py steps                        the steps a test may use
    devqa.py devices                      the devices, and which are busy
    devqa.py load                         how busy the Mac is
"""

import argparse
import glob
import json
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from devqa import devices, report, steps  # noqa: E402
from devqa.scheduler import Runner  # noqa: E402
from devqa.util import PLATFORMS, Fail, Log, load_average, load_json, logical_cores, pick  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
DEFAULT_PROFILE = os.path.join(HERE, "profiles", "default.json")
DEFAULT_RUNS = os.path.expanduser("~/Library/Caches/devqa/runs")


def load_tests(paths):
    files = []
    for path in paths:
        if os.path.isdir(path):
            files += sorted(p for p in glob.glob(os.path.join(path, "**", "*.json"), recursive=True)
                            if os.sep + "baselines" + os.sep not in p)
        else:
            files.append(path)
    tests = []
    for path in files:
        data = load_json(path)
        for number, test in enumerate(data["tests"] if isinstance(data, dict) and "tests" in data else [data]):
            if not isinstance(test, dict) or "steps" not in test:
                raise Fail("%s: a test is an object with steps" % path)
            test = dict(test)
            stem = os.path.splitext(os.path.basename(path))[0]
            test.setdefault("name", stem if number == 0 else "%s-%d" % (stem, number + 1))
            test["_file"] = os.path.abspath(path)
            test["_folder"] = os.path.dirname(os.path.abspath(path))
            tests.append(test)
    names = [t["name"] for t in tests]
    duplicates = sorted({n for n in names if names.count(n) > 1})
    if duplicates:
        raise Fail("two tests have the name %s: names must differ" % ", ".join(duplicates))
    return tests


def check(tests, profile, platforms):
    """Problems that stop a run before it starts, and warnings."""
    problems, warnings = [], []
    for test in tests:
        where = "%s (%s)" % (test["name"], test["_file"])
        wanted = test.get("platforms", "both")
        wanted = list(PLATFORMS) if wanted == "both" else [wanted] if isinstance(wanted, str) else wanted
        for platform in wanted:
            if platform not in PLATFORMS:
                problems.append("%s: platforms are ios, android or both" % where)
        problems += steps.check_test(test, where)
        for platform in wanted:
            if platform in platforms and not profile.get("devices", {}).get(platform):
                problems.append("%s: runs on %s, and the profile has no %s device" % (where, platform, platform))
        for number, entry in enumerate(test.get("steps", []), 1):
            if not isinstance(entry, dict):
                continue
            for key in ("path", "clip"):
                for platform in wanted:
                    value = pick(entry.get(key), platform)
                    if isinstance(value, str):
                        full = value if os.path.isabs(value) else os.path.join(test["_folder"], value)
                        if not os.path.exists(os.path.expanduser(full)):
                            warnings.append("%s step %d: there is no %s yet" % (where, number, full))
        for item in test.get("compare_platforms", []):
            if "name" not in item:
                problems.append("%s: each compare_platforms entry needs name" % where)
    if "android" in platforms:
        for entry in profile.get("devices", {}).get("android", []):
            avd = entry.get("avd")
            if avd and not os.path.exists(os.path.join(devices.AndroidSdk.avd_home(), avd + ".ini")):
                warnings.append("the profile's AVD %s does not exist: create it, or name another" % avd)
    return problems, sorted(set(warnings))


def command_run(options):
    profile = load_json(options.profile)
    platforms = PLATFORMS if options.platform == "both" else (options.platform,)
    for path in options.steps or []:
        steps.load_step_file(path)
    for path in profile.get("step_files", []):
        steps.load_step_file(path if os.path.isabs(path) else os.path.join(os.path.dirname(options.profile), path))
    tests = load_tests(options.tests)
    if options.only:
        tests = [t for t in tests if t["name"] in options.only]
    if options.load_threshold is not None:
        profile["load_threshold"] = options.load_threshold
    problems, warnings = check(tests, profile, platforms)
    for warning in warnings:
        print("warning: " + warning, file=sys.stderr)
    if problems:
        for problem in problems:
            print("problem: " + problem, file=sys.stderr)
        return 2
    if options.dry_run:
        print(json.dumps(plan(tests, profile, platforms), indent=2))
        return 0
    folder = options.out or os.path.join(DEFAULT_RUNS, time.strftime("%Y%m%d-%H%M%S"))
    os.makedirs(folder, exist_ok=True)
    log = Log(os.path.join(folder, "run.log"), quiet=options.quiet)
    runner = Runner(profile, tests, {"platforms": platforms, "update_baselines": options.update_baselines,
                                     "strict_baselines": options.strict_baselines, "baselines": options.baselines,
                                     "crtplus": options.crtplus, "diff_workers": options.diff_workers},
                    log, folder)
    summary = runner.run()
    summary["folder"] = folder
    report.write(folder, summary)
    log.close()
    print(os.path.join(folder, "report.md"))
    bad = sum(summary["counts"].get(s, 0) for s in ("failed", "error"))
    return 1 if bad else 0


def plan(tests, profile, platforms):
    limits = profile.get("max_concurrent", {})
    load = load_average()[0]
    threshold = float(profile.get("load_threshold", 8))
    return {
        "load_average": round(load, 2), "cores": logical_cores(), "load_threshold": threshold,
        "would_wait_for_load": threshold > 0 and load > threshold,
        "devices": {p: [{k: v for k, v in entry.items() if k != "settings"}
                        for entry in profile.get("devices", {}).get(p, [])[:int(limits.get(p, 1))]]
                    for p in platforms},
        "tests": [{"name": t["name"],
                   "platforms": [p for p in (PLATFORMS if t.get("platforms", "both") == "both" else
                                             [t["platforms"]] if isinstance(t["platforms"], str) else
                                             t["platforms"]) if p in platforms],
                   "steps": len(t.get("steps", [])),
                   "audio": any(s.get("step") == "play_audio" for s in t.get("steps", [])),
                   "compare_platforms": [c.get("name") for c in t.get("compare_platforms", [])]}
                  for t in tests]}


def command_steps(_options):
    for name in sorted(steps.STEPS):
        info = steps.STEPS[name]
        args = ", ".join(list(info.required) + ["[%s]" % o for o in info.optional])
        print("%s(%s)%s" % (name, args, "" if info.platforms == PLATFORMS else "  -- " + "/".join(info.platforms)))
        for line in info.doc.splitlines():
            print("    " + line.strip())
        print()
    return 0


def command_devices(options):
    out = {"android": {}, "ios": {}}
    try:
        from devqa.crtplus import CrtPlus
        crtplus = CrtPlus(options.crtplus)
        panes = crtplus.call("list_simulator_panes").get("panes", [])
        crtplus.close()
        busy = devices.busy_devices(panes)
        out["simulator_panes"] = [{"simulator": p.get("simulator"), "platform": p.get("platform", "ios"),
                                   "device": p.get("device"), "udid": p.get("udid"), "serial": p.get("serial"),
                                   "status": p.get("status"), "yours": bool(p.get("yours"))} for p in panes]
        out["busy"] = {k: sorted(v) for k, v in busy.items()}
    except Fail as error:
        out["simulator_panes"] = "unknown: %s" % error
    try:
        out["ios"]["booted"] = [d for d in devices.simulator_devices() if d["state"] == "Booted"]
    except Fail as error:
        out["ios"] = "unknown: %s" % error
    out["android"]["running"] = devices.running_emulators()
    for info in out["android"]["running"].values():
        info["arguments"] = " ".join(info["arguments"])
    home = devices.AndroidSdk.avd_home()
    out["android"]["avds"] = sorted(os.path.splitext(os.path.basename(p))[0]
                                    for p in glob.glob(os.path.join(home, "*.ini")))
    print(json.dumps(out, indent=2))
    return 0


def command_load(options):
    profile = load_json(options.profile)
    one, five, fifteen = load_average()
    threshold = float(profile.get("load_threshold", 8))
    out = {"load_average": [round(one, 2), round(five, 2), round(fifteen, 2)], "cores": logical_cores(),
           "load_threshold": threshold, "tests_would_wait": threshold > 0 and one > threshold, "devices": []}
    for avd, info in devices.running_emulators().items():
        pids = devices.tree_of(info["pid"], devices.process_table())
        out["devices"].append({"platform": "android", "name": avd, "serial": info["serial"],
                               "cpu_percent": devices.cpu_percent(pids)})
    table = devices.process_table()
    for pid, (_ppid, command) in table.items():
        if "launchd_sim" in command and "/Devices/" in command:
            udid = command.split("/Devices/", 1)[1].split("/", 1)[0]
            out["devices"].append({"platform": "ios", "udid": udid,
                                   "cpu_percent": devices.cpu_percent(devices.tree_of(pid, table))})
    print(json.dumps(out, indent=2))
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(prog="devqa.py", description=__doc__.split("\n\n")[0])
    sub = parser.add_subparsers(dest="command", required=True)
    run = sub.add_parser("run", help="run tests")
    run.add_argument("tests", nargs="+", help="test files, or folders of them")
    run.add_argument("--profile", default=DEFAULT_PROFILE, help="the device profile (profiles/default.json)")
    run.add_argument("--platform", choices=("ios", "android", "both"), default="both",
                     help="run only this platform's side of each test")
    run.add_argument("--only", action="append", help="run only the test of this name (again for more)")
    run.add_argument("--out", help="the run's folder (~/Library/Caches/devqa/runs/<time> by default)")
    run.add_argument("--baselines", help="the baselines' folder (baselines/ beside each test by default)")
    run.add_argument("--update-baselines", action="store_true", help="make every compared screenshot the baseline")
    run.add_argument("--strict-baselines", action="store_true", help="fail a compare with no baseline yet")
    run.add_argument("--load-threshold", type=float, help="wait while the load average is above this (0: never)")
    run.add_argument("--diff-workers", type=int, help="diff processes (0: diff in the test's own thread)")
    run.add_argument("--steps", action="append", help="a Python file registering more steps (again for more)")
    run.add_argument("--crtplus", help="CRT Plus's crtplus helper, when it is not in /Applications")
    run.add_argument("--dry-run", action="store_true", help="check the tests and show the plan; touch no device")
    run.add_argument("--quiet", action="store_true", help="log to run.log alone")
    run.set_defaults(handler=command_run)
    sub.add_parser("steps", help="list the steps").set_defaults(handler=command_steps)
    dev = sub.add_parser("devices", help="list the devices and which are busy")
    dev.add_argument("--crtplus")
    dev.set_defaults(handler=command_devices)
    load = sub.add_parser("load", help="how busy the Mac and its devices are")
    load.add_argument("--profile", default=DEFAULT_PROFILE)
    load.set_defaults(handler=command_load)
    options = parser.parse_args(argv)
    try:
        return options.handler(options)
    except Fail as error:
        print("devqa: %s" % error, file=sys.stderr)
        return 2
    except KeyboardInterrupt:
        print("devqa: stopped", file=sys.stderr)
        return 130


if __name__ == "__main__":
    sys.exit(main())
