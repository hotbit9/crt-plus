# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com
# https://github.com/hotbit9
"""A run's summary.json and report.md, in its folder."""

import os

from .util import write_json

MARK = {"passed": "pass", "failed": "FAIL", "error": "ERROR", "busy": "busy", "load": "load",
        "unsupported": "unsupported", "skipped": "skipped", "baseline_created": "new baseline",
        "baseline_updated": "baseline updated", "not run": "not run", "pending": "pending"}


def write(folder, summary):
    write_json(os.path.join(folder, "summary.json"), summary)
    with open(os.path.join(folder, "report.md"), "w", encoding="utf-8") as handle:
        handle.write(markdown(summary))


def _image(path, alt):
    return "![%s](%s)" % (alt, path.replace(" ", "%20"))


def markdown(summary):
    lines = ["# devqa run %s" % summary["started"], ""]
    counts = ", ".join("%d %s" % (n, MARK.get(s, s)) for s, n in sorted(summary["counts"].items()))
    lines += ["- Profile: %s; platforms: %s" % (summary.get("profile") or "-", ", ".join(summary["platforms"])),
              "- Result: %s, in %.1f s" % (counts or "no tests", summary["seconds"]),
              "- Mac load average: %s at the start, %s at the end, on %d cores (tests wait above %s)"
              % (" / ".join("%.1f" % v for v in summary["load_average_start"]),
                 " / ".join("%.1f" % v for v in summary["load_average_end"]), summary["cores"],
                 summary["load_threshold"]), ""]
    devices = [d for d in summary.get("devices", []) if d.get("device")]
    if devices:
        lines += ["## Devices", ""]
        for item in devices:
            device = item["device"]
            ident = device.get("udid") or device.get("serial") or ""
            lines.append("- %s: %s %s" % (item["platform"], device.get("name"), ("(%s)" % ident) if ident else ""))
        lines.append("")
    lines += ["## Tests", "", "| Test | ios | android | total s | waited s |", "|---|---|---|---|---|"]
    for test in summary["tests"]:
        cells = []
        for platform in ("ios", "android"):
            entry = test["platforms"].get(platform)
            cells.append(MARK.get(entry["status"], entry["status"]) if entry and "status" in entry else "-")
        timings = test.get("timings", {})
        waited = sum(timings.get(k, 0) for k in ("load_wait_s", "audio_wait_s", "device_wait_s"))
        lines.append("| %s (%s) | %s | %s | %s | %.1f |" % (test["name"], MARK.get(test["status"], test["status"]),
                                                             cells[0], cells[1], timings.get("total_s", "-"), waited))
    lines.append("")
    for test in summary["tests"]:
        lines += ["## %s: %s" % (test["name"], MARK.get(test["status"], test["status"])), ""]
        if test.get("error"):
            lines += ["%s" % test["error"], ""]
        for platform, entry in sorted(test["platforms"].items()):
            device = entry.get("device", {})
            cpu = entry.get("device_cpu_percent")
            lines.append("### %s: %s on %s%s" % (platform, MARK.get(entry.get("status"), entry.get("status")),
                                                  device.get("name"),
                                                  ", device %s%% CPU" % cpu if cpu is not None else ""))
            lines.append("")
            for note in entry.get("settings_notes", []):
                lines.append("- note: %s" % note)
            for step in entry.get("steps", []):
                text = "- %s. %s: %s" % (step["index"], step["step"], MARK.get(step["status"], step["status"]))
                if "seconds" in step:
                    text += " (%.2f s)" % step["seconds"]
                if step.get("error"):
                    text += " -- %s" % step["error"]
                elif step.get("note"):
                    text += " -- %s" % step["note"]
                lines.append(text)
                details = step.get("details") or {}
                if details.get("compare"):
                    ratio = details.get("diff_ratio")
                    lines.append("  - %s differ%s" % (details.get("diff_pixels"),
                                                      " (%.4f%%)" % (ratio * 100) if ratio is not None else ""))
                    lines.append("  - " + _image(details["compare"], "baseline | actual | diff"))
                for note in details.get("notes") or []:
                    lines.append("  - note: %s" % note)
            if entry.get("failure_screenshot"):
                lines.append("- " + _image(entry["failure_screenshot"], "the screen when it stopped"))
            lines.append("")
        for item in test.get("cross_platform", []):
            head = "### %s side by side" % item["name"]
            if "text_similarity" in item or not item.get("passed", True):
                head += ": %s" % ("pass" if item.get("passed") else "FAIL")
            lines += [head, ""]
            if item.get("reason"):
                lines.append(item["reason"])
            if "text_similarity" in item:
                lines.append("Text similarity %.3f. Only on one: %s" % (
                    item["text_similarity"], "; ".join("%s: %s" % (p, ", ".join(w) or "-")
                                                       for p, w in sorted(item.get("only_on", {}).items()))))
            if item.get("side_by_side"):
                lines.append(_image(item["side_by_side"], " | ".join(item.get("platforms", []))))
            lines.append("")
    created = [(t["name"], p, s["details"].get("baseline")) for t in summary["tests"]
               for p, e in t["platforms"].items() for s in e.get("steps", [])
               if s["status"] in ("baseline_created", "baseline_updated")]
    if created:
        lines += ["## Baselines written: look at them before trusting them", ""]
        lines += ["- %s on %s: %s" % item for item in created]
        lines.append("")
    return "\n".join(lines)
