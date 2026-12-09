# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com
# https://github.com/hotbit9
"""Running tests: which device each gets, when, and in what order.

- Devices come from the profile, one slot each, at most max_concurrent of a
  platform (1 simulated Apple device and 1 Android device by default). A
  slot's device is found or booted the first time a test needs it and kept
  for the run: never a boot a test.
- Before a test takes its devices the Mac's load average must be at most
  load_threshold (8 by default); devqa waits while it is higher, and gives
  the test up after load_max_wait_s.
- A test that plays audio holds the Mac's audio input it plays into for the
  whole test, so two tests never feed one microphone at once.
- Locks are taken in one order (audio inputs by name, then the simulated
  Apple device, then the Android one), so tests never wait on each other in
  a circle.
- Screenshot diffs run in a pool of processes at a lower priority, while the
  devices go on with the next steps; a test's result waits for its diffs.
"""

import concurrent.futures
import json
import os
import threading
import time
import traceback

from . import devices as devices_module
from . import jobs
from .crtplus import CrtPlus
from .steps import STEPS, StepContext
from .util import PLATFORMS, Busy, Fail, Unsupported, load_average, logical_cores, pick, slug


class LoadTimeout(Fail):
    """The Mac stayed too busy for a test to start."""

STATE = os.path.expanduser("~/Library/Caches/devqa/emulators.json")


# ---- waiting for the Mac ----------------------------------------------------------------

class LoadGate:
    def __init__(self, threshold, poll_s, max_wait_s, log):
        self.threshold = float(threshold)
        self.poll_s = float(poll_s)
        self.max_wait_s = float(max_wait_s)
        self.log = log

    def wait(self, label):
        """Seconds waited until the load average was at most the threshold;
        Fail after max_wait_s. A threshold of 0 or less waits never."""
        if self.threshold <= 0:
            return 0.0
        start = time.monotonic()
        said = False
        while True:
            load = load_average()[0]
            if load <= self.threshold:
                waited = time.monotonic() - start
                if said:
                    self.log("load", "%s goes on: load %.1f after %.0f s" % (label, load, waited))
                return waited
            if time.monotonic() - start >= self.max_wait_s:
                raise LoadTimeout("the Mac's load average stayed above %.1f (%.1f now) for %.0f s"
                           % (self.threshold, load, self.max_wait_s))
            if not said:
                self.log("load", "%s waits: load %.1f is above %.1f" % (label, load, self.threshold))
                said = True
            time.sleep(self.poll_s)


class InlineFuture:
    """A future already done: what the diff pool gives with no processes."""

    def __init__(self, function, *args):
        try:
            self._value, self._error = function(*args), None
        except Exception as error:   # noqa: BLE001 -- handed to result() as a pool's future would
            self._value, self._error = None, error

    def result(self, timeout=None):
        if self._error:
            raise self._error
        return self._value


# ---- devices ----------------------------------------------------------------------------

class Slot:
    def __init__(self, platform, entry, number):
        self.platform = platform
        self.entry = entry
        self.label = entry.get("name") or entry.get("device") or entry.get("udid") or entry.get("avd") or \
            "%s-%d" % (platform, number)
        self.device = None
        self.taken = False
        self.prepared_once = False

    def matches(self, wanted):
        return wanted is None or wanted in (self.label, self.entry.get("device"), self.entry.get("udid"),
                                            self.entry.get("avd"))


class Provider:
    """Finds, boots and checks the real devices (devices.py)."""

    def __init__(self, profile, options, log, folder, gate):
        self.profile = profile
        self.options = options
        self.log = log
        self.folder = folder
        self.gate = gate
        self._crtplus = None
        self._crtplus_problem = None
        self._sdk = None
        self._emulators = None
        self._lock = threading.Lock()

    def crtplus(self, needed=True):
        with self._lock:
            if self._crtplus is None and self._crtplus_problem is None:
                try:
                    self._crtplus = CrtPlus(self.options.get("crtplus"), self.log)
                except Fail as error:
                    self._crtplus_problem = str(error)
            if self._crtplus is None and needed:
                raise Fail(self._crtplus_problem)
            return self._crtplus

    def emulators(self):
        with self._lock:
            if self._emulators is None:
                self._sdk = devices_module.AndroidSdk(self.profile.get("android_sdk"))
                self._emulators = devices_module.AndroidEmulators(self._sdk, self.log, self.folder)
            return self._emulators

    def prepare(self, slot, taken_udids):
        """The slot's device, ready for a test: found or booted the first
        time, checked again each time after. Busy when another pane shows it."""
        if slot.platform == "ios":
            return self._prepare_ios(slot, taken_udids)
        return self._prepare_android(slot)

    def _prepare_ios(self, slot, taken_udids):
        crtplus = self.crtplus()
        entry = slot.entry
        if slot.device is None:
            pane = devices_module.find_ios_pane(crtplus, wanted=entry.get("udid") or entry.get("device"),
                                                exclude=taken_udids, open_pane=bool(entry.get("open_pane")),
                                                log=self.log, timeout_s=float(entry.get("boot_timeout_s", 300)))
            slot.device = devices_module.IosDevice(pane["udid"], pane.get("device", pane["udid"]),
                                                   pane["simulator"], crtplus, self.log)
            self.log("ios", "using %s (%s) in simulator pane %s" % (slot.device.name, slot.device.udid,
                                                                     slot.device.pane))
        else:
            panes = crtplus.call("list_simulator_panes").get("panes", [])
            if slot.device.udid in devices_module.busy_devices(panes)["ios"]:
                raise Busy("%s is now shown by a pane that is not this tab's" % slot.device.name)
            if not any(p.get("simulator") == slot.device.pane for p in panes):
                raise Fail("the simulator pane %s was closed" % slot.device.pane)
        if not slot.prepared_once:
            self._first_use(slot)
        return slot.device

    def _prepare_android(self, slot):
        entry = slot.entry
        avd = entry.get("avd")
        if not avd:
            raise Fail("an Android device in the profile needs avd")
        crtplus = self.crtplus(needed=False)
        if devices_module.android_busy(crtplus, avd):
            raise Busy("%s is shown by a pane that is not this tab's" % avd)
        emulators = self.emulators()
        if slot.device is not None:
            code, out, _err = slot.device.adb("get-state", check=False, timeout=30)
            if code == 0 and out.strip() == "device":
                return slot.device
            self.log("android", "%s stopped answering; starting it again" % avd)
            slot.device = None
        running = devices_module.running_emulators().get(avd)
        if running:
            ours = _load_state().get(avd, {}).get("pid") == running["pid"]
            if not (ours or entry.get("reuse_running")):
                raise Busy("%s already runs in an emulator devqa did not start (pid %d, %s); set reuse_running "
                           "to use it" % (avd, running["pid"], running["serial"]))
            self.log("android", "using %s, running already as %s" % (avd, running["serial"]))
            serial = running["serial"]
        else:
            self.gate.wait("booting %s" % avd)
            serial = emulators.boot(avd, entry.get("boot", {}))
            process = emulators.started.get(serial)
            info = devices_module.running_emulators().get(avd)
            if process and info:
                state = _load_state()
                state[avd] = {"pid": info["pid"], "serial": serial}
                _save_state(state)
        slot.device = devices_module.AndroidDevice(avd, serial, emulators.sdk, self.log)
        if not slot.prepared_once:
            # A device just booted can sit behind "System UI isn't
            # responding" for a while (measured): settings set then are lost.
            stuck = slot.device.settle()
            if stuck:
                self.log("android", "%s settled after %s isn't responding" % (avd, ", ".join(stuck)))
            self._first_use(slot)
        return slot.device

    def _first_use(self, slot):
        entry = slot.entry
        device = slot.device
        settings = pick(entry.get("settings"), slot.platform) or entry.get("settings") or {}
        device.profile_settings = settings
        if settings:
            notes = device.apply_settings(settings)
            self.log(slot.platform, "%s: settings %s applied" % (slot.label, ", ".join(sorted(settings))))
            for note in notes:
                self.log(slot.platform, "%s: %s" % (slot.label, note))
        level = entry.get("priority")
        if level:
            devices_module.set_priority(device.host_pids(), level)
            self.log(slot.platform, "%s's processes at %s priority" % (slot.label, level))
        slot.prepared_once = True

    def close(self, slot):
        if slot.platform == "android" and slot.device is not None and self._emulators is not None:
            serial = slot.device.serial
            if serial in self._emulators.started and not slot.entry.get("keep_running"):
                self.log("android", "shutting down %s" % slot.label)
                self._emulators.shutdown(serial)
                state = _load_state()
                state.pop(slot.device.avd, None)
                _save_state(state)
        # A simulated Apple device stays booted in its pane: the pane is the
        # tab's, and closing or shutting it down is the person's or the AI's.

    def close_all(self):
        if self._crtplus is not None:
            self._crtplus.close()


def _load_state():
    try:
        with open(STATE, "r", encoding="utf-8") as handle:
            return json.load(handle)
    except (OSError, ValueError):
        return {}


def _save_state(state):
    os.makedirs(os.path.dirname(STATE), exist_ok=True)
    tmp = STATE + ".tmp"
    with open(tmp, "w", encoding="utf-8") as handle:
        json.dump(state, handle)
    os.replace(tmp, STATE)


# ---- the run ----------------------------------------------------------------------------

STATUS_ORDER = ["error", "failed", "busy", "load", "unsupported", "passed", "skipped"]


def worst(statuses):
    statuses = [s for s in statuses if s]
    for status in STATUS_ORDER:
        if status in statuses:
            return status
    return "skipped"


class Runner:
    def __init__(self, profile, tests, options, log, folder, provider=None):
        self.profile = profile
        self.tests = tests
        self.options = options
        self.log = log
        self.folder = folder
        self.platforms = tuple(options.get("platforms") or PLATFORMS)
        self.gate = LoadGate(profile.get("load_threshold", 8), profile.get("load_poll_s", 15),
                             profile.get("load_max_wait_s", 1800), log)
        self.provider = provider or Provider(profile, options, log, folder, self.gate)
        limits = profile.get("max_concurrent", {})
        self.slots = {}
        for platform in PLATFORMS:
            entries = profile.get("devices", {}).get(platform, [])
            limit = int(limits.get(platform, 1))
            self.slots[platform] = [Slot(platform, entry, i) for i, entry in enumerate(entries[:max(0, limit)])]
        self._devices = threading.Condition()
        self._voice = {}
        self._voice_lock = threading.Lock()
        workers = int(profile.get("diff_workers", 2))
        if options.get("diff_workers") is not None:
            workers = int(options["diff_workers"])
        self._diff_pool = None
        if workers > 0:
            self._diff_pool = concurrent.futures.ProcessPoolExecutor(
                max_workers=workers, initializer=jobs.lower_priority,
                initargs=(profile.get("diff_priority", "low"),))

    # -- what steps call --

    def baseline_path(self, test, device, name):
        root = self.options.get("baselines") or os.path.join(test["_folder"], "baselines")
        return os.path.join(root, device.platform, slug(device.name), slug(test["name"]), slug(name) + ".png")

    def submit_diff(self, baseline, actual, diff_path, compare_path, tolerance, masks, max_diff_ratio):
        args = (baseline, actual, diff_path, compare_path, tolerance, masks, max_diff_ratio)
        if self._diff_pool is None:
            return InlineFuture(jobs.diff_job, *args)
        return self._diff_pool.submit(jobs.diff_job, *args)

    def submit_platforms(self, shots, out_path, expect, similarity, read_text):
        args = (shots, out_path, expect, similarity, read_text)
        if self._diff_pool is None:
            return InlineFuture(jobs.platforms_job, *args)
        return self._diff_pool.submit(jobs.platforms_job, *args)

    # -- the run --

    def run(self):
        started = time.time()
        load_start = load_average()
        self.log("devqa", "%d test(s) on %s; load %.1f on %d cores, threshold %s"
                 % (len(self.tests), ", ".join(self.platforms), load_start[0], logical_cores(),
                    self.gate.threshold))
        results = [None] * len(self.tests)
        queue = list(range(len(self.tests)))
        workers = max(1, sum(len(self.slots[p]) for p in self.platforms))

        def work():
            # The first test in the queue whose devices are all free takes
            # them at once: a test on both platforms never holds one idle
            # while it waits for the other, and a test after it on the free
            # one runs meanwhile (measured: a simulated iPhone sat unused
            # for four minutes behind an Android test).
            while True:
                with self._devices:
                    while True:
                        if not queue:
                            return
                        found = None
                        for index in queue:
                            reserved = self._reserve(self.tests[index])
                            if reserved is not None:
                                found = index, reserved
                                break
                        if found:
                            queue.remove(found[0])
                            break
                        self._devices.wait()
                results[found[0]] = self._run_test(self.tests[found[0]], found[1])

        threads = [threading.Thread(target=work, name="devqa-worker-%d" % i, daemon=True) for i in range(workers)]
        try:
            for thread in threads:
                thread.start()
            for thread in threads:
                while thread.is_alive():
                    thread.join(0.5)
        finally:
            self.close()
        counts = {}
        for result in results:
            if result:
                counts[result["status"]] = counts.get(result["status"], 0) + 1
        return {"started": time.strftime("%Y-%m-%dT%H:%M:%S", time.localtime(started)),
                "seconds": round(time.time() - started, 1), "profile": self.profile.get("name"),
                "platforms": list(self.platforms), "load_average_start": [round(v, 2) for v in load_start],
                "load_average_end": [round(v, 2) for v in load_average()], "cores": logical_cores(),
                "load_threshold": self.gate.threshold, "counts": counts,
                "devices": [{"platform": s.platform, "label": s.label,
                             "device": s.device.describe() if s.device else None}
                            for p in PLATFORMS for s in self.slots[p]],
                "tests": [r for r in results if r]}

    def close(self):
        for platform in PLATFORMS:
            for slot in self.slots[platform]:
                try:
                    self.provider.close(slot)
                except Fail as error:
                    self.log("devqa", "closing %s: %s" % (slot.label, error))
        if self._diff_pool is not None:
            self._diff_pool.shutdown(wait=True)
            self._diff_pool = None
        self.provider.close_all()

    # -- a test --

    def _platforms_of(self, test):
        wanted = test.get("platforms", "both")
        if wanted == "both":
            wanted = list(PLATFORMS)
        elif isinstance(wanted, str):
            wanted = [wanted]
        return [p for p in PLATFORMS if p in wanted and p in self.platforms]

    def _voice_inputs(self, test, platforms):
        inputs = set()
        default = self.profile.get("audio", {}).get("input") or "BlackHole 16ch"
        for entry in test.get("steps", []):
            if entry.get("step") != "play_audio":
                continue
            for platform in platforms:
                if entry.get("platform") in (None, platform):
                    inputs.add(pick(entry.get("input"), platform) or default)
        return sorted(inputs)

    def _voice_for(self, name):
        with self._voice_lock:
            return self._voice.setdefault(name, threading.Lock())

    def _reserve(self, test):
        """With self._devices held: a free slot of each platform `test` runs
        on, all marked taken, or None while one of them has none free. A
        platform with no fitting slot at all is left to _take_device, which
        says so."""
        chosen = {}
        for platform in self._platforms_of(test):
            wanted = pick(test.get("device"), platform)
            candidates = [s for s in self.slots[platform] if s.matches(wanted)]
            if not candidates:
                continue
            free = [s for s in candidates if not s.taken]
            if not free:
                return None
            chosen[platform] = free[0]
        for slot in chosen.values():
            slot.taken = True
        return chosen

    def _take_device(self, platform, test, taken_udids, slot=None):
        """A slot of `platform` for `test`, its device ready: `slot` when the
        test was given it (_reserve), else a free one, waited for; and while
        another pane shows the device (on_busy wait, the default) up to
        busy_wait_s; Busy after that, or at once with on_busy refuse."""
        wanted = pick(test.get("device"), platform)
        candidates = [s for s in self.slots[platform] if s.matches(wanted)]
        if not candidates:
            if slot is not None:
                self._give_back(slot)
            raise Fail("the profile has no %s device%s" % (platform, " named %s" % wanted if wanted else ""))
        on_busy = self.profile.get("on_busy", "wait")
        busy_deadline = time.monotonic() + float(self.profile.get("busy_wait_s", 600))
        while True:
            with self._devices:
                while slot is None:
                    free = [s for s in candidates if not s.taken]
                    if free:
                        slot = free[0]
                        slot.taken = True
                        break
                    self._devices.wait()
            try:
                self.provider.prepare(slot, taken_udids)
                return slot
            except Busy as error:
                self._give_back(slot)
                slot = None
                if on_busy != "wait" or time.monotonic() >= busy_deadline:
                    raise
                self.log(platform, "%s; waiting" % error)
                time.sleep(float(self.profile.get("busy_poll_s", 15)))
            except BaseException:
                self._give_back(slot)
                raise

    def _give_back(self, slot):
        with self._devices:
            slot.taken = False
            self._devices.notify_all()

    def _run_test(self, test, reserved=None):
        record = {"name": test["name"], "file": test.get("_file"), "platforms": {}, "status": "skipped",
                  "timings": {}}
        # The slots _reserve gave it, until _take_device takes each one.
        held = {"slots": [], "locks": [], "reserved": dict(reserved or {})}
        platforms = self._platforms_of(test)
        if not platforms:
            self._release(held)
            record["note"] = "none of its platforms is in this run"
            return record
        try:
            return self._run_taking(test, platforms, record, held)
        except Exception as error:   # noqa: BLE001 -- devqa's own bug ends this test, never the run
            record.update(status="error", error="devqa: %s: %s" % (type(error).__name__, error),
                          traceback=traceback.format_exc(limit=8))
            self.log(test["name"], record["error"])
            return record
        finally:
            # Whatever happened, the devices and audio inputs go back, or the
            # other tests would wait for them for ever.
            self._release(held)

    def _release(self, held):
        for slot in list(held["slots"]) + list(held.get("reserved", {}).values()):
            self._give_back(slot)
        held["reserved"] = {}
        for lock in reversed(held["locks"]):
            lock.release()
        held["slots"], held["locks"] = [], []

    def _run_taking(self, test, platforms, record, held):
        start = time.monotonic()
        taken, locks = {}, held["locks"]
        try:
            record["timings"]["load_wait_s"] = round(self.gate.wait(test["name"]), 1)
            for name in self._voice_inputs(test, platforms):
                lock = self._voice_for(name)
                waited = time.monotonic()
                lock.acquire()
                locks.append(lock)
                record["timings"]["audio_wait_s"] = round(time.monotonic() - waited, 1)
            waited = time.monotonic()
            for platform in platforms:
                # Another slot's device is never this one's too.
                udids = {getattr(s.device, "udid", None) for s in self.slots["ios"] if s.device is not None}
                taken[platform] = self._take_device(platform, test, udids, held["reserved"].pop(platform, None))
                held["slots"].append(taken[platform])
            record["timings"]["device_wait_s"] = round(time.monotonic() - waited, 1)
        except Busy as error:
            record.update(status="busy", error=str(error))
        except LoadTimeout as error:
            record.update(status="load", error=str(error))
        except Fail as error:
            record.update(status="error", error=str(error))
        if "error" in record:
            self._release(held)
            self.log(test["name"], "%s: %s" % (record["status"], record["error"]))
            record["timings"]["total_s"] = round(time.monotonic() - start, 1)
            return record

        contexts = {}
        threads = []
        steps_start = time.monotonic()
        for platform in platforms:
            folder = os.path.join(self.folder, "tests", slug(test["name"]), platform)
            os.makedirs(folder, exist_ok=True)
            context = StepContext(self, test, taken[platform].device, folder)
            contexts[platform] = context
            record["platforms"][platform] = {"device": context.device.describe()}
            thread = threading.Thread(target=self._run_platform,
                                      args=(context, record["platforms"][platform]), daemon=True)
            threads.append(thread)
            thread.start()
        for thread in threads:
            thread.join()
        record["timings"]["steps_s"] = round(time.monotonic() - steps_start, 1)
        self._release(held)

        # The diffs, which ran while the devices went on.
        post_start = time.monotonic()
        for platform, context in contexts.items():
            entry = record["platforms"][platform]
            for step_record, future in context.pending:
                try:
                    result = future.result(timeout=900)
                    step_record["details"].update(self._relative(result))
                    step_record["status"] = "passed" if result.get("passed") else "failed"
                    if not result.get("passed"):
                        step_record["error"] = result.get("reason", "the screenshot differs")
                except Exception as error:   # noqa: BLE001 -- a broken diff is that step's error
                    step_record.update(status="error", error="the diff failed: %s" % error)
            entry["status"] = self._platform_status(entry)
        record["cross_platform"] = self._cross_platform(test, contexts)
        record["timings"]["post_s"] = round(time.monotonic() - post_start, 1)
        record["timings"]["total_s"] = round(time.monotonic() - start, 1)
        statuses = [entry["status"] for entry in record["platforms"].values()]
        if any(not item.get("passed", True) for item in record["cross_platform"]):
            statuses.append("failed")
        if any(item.get("status") == "error" for item in record["cross_platform"]):
            statuses.append("error")
        record["status"] = worst(statuses)
        self.log(test["name"], "%s in %.1f s" % (record["status"], record["timings"]["total_s"]))
        return record

    def _relative(self, result):
        out = dict(result)
        for key in ("diff", "compare", "side_by_side"):
            if out.get(key):
                out[key] = os.path.relpath(out[key], self.folder)
        return out

    @staticmethod
    def _platform_status(entry):
        statuses = [s["status"] for s in entry.get("steps", []) if not s.get("optional_step")]
        if "error" in statuses:
            return "error"
        if "failed" in statuses:
            return "failed"
        if entry.get("stopped") == "unsupported" or "unsupported" in statuses:
            return "unsupported"
        return "passed"

    def _run_platform(self, context, entry):
        try:
            self._run_steps(context, entry)
        except Exception as error:   # noqa: BLE001 -- devqa's own bug ends this platform's steps
            entry.setdefault("steps", []).append({"index": context.index, "step": "devqa", "status": "error",
                                                  "error": "%s: %s" % (type(error).__name__, error),
                                                  "traceback": traceback.format_exc(limit=8)})
            entry["status"] = "error"

    def _run_steps(self, context, entry):
        platform = context.platform
        test = context.test
        entry["steps"] = []
        start = time.monotonic()
        settings = pick(test.get("settings"), platform)
        try:
            if settings:
                notes = context.device.apply_settings(settings)
                if notes:
                    entry["settings_notes"] = notes
            if hasattr(context.device, "dismiss_not_responding"):
                stuck = context.device.dismiss_not_responding()
                if stuck:
                    entry.setdefault("settings_notes", []).append(
                        "answered Wait to \"%s isn't responding\" before the test" % stuck)
            # Android's demo status bar can be gone (see ensure_status_bar):
            # each test checks it shows before its first screenshot.
            bar = (settings or {}).get("status_bar") or \
                (getattr(context.device, "profile_settings", None) or {}).get("status_bar")
            if bar and bar != "clear" and hasattr(context.device, "ensure_status_bar"):
                note = context.device.ensure_status_bar(bar)
                if note:
                    entry.setdefault("settings_notes", []).append(note)
        except Fail as error:
            entry["steps"].append({"index": 0, "step": "settings", "status": "failed", "error": str(error),
                                   "seconds": 0})
            entry["status"] = "failed"
            entry["seconds"] = round(time.monotonic() - start, 1)
            return
        steps = test.get("steps", [])
        for number, raw in enumerate(steps, 1):
            if raw.get("platform") not in (None, platform):
                continue
            args = {key: pick(value, platform) for key, value in raw.items()}
            args = {key: value for key, value in args.items() if value is not None}
            info = STEPS[raw["step"]]
            context.index = number
            step_record = {"index": number, "step": raw["step"], "status": "passed"}
            if raw.get("optional"):
                step_record["optional_step"] = True
            if raw.get("note"):
                step_record["note"] = raw["note"]
            missing = [key for key in info.required if key not in args]
            if missing:
                # Its arguments name other platforms alone: not a step here.
                step_record.update(status="skipped", note="no %s for %s" % (", ".join(missing), platform))
                entry["steps"].append(step_record)
                continue
            began = time.monotonic()
            stop = None
            try:
                if platform not in info.platforms:
                    raise Unsupported("%s is not a step on %s" % (raw["step"], platform))
                details = info.function(context, {k: v for k, v in args.items()
                                                  if k not in ("step", "platform", "optional", "soft", "note")})
                details = dict(details or {})
                future = details.pop("future", None)
                if details.get("status"):
                    step_record["status"] = details.pop("status")
                step_record["details"] = details
                if future is not None:
                    context.defer(step_record, future)
            except Unsupported as error:
                step_record.update(status="unsupported", error=str(error))
                if not raw.get("optional"):
                    stop = "unsupported"
            except Fail as error:
                step_record.update(status="failed", error=str(error))
                if not raw.get("soft"):
                    stop = "failed"
            except Exception as error:   # noqa: BLE001 -- a step's own bug ends that platform, not the run
                step_record.update(status="error", error="%s: %s" % (type(error).__name__, error),
                                   traceback=traceback.format_exc(limit=6))
                stop = "error"
            step_record["seconds"] = round(time.monotonic() - began, 2)
            entry["steps"].append(step_record)
            context.log("%s %s %s(%.1f s)" % (number, raw["step"], step_record["status"] + " ",
                                              step_record["seconds"]))
            if stop:
                entry["stopped"] = stop
                if stop != "unsupported":
                    try:
                        shot = context.take_screenshot("failure")
                        entry["failure_screenshot"] = os.path.relpath(shot, self.folder)
                    except Exception:   # noqa: BLE001 -- a failure picture is a nicety
                        pass
                for later, rest in enumerate(steps[number:], number + 1):
                    if rest.get("platform") in (None, platform):
                        entry["steps"].append({"index": later, "step": rest.get("step"), "status": "not run"})
                break
        entry["seconds"] = round(time.monotonic() - start, 1)
        if self.options.get("sample_cpu", True):
            try:
                entry["device_cpu_percent"] = devices_module.cpu_percent(context.device.host_pids())
            except Fail:
                pass
        entry["status"] = self._platform_status(entry)

    def _cross_platform(self, test, contexts):
        """Each screenshot name taken on more than one platform, side by side;
        those in compare_platforms also compared by the text read on each."""
        if len(contexts) < 2:
            return []
        configured = {item["name"]: item for item in test.get("compare_platforms", [])}
        names = sorted(set.intersection(*(set(c.screenshots) for c in contexts.values())) - {"failure", "scale"})
        results = []
        pending = []
        folder = os.path.join(self.folder, "tests", slug(test["name"]))
        for name in names:
            config = configured.get(name, {})
            shots = {platform: context.screenshots[name] for platform, context in contexts.items()}
            future = self.submit_platforms(shots, os.path.join(folder, "platforms-%s.png" % slug(name)),
                                           config.get("texts"), config.get("min_text_similarity"),
                                           name in configured)
            pending.append((name, future))
        for name, future in pending:
            try:
                result = self._relative(future.result(timeout=900))
            except Exception as error:   # noqa: BLE001 -- reported as this comparison's error
                result = {"passed": False, "status": "error", "reason": str(error)}
            result["name"] = name
            results.append(result)
        for name in set(configured) - set(names):
            results.append({"name": name, "passed": False,
                            "reason": "no screenshot named %s on every platform of this test" % name})
        return results
