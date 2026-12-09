# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com
# https://github.com/hotbit9
"""The devices tests run on, and how devqa reaches each.

A simulated Apple device is reached in a simulator pane of CRT Plus in the tab
devqa runs in (crtplus.py): touches, typing, buttons and its audio input go
through CRT Plus's simulator tools, as the Mac has no other way to touch one;
its screenshots, apps and settings through Xcode's simctl on the pane's udid.
An Android device is an emulator devqa starts itself, without a window, from
the AVD's quick-boot snapshot, or one already running; everything goes
through the SDK's adb. It is started with gRPC, as CRT Plus starts one, so an
Android pane of CRT Plus can show it too.

A device another pane shows, one that is not the tab's own, is busy: someone
else is using it, so devqa waits for it or leaves it (Busy).
"""

import glob
import json
import os
import re
import shlex
import shutil
import socket
import subprocess
import tempfile
import time
import xml.etree.ElementTree as ElementTree

from . import machelper
from .crtplus import ToolError
from .util import Busy, Fail, Unsupported, run

# ---- the Mac's processes ----------------------------------------------------------------


def process_table():
    """{pid: (ppid, command)} of every process."""
    _code, out, _err = run(["/bin/ps", "-axo", "pid=,ppid=,command="], timeout=30)
    table = {}
    for line in out.splitlines():
        parts = line.split(None, 2)
        if len(parts) >= 2 and parts[0].isdigit() and parts[1].isdigit():
            table[int(parts[0])] = (int(parts[1]), parts[2] if len(parts) > 2 else "")
    return table


def tree_of(root, table):
    if root not in table:
        return []
    children = {}
    for pid, (ppid, _command) in table.items():
        children.setdefault(ppid, []).append(pid)
    tree = [root]
    for pid in tree:
        tree.extend(children.get(pid, []))
    return tree


def set_priority(pids, level):
    """`pids` in macOS's background state ("background", taskpolicy -b) or
    out of it ("normal", taskpolicy -B); the same tool CRT Plus's
    simulator_performance uses underneath (PRIO_DARWIN_BG). "low" raises their
    nice value to 10, which only root lowers again."""
    for pid in pids:
        if level == "background":
            run(["/usr/sbin/taskpolicy", "-b", "-p", str(pid)], timeout=10, check=False)
        elif level == "normal":
            run(["/usr/sbin/taskpolicy", "-B", "-p", str(pid)], timeout=10, check=False)
        elif level == "low":
            run(["/usr/bin/renice", "-n", "10", "-p", str(pid)], timeout=10, check=False)
        else:
            raise Fail("priority is normal, low or background")


def cpu_percent(pids, seconds=0.5):
    """CPU used by `pids` over `seconds`, in percent of one core, from ps."""
    if not pids:
        return None
    def sample():
        _code, out, _err = run(["/bin/ps", "-o", "pid=,time=", "-p", ",".join(str(p) for p in pids)],
                               timeout=10, check=False)
        total = 0.0
        for line in out.splitlines():
            parts = line.split()
            if len(parts) == 2:
                total += _cpu_seconds(parts[1])
        return total
    before, start = sample(), time.monotonic()
    time.sleep(seconds)
    after, elapsed = sample(), time.monotonic() - start
    return round(max(0.0, after - before) / elapsed * 100, 1)


def _cpu_seconds(text):
    # ps time: [[dd-]hh:]mm:ss.cc
    days = 0
    if "-" in text:
        day, text = text.split("-", 1)
        days = int(day)
    parts = [float(p) for p in text.split(":")]
    seconds = 0.0
    for part in parts:
        seconds = seconds * 60 + part
    return days * 86400 + seconds


# ---- the device each platform has -------------------------------------------------------


class Device:
    platform = None

    def __init__(self, name, log):
        self.name = name
        self.log = log
        self.last_screenshot_size = None

    # Every device, each platform its own way.
    def describe(self):
        raise NotImplementedError

    def screen_size(self):
        """The screen's size in the units taps take (points on a simulated
        Apple device, pixels on Android), as it is held now."""
        raise NotImplementedError

    def pixels_per_unit(self):
        """Screenshot pixels to a tap unit."""
        return 1.0

    def screenshot(self, path):
        raise NotImplementedError

    def texts(self, screenshot_path=None):
        """The text on the screen, each {"text", "x", "y", "w", "h"} in tap
        units, read by OCR from a screenshot (taken when none is given)."""
        if screenshot_path is None:
            handle, screenshot_path = tempfile.mkstemp(prefix="devqa-", suffix=".png")
            os.close(handle)
            try:
                self.screenshot(screenshot_path)
                return self.texts(screenshot_path)
            finally:
                os.unlink(screenshot_path)
        scale = self.pixels_per_unit()
        found = []
        for item in machelper.ocr(screenshot_path):
            found.append({"text": item["text"], "x": item["x"] / scale, "y": item["y"] / scale,
                          "w": item["w"] / scale, "h": item["h"] / scale, "source": "ocr"})
        return found

    def host_pids(self):
        return []

    def set_audio_input(self, name):
        raise Unsupported("this device has no audio input devqa can choose")


class IosDevice(Device):
    """A simulated Apple device shown in a simulator pane of the tab devqa
    runs in: `pane` its simulator id."""

    platform = "ios"

    def __init__(self, udid, name, pane, crtplus, log):
        super().__init__(name, log)
        self.udid = udid
        self.pane = pane
        self.crtplus = crtplus
        self._points = None

    def describe(self):
        return {"platform": "ios", "name": self.name, "udid": self.udid, "simulator_pane": self.pane}

    def _simctl(self, *args, timeout=120, check=True, env=None):
        return run(["/usr/bin/xcrun", "simctl"] + list(args), timeout=timeout, check=check, env=env)

    def _pane_state(self):
        for pane in self.crtplus.call("list_simulator_panes").get("panes", []):
            if pane.get("simulator") == self.pane:
                return pane
        raise Fail("the simulator pane %s was closed" % self.pane)

    def screen_size(self):
        state = self._pane_state()
        if state.get("status") != "live" or not state.get("width"):
            raise Fail("the simulator pane's screen is not live: it says %s" % state.get("status"))
        self._points = (state["width"], state["height"])
        return self._points

    def pixels_per_unit(self):
        if not self.last_screenshot_size:
            raise Fail("no screenshot yet to tell the screen's scale")
        width, _height = self._points or self.screen_size()
        return self.last_screenshot_size[0] / float(width)

    def screenshot(self, path):
        # The pane's own frame (simulator_screenshot): turned as the device is
        # held, as the taps' points are, and it gives the points with it.
        shot = self.crtplus.call("simulator_screenshot", simulator=self.pane)
        try:
            shutil.copyfile(shot["path"], path)
        finally:
            try:
                os.unlink(shot["path"])
            except OSError:
                pass
        self.last_screenshot_size = (int(shot["width"]), int(shot["height"]))
        self._points = (float(shot["point_width"]), float(shot["point_height"]))
        return path

    def tap(self, x, y):
        self.crtplus.call("simulator_tap", simulator=self.pane, x=x, y=y)

    def swipe(self, x1, y1, x2, y2, duration_ms=300):
        self.crtplus.call("simulator_swipe", simulator=self.pane, x1=x1, y1=y1, x2=x2, y2=y2,
                          duration_ms=int(duration_ms))

    def long_press(self, x, y, duration_ms=1000):
        self.crtplus.call("simulator_long_press", simulator=self.pane, x=x, y=y, duration_ms=int(duration_ms))

    def type_text(self, text, key=None):
        # simulator_type takes up to 500 characters a call.
        for start in range(0, len(text), 500):
            self.crtplus.call("simulator_type", simulator=self.pane, text=text[start:start + 500])
        if key:
            self.crtplus.call("simulator_type", simulator=self.pane, key=key)

    def press(self, button):
        buttons = {"home": "home", "lock": "lock", "power": "lock", "volume_up": "volume_up",
                   "volume_down": "volume_down", "app_switcher": "app_switcher"}
        if button in ("return", "enter", "tab", "escape", "backspace", "delete"):
            self.crtplus.call("simulator_type", simulator=self.pane, key={"enter": "return"}.get(button, button))
            return
        if button not in buttons:
            raise Unsupported("a simulated Apple device has no %s button" % button)
        self.crtplus.call("simulator_press", simulator=self.pane, button=buttons[button])

    def install(self, path, grant_permissions=False):
        if not path.endswith((".app", ".app/", ".ipa")):
            raise Fail("a simulated Apple device installs an .app or an .ipa, not %s" % path)
        self._simctl("install", self.udid, path, timeout=600)

    def launch(self, app, relaunch=False, arguments=None, environment=None, language=None, locale=None,
               time_zone=None):
        args = ["launch"] + (["--terminate-running-process"] if relaunch else []) + [self.udid, app]
        args += list(arguments or [])
        # The app's defaults take these before its own: for this launch alone.
        if language:
            args += ["-AppleLanguages", "(%s)" % language]
        if locale:
            args += ["-AppleLocale", locale.replace("-", "_")]
        env = {"SIMCTL_CHILD_" + key: str(value) for key, value in (environment or {}).items()}
        if time_zone:
            env["SIMCTL_CHILD_TZ"] = time_zone
        _code, out, _err = self._simctl(*args, timeout=120, env=env)
        said = out.strip().splitlines()[-1] if out.strip() else ""
        pid = said.rsplit(":", 1)[-1].strip() if ":" in said else ""
        return {"pid": int(pid)} if pid.isdigit() else {}

    def terminate(self, app):
        code, _out, err = self._simctl("terminate", self.udid, app, check=False)
        if code != 0 and "found nothing to terminate" not in err:
            raise Fail("simctl terminate: %s" % (err.strip().splitlines() or ["failed"])[-1])

    def uninstall(self, app):
        self._simctl("uninstall", self.udid, app, timeout=120)

    def clear_data(self, app):
        """As just installed: the app copied out, uninstalled, installed again
        from the copy (its data container goes with the uninstall)."""
        _code, out, _err = self._simctl("get_app_container", self.udid, app, "app")
        bundle = out.strip()
        if not bundle.endswith(".app") or not os.path.isdir(bundle):
            raise Fail("%s is not installed" % app)
        folder = tempfile.mkdtemp(prefix="devqa-clear-")
        try:
            copy = os.path.join(folder, os.path.basename(bundle))
            run(["/usr/bin/ditto", bundle, copy], timeout=300)
            self.terminate(app)
            self.uninstall(app)
            self._simctl("install", self.udid, copy, timeout=600)
        finally:
            shutil.rmtree(folder, ignore_errors=True)

    def apply_settings(self, settings):
        """The determinism settings, as simulator_settings sets them, here
        with simctl (and the pane's appearance with simulator_appearance);
        returns notes on what is not as asked."""
        notes = []
        settings = dict(settings or {})
        if "appearance" in settings:
            self.crtplus.call("simulator_appearance", simulator=self.pane, appearance=settings.pop("appearance"))
        reduce = settings.pop("reduce_motion", None)
        animations = settings.pop("animations", None)
        if animations is not None:
            reduce = animations == "off"
        if settings.pop("animation_scale", None) is not None:
            notes.append("animation_scale is Android's; a simulated Apple device has Reduce Motion")
        if reduce is not None:
            self._simctl("spawn", self.udid, "defaults", "write", "com.apple.Accessibility", "ReduceMotionEnabled",
                         "-bool", "YES" if reduce else "NO")
            self._simctl("spawn", self.udid, "notifyutil", "-p", "com.apple.accessibility.reduce.motion.status",
                         check=False)
        bar = settings.pop("status_bar", None)
        if bar == "clear":
            self._simctl("status_bar", self.udid, "clear")
        elif bar:
            args = ["status_bar", self.udid, "override"]
            if "time" in bar:
                args += ["--time", str(bar["time"])]
            if "battery_level" in bar:
                args += ["--batteryLevel", str(int(bar["battery_level"]))]
            if "battery_state" in bar:
                args += ["--batteryState", bar["battery_state"]]
            if "wifi_bars" in bar:
                args += ["--wifiMode", "active", "--wifiBars", str(min(3, int(bar["wifi_bars"])))]
            if "cellular_bars" in bar:
                args += ["--cellularMode", "active", "--cellularBars", str(int(bar["cellular_bars"]))]
            if "data_network" in bar:
                args += ["--dataNetwork", bar["data_network"]]
            if "operator" in bar:
                args += ["--operatorName", bar["operator"]]
            self._simctl(*args)
        size = settings.pop("content_size", None)
        scale = settings.pop("font_scale", None)
        if scale is not None:
            size = content_size_for(float(scale))
        if size:
            self._simctl("ui", self.udid, "content_size", size)
        for key, domain_args in (("language", ["AppleLanguages", "-array"]), ("locale", ["AppleLocale", "-string"])):
            value = settings.pop(key, None)
            if value:
                self._simctl("spawn", self.udid, "defaults", "write", "-g", domain_args[0], domain_args[1],
                             value.replace("-", "_") if key == "locale" else value)
                notes.append("%s reaches the system once the device boots again; give it to launch for an app"
                             % key)
        if settings.pop("time_zone", None):
            notes.append("a simulated device keeps the Mac's time zone: give time_zone to launch")
        for key in settings:
            notes.append("%s is not a setting devqa knows" % key)
        return notes

    def set_audio_input(self, name):
        return self.crtplus.call("simulator_audio_input", simulator=self.pane, input=name)

    def host_pids(self):
        table = process_table()
        mark = ("/Devices/%s/" % self.udid).upper()
        for pid, (_ppid, command) in table.items():
            if "launchd_sim" in command and mark in command.upper():
                return tree_of(pid, table)
        return []


# Dynamic Type's body text size at each content size category (Apple's Human
# Interface Guidelines), so a font scale maps to the nearest one, 17 at large.
CONTENT_SIZES = [("extra-small", 14), ("small", 15), ("medium", 16), ("large", 17), ("extra-large", 19),
                 ("extra-extra-large", 21), ("extra-extra-extra-large", 23), ("accessibility-medium", 28),
                 ("accessibility-large", 33), ("accessibility-extra-large", 40),
                 ("accessibility-extra-extra-large", 47), ("accessibility-extra-extra-extra-large", 53)]


def content_size_for(scale):
    return min(CONTENT_SIZES, key=lambda item: abs(item[1] / 17.0 - scale))[0]


# ---- Android ----------------------------------------------------------------------------


class AndroidSdk:
    def __init__(self, root=None):
        candidates = [root, os.environ.get("ANDROID_HOME"), os.environ.get("ANDROID_SDK_ROOT"),
                      os.path.expanduser("~/Library/Android/sdk")]
        self.root = next((c for c in candidates if c and os.path.isdir(c)), None)
        if not self.root:
            raise Fail("the Android SDK was not found: set ANDROID_HOME, or install it with Android Studio")
        self.adb = os.path.join(self.root, "platform-tools", "adb")
        self.emulator = os.path.join(self.root, "emulator", "emulator")
        if not os.access(self.adb, os.X_OK):
            raise Fail("the Android SDK has no adb: install its Platform Tools")

    @staticmethod
    def avd_home():
        if os.environ.get("ANDROID_AVD_HOME"):
            return os.environ["ANDROID_AVD_HOME"]
        if os.environ.get("ANDROID_USER_HOME"):
            return os.path.join(os.environ["ANDROID_USER_HOME"], "avd")
        return os.path.expanduser("~/.android/avd")

    def avd_exists(self, avd):
        return os.path.exists(os.path.join(self.avd_home(), avd + ".ini"))


DISCOVERY = os.path.expanduser("~/Library/Caches/TemporaryItems/avd/running")


def running_emulators():
    """Every emulator running, from the files each writes while it runs
    (~/Library/Caches/TemporaryItems/avd/running/pid_<pid>.ini): {avd: {pid,
    serial, console_port, grpc_port, arguments}}."""
    found = {}
    for path in glob.glob(os.path.join(DISCOVERY, "pid_*.ini")):
        match = re.search(r"pid_(\d+)\.ini$", path)
        if not match:
            continue
        pid = int(match.group(1))
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            continue
        except PermissionError:
            pass
        values = {}
        try:
            with open(path, "r", encoding="utf-8", errors="replace") as handle:
                for line in handle:
                    if "=" in line:
                        key, value = line.split("=", 1)
                        values[key.strip()] = value.strip()
        except OSError:
            continue
        avd = values.get("avd.name")
        if not avd:
            continue
        port = int(values.get("port.serial", "0") or 0)
        found[avd] = {"pid": pid, "console_port": port, "serial": "emulator-%d" % port if port else None,
                      "grpc_port": int(values.get("grpc.port", "0") or 0),
                      "arguments": shlex.split(values.get("cmdline", ""))}
    return found


def _port_free(port):
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as probe:
        probe.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        try:
            probe.bind(("127.0.0.1", port))
            return True
        except OSError:
            return False


class AndroidEmulators:
    """The emulators devqa starts, and finds running."""

    def __init__(self, sdk, log, folder):
        self.sdk = sdk
        self.log = log
        self.folder = folder
        self.started = {}   # serial -> Popen, the ones devqa started

    def boot(self, avd, options):
        """Start AVD `avd`'s emulator without a window, from its quick-boot
        snapshot unless options say "cold", and wait for Android to have
        booted. Options: cores, memory_mb, gpu, boot, save_snapshot, nice,
        port (the first console port tried, even), grpc_port, boot_timeout_s.
        None of them is written to the AVD's own files."""
        if not self.sdk.avd_exists(avd):
            raise Fail("there is no AVD named %s" % avd)
        if not os.access(self.sdk.emulator, os.X_OK):
            raise Fail("the Android SDK has no emulator")
        in_use = {info["console_port"] for info in running_emulators().values()}
        port = int(options.get("port", 5580))
        port += port % 2
        while port <= 5682 and (port in in_use or port + 1 in in_use or not _port_free(port)
                                or not _port_free(port + 1)):
            port += 2
        if port > 5682:
            raise Fail("no free emulator console port from %s to 5682" % options.get("port", 5580))
        grpc = int(options.get("grpc_port", 8580))
        while grpc < 8700 and not _port_free(grpc):
            grpc += 1
        args = [self.sdk.emulator, "-avd", avd, "-no-window", "-no-audio", "-no-boot-anim", "-port", str(port),
                "-grpc", str(grpc), "-grpc-use-token"]
        if options.get("cores"):
            args += ["-cores", str(int(options["cores"]))]
        if options.get("memory_mb"):
            args += ["-memory", str(int(options["memory_mb"]))]
        if options.get("gpu"):
            args += ["-gpu", options["gpu"]]
        if options.get("boot") == "cold":
            args += ["-no-snapshot-load"]
        if options.get("save_snapshot") is False:
            args += ["-no-snapshot-save"]
        nice = int(options.get("nice", 10))
        if nice:
            args = ["/usr/bin/nice", "-n", str(nice)] + args
        serial = "emulator-%d" % port
        log_path = os.path.join(self.folder, "emulator-%s.log" % avd)
        self.log("android", "booting %s on %s (%s)" % (avd, serial, " ".join(args[args.index("-avd"):])))
        output = open(log_path, "ab")
        process = subprocess.Popen(args, stdin=subprocess.DEVNULL, stdout=output, stderr=subprocess.STDOUT,
                                   start_new_session=True)
        output.close()
        self.started[serial] = process
        deadline = time.monotonic() + float(options.get("boot_timeout_s", 900))
        while time.monotonic() < deadline:
            if process.poll() is not None:
                del self.started[serial]
                raise Fail("the emulator for %s stopped while booting (exit %s); see %s"
                           % (avd, process.returncode, log_path))
            code, out, _err = run([self.sdk.adb, "-s", serial, "shell", "getprop", "sys.boot_completed"],
                                  timeout=30, check=False)
            if code == 0 and out.strip() == "1":
                self.log("android", "%s booted" % avd)
                return serial
            time.sleep(5)
        self.shutdown(serial)
        raise Fail("%s did not boot in %s seconds" % (avd, options.get("boot_timeout_s", 900)))

    def shutdown(self, serial):
        """Shut down an emulator devqa started (its quick-boot snapshot saved
        unless it was started without saving one)."""
        process = self.started.pop(serial, None)
        if process is None:
            return
        run([self.sdk.adb, "-s", serial, "emu", "kill"], timeout=60, check=False)
        try:
            process.wait(timeout=180)
        except subprocess.TimeoutExpired:
            process.terminate()
            try:
                process.wait(timeout=30)
            except subprocess.TimeoutExpired:
                process.kill()

    def shutdown_all(self):
        for serial in list(self.started):
            self.shutdown(serial)


class AndroidDevice(Device):
    platform = "android"

    KEYS = {"home": "KEYCODE_HOME", "back": "KEYCODE_BACK", "lock": "KEYCODE_POWER", "power": "KEYCODE_POWER",
            "volume_up": "KEYCODE_VOLUME_UP", "volume_down": "KEYCODE_VOLUME_DOWN",
            "app_switcher": "KEYCODE_APP_SWITCH", "return": "KEYCODE_ENTER", "enter": "KEYCODE_ENTER",
            "tab": "KEYCODE_TAB", "escape": "KEYCODE_ESCAPE", "backspace": "KEYCODE_DEL",
            "delete": "KEYCODE_FORWARD_DEL", "up": "KEYCODE_DPAD_UP", "down": "KEYCODE_DPAD_DOWN",
            "left": "KEYCODE_DPAD_LEFT", "right": "KEYCODE_DPAD_RIGHT", "menu": "KEYCODE_MENU"}

    def __init__(self, avd, serial, sdk, log):
        super().__init__(avd, log)
        self.avd = avd
        self.serial = serial
        self.sdk = sdk

    def describe(self):
        return {"platform": "android", "name": self.avd, "avd": self.avd, "serial": self.serial}

    def adb(self, *args, timeout=120, check=True, binary=False):
        return run([self.sdk.adb, "-s", self.serial] + list(args), timeout=timeout, check=check, binary=binary)

    def shell(self, script, timeout=120, check=True):
        return self.adb("shell", script, timeout=timeout, check=check)

    def screen_size(self):
        if self.last_screenshot_size:
            return self.last_screenshot_size
        _code, out, _err = self.shell("wm size")
        sizes = re.findall(r"(\d+)x(\d+)", out)
        if not sizes:
            raise Fail("adb shell wm size said no size")
        width, height = (int(v) for v in sizes[-1])   # the override, when there is one
        return width, height

    def screenshot(self, path):
        _code, data, _err = self.adb("exec-out", "screencap", "-p", timeout=60, binary=True)
        if not data.startswith(b"\x89PNG"):
            raise Fail("adb screencap gave no PNG")
        with open(path, "wb") as handle:
            handle.write(data)
        self.last_screenshot_size = (int.from_bytes(data[16:20], "big"), int.from_bytes(data[20:24], "big"))
        return path

    def tap(self, x, y):
        self.shell("input tap %d %d" % (round(x), round(y)))

    def swipe(self, x1, y1, x2, y2, duration_ms=300):
        self.shell("input swipe %d %d %d %d %d" % (round(x1), round(y1), round(x2), round(y2), int(duration_ms)))

    def long_press(self, x, y, duration_ms=1000):
        self.swipe(x, y, x, y, duration_ms)

    def type_text(self, text, key=None):
        lines = text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
        for index, line in enumerate(lines):
            if index:
                self.press("return")
            if not line:
                continue
            if any(ord(c) < 32 or ord(c) > 126 for c in line):
                raise Unsupported("adb's input text types ASCII alone; this text has other characters")
            # input text reads "%s" as a space and any other '%' as itself, so
            # a space is sent as "%s", and a "%s" of the text itself in two
            # calls ("...%", then "s..."): a '%' that ends a call is itself.
            # The device's shell reads the rest inside single quotes as it is.
            pieces = line.split("%s")
            for number, piece in enumerate(pieces):
                chunk = ("s" if number else "") + piece + ("%" if number < len(pieces) - 1 else "")
                if chunk:
                    escaped = chunk.replace(" ", "%s").replace("'", "'\\''")
                    self.shell("input text '%s'" % escaped)
        if key:
            self.press(key)

    def press(self, button):
        if button not in self.KEYS:
            raise Unsupported("an Android device has no %s key here" % button)
        self.shell("input keyevent %s" % self.KEYS[button])

    def install(self, path, grant_permissions=False):
        if not path.endswith(".apk"):
            raise Fail("an Android device installs an .apk, not %s" % path)
        _code, out, err = self.adb("install", "-r", *(["-g"] if grant_permissions else []), path, timeout=600)
        if "Failure" in out + err:
            raise Fail("adb install: %s" % (out + err).strip().splitlines()[-1])

    def launch(self, app, relaunch=False, arguments=None, environment=None, language=None, locale=None,
               time_zone=None):
        if arguments or environment:
            raise Unsupported("arguments and environment are for a simulated Apple device's app")
        if time_zone:
            raise Unsupported("an Android app has the system's time zone: set time_zone in settings")
        _check_word(app, r"[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+", "an Android package")
        tag = (locale or language or "").replace("_", "-")
        if tag:
            _check_word(tag, r"[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})*", "a language tag")
            self.shell("cmd locale set-app-locales %s --locales %s" % (app, tag))
        _code, out, _err = self.shell("cmd package resolve-activity --brief -a android.intent.action.MAIN "
                                      "-c android.intent.category.LAUNCHER %s | tail -n 1" % app)
        component = out.strip()
        if "/" not in component:
            raise Fail("%s has no launcher activity, or is not installed" % app)
        _code, out, _err = self.shell("am start -W %s-n %s" % ("-S " if relaunch else "", component))
        if "Error" in out or re.search(r"Status: (?!ok)", out):
            raise Fail("am start: %s" % out.strip().splitlines()[-1])
        total = re.search(r"TotalTime: (\d+)", out)
        return {"component": component, "launch_ms": int(total.group(1)) if total else None}

    def terminate(self, app):
        _check_word(app, r"[A-Za-z][A-Za-z0-9_.]*", "an Android package")
        self.shell("am force-stop %s" % app)

    def clear_data(self, app):
        _check_word(app, r"[A-Za-z][A-Za-z0-9_.]*", "an Android package")
        _code, out, _err = self.shell("pm clear %s" % app)
        if "Success" not in out:
            raise Fail("pm clear: %s" % (out.strip() or "failed"))

    def uninstall(self, app):
        _code, out, err = self.adb("uninstall", app)
        if "Success" not in out:
            raise Fail("adb uninstall: %s" % ((out + err).strip() or "failed"))

    def apply_settings(self, settings):
        """As simulator_settings sets them (DeviceControl, the same
        commands): one script for the device's shell."""
        settings = dict(settings or {})
        notes, script = [], []
        if "appearance" in settings:
            mode = {"dark": "yes", "light": "no", "auto": "auto"}.get(settings.pop("appearance"))
            if mode:
                script.append("cmd uimode night %s" % mode)
        animations = settings.pop("animations", None)
        scale = settings.pop("animation_scale", None)
        if animations is not None:
            scale = 0 if animations == "off" else 1
        if scale is not None:
            for key in ("window_animation_scale", "transition_animation_scale", "animator_duration_scale"):
                script.append("settings put global %s %s" % (key, _number(scale)))
        if settings.pop("reduce_motion", None) is not None:
            notes.append("reduce_motion is a simulated Apple device's; Android has animations")
        font_scale = settings.pop("font_scale", None)
        if font_scale is not None:
            script.append("settings put system font_scale %s" % _number(font_scale))
        if settings.pop("content_size", None):
            notes.append("content_size is a simulated Apple device's; Android has font_scale")
        bar = settings.pop("status_bar", None)
        demo = "am broadcast -a com.android.systemui.demo -e command "
        if bar == "clear":
            script.append(demo + "exit")
        elif bar:
            script += ["settings put global sysui_demo_allowed 1", demo + "enter",
                       demo + "notifications -e visible false"]
            if "time" in bar:
                clock = str(bar["time"])
                clock = clock[11:16] if "T" in clock else clock
                hours, minutes = clock.split(":")
                script.append(demo + "clock -e hhmm %02d%02d" % (int(hours), int(minutes)))
            if "battery_level" in bar or "battery_state" in bar:
                plugged = "false" if bar.get("battery_state", "discharging") == "discharging" else "true"
                script.append(demo + "battery -e level %d -e plugged %s" % (int(bar.get("battery_level", 100)),
                                                                              plugged))
            if "wifi_bars" in bar:
                script.append(demo + "network -e wifi show -e level %d" % int(bar["wifi_bars"]))
            if "cellular_bars" in bar or "data_network" in bar:
                network = bar.get("data_network")
                if network == "hide":
                    script.append(demo + "network -e mobile hide")
                else:
                    types = {"3g": "3g", "4g": "4g", "lte": "lte", "lte-a": "lte+", "lte+": "lte+", "5g": "5g",
                             "5g+": "5g+", "5g-uwb": "5g+", "5g-uc": "5g+", "wifi": "none"}
                    command = demo + "network -e mobile show -e level %d" % int(bar.get("cellular_bars", 4))
                    if network in types:
                        command += " -e datatype " + types[network]
                    script.append(command)
        zone = settings.pop("time_zone", None)
        if zone:
            _check_word(zone, r"[A-Za-z][A-Za-z0-9_+-]*(/[A-Za-z0-9_+-]+){0,2}", "an IANA time zone")
            script += ["settings put global auto_time_zone 0", "cmd alarm set-timezone %s" % zone]
        tag = settings.pop("locale", None) or settings.pop("language", None)
        settings.pop("language", None)
        if tag:
            tag = tag.replace("_", "-")
            _check_word(tag, r"[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})*", "a language tag")
            script.append("su 0 setprop persist.sys.locale %s" % tag)
            notes.append("the system locale needs a system image whose shell may become root, and a reboot; "
                         "give language to launch for one app")
        for key in settings:
            notes.append("%s is not a setting devqa knows" % key)
        if script:
            failures = []
            for line in script:
                code, out, err = self.shell(line, check=False)
                if code != 0 or "Exception" in out or "Error" in out:
                    failures.append("%s: %s" % (line, (err or out).strip().splitlines()[-1:] or ["failed"]))
            notes += ["not taken: " + f for f in failures]
        return notes

    def not_responding(self):
        """The process whose "isn't responding" dialog has the focus, or None
        (dumpsys window names it: "Application Not Responding: <process>")."""
        code, out, _err = self.shell("dumpsys window | grep mCurrentFocus", check=False, timeout=60)
        match = re.search(r"Application Not Responding: ([\w.:]+)", out)
        return match.group(1) if match else None

    def dismiss_not_responding(self):
        """Answer Wait in an "isn't responding" dialog that has the focus;
        the process it named, or None when there was none. Measured: right
        after a quick boot on a busy Mac, "System UI isn't responding" sat
        over every screen, dimming screenshots and dropping the demo status
        bar."""
        process = self.not_responding()
        if not process:
            return None
        for node in self.ui_nodes():
            if node["text"] == "Wait" or node["id"].endswith(":id/aerr_wait"):
                self.tap(node["x"] + node["w"] / 2.0, node["y"] + node["h"] / 2.0)
                break
        else:
            self.press("back")
        self.log("android", "%s: answered Wait to \"%s isn't responding\"" % (self.avd, process))
        return process

    def settle(self, timeout_s=120):
        """Wait until no "isn't responding" dialog has shown for three looks
        in a row, answering Wait to each; the processes that had one."""
        seen, quiet = [], 0
        deadline = time.monotonic() + timeout_s
        while quiet < 3 and time.monotonic() < deadline:
            process = self.dismiss_not_responding()
            if process:
                seen.append(process)
                quiet = 0
            else:
                quiet += 1
            time.sleep(3)
        return seen

    def ensure_status_bar(self, bar, tries=6, wait_s=5.0):
        """Set the demo status bar and read its clock back by OCR, setting it
        again until it shows: right after a boot from a snapshot SystemUI
        drops it (measured on API 35: the real clock a second later, and
        minutes later), while set on a device up for a while it stays. A note
        when it took more than one try, or never did; None otherwise."""
        clock = str(bar.get("time", "")) if isinstance(bar, dict) else ""
        want = re.sub(r"\D", "", clock[11:16] if "T" in clock else clock).lstrip("0")
        for attempt in range(tries):
            notes = self.apply_settings({"status_bar": bar})
            if not want:
                return "; ".join(notes) or None
            time.sleep(1.0)
            handle, path = tempfile.mkstemp(prefix="devqa-bar-", suffix=".png")
            os.close(handle)
            try:
                from . import imagediff
                self.screenshot(path)
                image = imagediff.load(path)
                imagediff.save_png(imagediff.crop(image, (0, 0, image.width, max(1, image.height // 16))), path)
                texts = [item["text"] for item in machelper.ocr(path)]
            finally:
                os.unlink(path)
            if any(want in re.sub(r"\D", "", text) for text in texts):
                return None if attempt == 0 else "the demo status bar showed at try %d" % (attempt + 1)
            self.dismiss_not_responding()
            self.log("android", "%s: the demo status bar is not showing (%s); setting it again"
                     % (self.avd, ", ".join(texts) or "no text"))
            time.sleep(wait_s)
        return "the demo status bar did not show %s after %d tries" % (clock, tries)

    def ui_nodes(self):
        """The UI's nodes, from uiautomator: each {"text", "id", "desc",
        "x", "y", "w", "h"} in pixels. Empty when uiautomator cannot dump the
        screen (it fails while the screen never goes idle)."""
        code, out, _err = self.shell("uiautomator dump /sdcard/devqa-ui.xml >/dev/null 2>&1 && "
                                     "cat /sdcard/devqa-ui.xml", check=False, timeout=60)
        if code != 0 or "<hierarchy" not in out:
            return []
        try:
            root = ElementTree.fromstring(out[out.index("<?xml") if "<?xml" in out else out.index("<hierarchy"):])
        except ElementTree.ParseError:
            return []
        nodes = []
        for node in root.iter("node"):
            bounds = re.findall(r"\d+", node.get("bounds", ""))
            if len(bounds) != 4:
                continue
            x1, y1, x2, y2 = (int(v) for v in bounds)
            nodes.append({"text": node.get("text", ""), "id": node.get("resource-id", ""),
                          "desc": node.get("content-desc", ""), "x": x1, "y": y1, "w": x2 - x1, "h": y2 - y1,
                          "clickable": node.get("clickable") == "true"})
        return nodes

    def texts(self, screenshot_path=None):
        """uiautomator's texts and descriptions, then OCR's for what it does
        not see (a web view's, a canvas's)."""
        found = []
        nodes = self.ui_nodes()
        # "<process> isn't responding" can come back during a test on a busy
        # Mac (measured: over Settings, hiding the text a step looked for).
        if any(node["id"].endswith(":id/aerr_wait") for node in nodes) and self.dismiss_not_responding():
            nodes = self.ui_nodes()
        for node in nodes:
            for value in (node["text"], node["desc"]):
                if value:
                    found.append({"text": value, "x": node["x"], "y": node["y"], "w": node["w"], "h": node["h"],
                                  "source": "ui"})
        try:
            found += super().texts(screenshot_path)
        except Fail as error:
            self.log("android", "OCR failed: %s" % error)
        return found

    def element(self, ident):
        """The centre of the element whose resource id (whole, or after
        ":id/") or content description is `ident`."""
        for node in self.ui_nodes():
            rid = node["id"]
            if ident in (rid, rid.split(":id/")[-1], node["desc"]):
                return node["x"] + node["w"] / 2.0, node["y"] + node["h"] / 2.0
        raise Fail("no element on screen has the id or description %s" % ident)

    def set_audio_input(self, name):
        # The way in meant for it is a helper in the guest, reached over adb,
        # that plays a clip into the device's microphone through Android's
        # AudioPolicy; until that is proven it is not offered.
        raise Unsupported("not available yet: an Android device's audio input cannot be fed from devqa")

    def host_pids(self):
        info = running_emulators().get(self.avd)
        return tree_of(info["pid"], process_table()) if info else []


def _number(value):
    text = ("%.3f" % float(value)).rstrip("0").rstrip(".")
    return text or "0"


def _check_word(value, pattern, what):
    if not isinstance(value, str) or not re.fullmatch(pattern, value):
        raise Fail("%r is not %s" % (value, what))


# ---- finding a device -------------------------------------------------------------------


def simulator_devices():
    _code, out, _err = run(["/usr/bin/xcrun", "simctl", "list", "devices", "-j"], timeout=120)
    devices = []
    for runtime, entries in json.loads(out).get("devices", {}).items():
        for entry in entries:
            if entry.get("isAvailable"):
                devices.append({"udid": entry["udid"], "name": entry["name"], "state": entry.get("state"),
                                "runtime": runtime})
    return devices


def busy_devices(panes):
    """The devices a pane not the tab's own shows: {"ios": {udid}, "android": {avd}}."""
    busy = {"ios": set(), "android": set()}
    for pane in panes:
        if pane.get("yours"):
            continue
        if pane.get("platform") == "android":
            if pane.get("avd") or pane.get("device"):
                busy["android"].add(pane.get("avd") or pane.get("device"))
        elif pane.get("udid"):
            busy["ios"].add(pane["udid"])
    return busy


def find_ios_pane(crtplus, wanted=None, exclude=(), open_pane=False, log=None, timeout_s=300):
    """A simulator pane of the tab devqa runs in, on a simulated Apple device
    no other pane shows: its pane entry. `wanted` names the device (its name
    or udid); `exclude` the udids taken already. With `open_pane`, one is
    opened on a free device when the tab has none. Busy when every fitting
    device is another's."""
    panes = crtplus.call("list_simulator_panes").get("panes", [])
    busy = busy_devices(panes)["ios"]

    def fits(pane):
        if pane.get("platform") == "android" or not pane.get("yours") or not pane.get("udid"):
            return False
        if pane["udid"] in busy or pane["udid"] in exclude:
            return False
        return not wanted or wanted in (pane["udid"], pane.get("device"))

    mine = [p for p in panes if fits(p)]
    mine.sort(key=lambda p: p.get("status") != "live")
    if mine:
        return _await_live(crtplus, mine[0], timeout_s)
    shown_by_others = [p for p in panes if p.get("udid") and p["udid"] in busy and
                       (not wanted or wanted in (p["udid"], p.get("device")))]
    if not open_pane:
        if shown_by_others:
            raise Busy("%s is shown by a pane that is not this tab's" % (wanted or "every simulated device"))
        raise Fail("this tab has no simulator pane on %s: open one (open_simulator_pane) on a device no other "
                   "pane shows, or set \"open_pane\": true in the profile" % (wanted or "a simulated device"))
    candidates = [d for d in simulator_devices()
                  if d["udid"] not in busy and d["udid"] not in exclude
                  and (not wanted or wanted in (d["udid"], d["name"]))]
    if not candidates:
        raise Busy("no simulated device %sis free" % ("named %s " % wanted if wanted else ""))
    candidates.sort(key=lambda d: d["state"] != "Booted")
    device = candidates[0]
    if log:
        log("ios", "opening a simulator pane on %s (%s)" % (device["name"], device["udid"]))
    opened = crtplus.call("open_simulator_pane", device=device["udid"])
    if isinstance(opened, dict) and "share" in opened:
        raise Busy("%s is another AI tool's: CRT Plus asked for it to be lent (Simulator Sharing)" % device["name"])
    return _await_live(crtplus, opened, timeout_s)


def _await_live(crtplus, pane, timeout_s):
    deadline = time.monotonic() + timeout_s
    while True:
        if pane.get("status") == "live":
            return pane
        if pane.get("status") in ("not booted",):
            crtplus.call("simulator_device", simulator=pane["simulator"], action="boot")
        if time.monotonic() > deadline:
            raise Fail("the simulator pane on %s did not come up live in %d seconds (it says %s)"
                       % (pane.get("device"), timeout_s, pane.get("status")))
        time.sleep(3)
        for entry in crtplus.call("list_simulator_panes").get("panes", []):
            if entry.get("simulator") == pane["simulator"]:
                pane = entry
                break
        else:
            raise Fail("the simulator pane was closed")


def android_busy(crtplus, avd):
    """Whether a pane not the tab's own shows AVD `avd` (CRT Plus panes only:
    an emulator another tool shows outside CRT Plus is not seen)."""
    if crtplus is None:
        return False
    try:
        panes = crtplus.call("list_simulator_panes").get("panes", [])
    except (Fail, ToolError):
        return False
    return avd in busy_devices(panes)["android"]
