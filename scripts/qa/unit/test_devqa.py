# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com
# https://github.com/hotbit9
"""devqa's own tests, with no device: python3 -m unittest discover -s unit
from scripts/qa. Fake devices stand in for real ones; the image code, the
scheduler, the diff pool's processes and the report run for real."""

import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))

from devqa import devices, imagediff, report, steps  # noqa: E402
from devqa.scheduler import Runner  # noqa: E402
from devqa.util import Busy, Fail, Unsupported, pick  # noqa: E402


def picture(width, height, colour=(255, 255, 255, 255), boxes=()):
    image = imagediff.Image(width, height, bytearray(bytes(colour) * (width * height)))
    for (x, y, w, h), fill in boxes:
        for row in range(y, y + h):
            start = (row * width + x) * 4
            image.pixels[start:start + w * 4] = bytes(fill) * w
    return image


class ImageTests(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.mkdtemp(prefix="devqa-unit-")

    def tearDown(self):
        shutil.rmtree(self.folder, ignore_errors=True)

    def test_png_round_trip_pure_python(self):
        image = picture(7, 5, (10, 20, 30, 255), [((1, 1, 3, 2), (200, 100, 50, 128))])
        path = os.path.join(self.folder, "a.png")
        imagediff.save_png(image, path)
        with open(path, "rb") as handle:
            back = imagediff.decode_png(handle.read())
        self.assertEqual((back.width, back.height), (7, 5))
        self.assertEqual(back.pixels, image.pixels)

    @unittest.skipUnless(os.path.exists("/usr/bin/sips"), "sips is macOS's")
    def test_sips_load_matches_the_pure_decoder(self):
        image = picture(33, 17, (0, 0, 255, 255), [((3, 4, 10, 5), (255, 0, 0, 255)),
                                                   ((20, 1, 5, 9), (0, 200, 0, 255))])
        path = os.path.join(self.folder, "b.png")
        imagediff.save_png(image, path)
        loaded = imagediff.load(path)
        self.assertEqual((loaded.width, loaded.height), (33, 17))
        self.assertEqual(loaded.pixel(5, 6)[:3], (255, 0, 0))
        self.assertEqual(loaded.pixel(21, 2)[:3], (0, 200, 0))
        self.assertEqual(loaded.pixel(0, 0)[:3], (0, 0, 255))
        self.assertEqual(bytes(loaded.pixels), bytes(image.pixels))

    def test_compare_identical_passes(self):
        a = picture(40, 30)
        result, diff = imagediff.compare(a, a.copy())
        self.assertTrue(result["passed"])
        self.assertEqual(result["diff_pixels"], 0)
        self.assertIsNotNone(diff)

    def test_compare_counts_pixels_over_tolerance(self):
        a = picture(40, 30)
        b = picture(40, 30, boxes=[((0, 0, 10, 3), (0, 0, 0, 255)), ((20, 20, 2, 2), (250, 250, 250, 255))])
        result, diff = imagediff.compare(a, b, tolerance=8, max_diff_ratio=0.01)
        self.assertFalse(result["passed"])
        self.assertEqual(result["diff_pixels"], 30)       # the 250s are within 8
        self.assertEqual(result["diff_box"], [0, 0, 10, 3])
        self.assertEqual(diff.pixel(0, 0), (255, 0, 0, 255))
        loose, _ = imagediff.compare(a, b, tolerance=255)
        self.assertTrue(loose["passed"])

    def test_masks_leave_rectangles_out(self):
        a = picture(100, 50)
        b = picture(100, 50, boxes=[((0, 0, 100, 5), (0, 0, 0, 255))])
        unmasked, _ = imagediff.compare(a, b)
        self.assertFalse(unmasked["passed"])
        masked, _ = imagediff.compare(a, b, masks=[{"frac": [0, 0, 1, 0.1]}])
        self.assertTrue(masked["passed"])
        self.assertEqual(masked["compared_pixels"], 100 * 45)
        by_pixels, _ = imagediff.compare(a, b, masks=[[0, 0, 100, 5]])
        self.assertTrue(by_pixels["passed"])

    def test_sizes_differ(self):
        result, diff = imagediff.compare(picture(10, 10), picture(10, 11))
        self.assertFalse(result["passed"])
        self.assertIsNone(diff)
        self.assertIn("sizes differ", result["reason"])

    def test_side_by_side_scales_to_the_shortest(self):
        out = imagediff.side_by_side([picture(10, 20), picture(30, 40), None], gap=4)
        self.assertEqual((out.width, out.height), (10 + 4 + 15, 20))


class SmallTests(unittest.TestCase):
    def test_pick(self):
        self.assertEqual(pick({"ios": 1, "android": 2}, "android"), 2)
        self.assertIsNone(pick({"ios": 1}, "android"))
        self.assertEqual(pick({"x": 1}, "ios"), {"x": 1})
        self.assertEqual(pick("same", "ios"), "same")

    def test_check_test_finds_mistakes(self):
        test = {"steps": [{"step": "tap", "colour": 1}, {"step": "screenshot"}, {"step": "fly"},
                          {"step": "wait", "seconds": 1, "platform": "windows"}]}
        problems = steps.check_test(test, "t")
        self.assertTrue(any("takes no 'colour'" in p for p in problems))
        self.assertTrue(any("needs 'name'" in p for p in problems))
        self.assertTrue(any("no step 'fly'" in p for p in problems))
        self.assertTrue(any("platform is ios or android" in p for p in problems))

    def test_content_size(self):
        self.assertEqual(devices.content_size_for(1.0), "large")
        self.assertEqual(devices.content_size_for(0.8), "extra-small")
        self.assertEqual(devices.content_size_for(2.0), "accessibility-large")

    def test_busy_devices(self):
        panes = [{"udid": "A", "yours": True}, {"udid": "B", "yours": False},
                 {"platform": "android", "avd": "P", "yours": False}, {"platform": "android", "avd": "Q",
                                                                       "yours": True}]
        self.assertEqual(devices.busy_devices(panes), {"ios": {"B"}, "android": {"P"}})

    def test_running_emulators_reads_discovery_files(self):
        folder = tempfile.mkdtemp(prefix="devqa-avd-")
        try:
            with open(os.path.join(folder, "pid_%d.ini" % os.getpid()), "w") as handle:
                handle.write("avd.name=QA_Test\nport.serial=5580\ngrpc.port=8580\n"
                             "cmdline=\"/sdk/emulator/qemu\" \"-avd\" \"QA_Test\" \"-no-window\"\n")
            with open(os.path.join(folder, "pid_999999.ini"), "w") as handle:
                handle.write("avd.name=Gone\nport.serial=5582\n")
            with mock.patch.object(devices, "DISCOVERY", folder):
                found = devices.running_emulators()
            self.assertEqual(list(found), ["QA_Test"])
            self.assertEqual(found["QA_Test"]["serial"], "emulator-5580")
            self.assertEqual(found["QA_Test"]["grpc_port"], 8580)
            self.assertEqual(found["QA_Test"]["arguments"][1:], ["-avd", "QA_Test", "-no-window"])
        finally:
            shutil.rmtree(folder)


class AndroidCommandTests(unittest.TestCase):
    """What AndroidDevice asks the device's shell, with adb faked."""

    def setUp(self):
        sdk = mock.Mock()
        sdk.adb = "/bin/echo"
        self.device = devices.AndroidDevice("QA", "emulator-5580", sdk, lambda *a: None)
        self.lines = []

        def shell(script, timeout=120, check=True):
            self.lines.append(script)
            return 0, "", ""
        self.device.shell = shell

    def test_type_text_escapes(self):
        self.device.type_text("it's 100% ok\n50%sale")
        self.assertEqual(self.lines, ["input text 'it'\\''s%s100%%sok'", "input keyevent KEYCODE_ENTER",
                                      "input text '50%'", "input text 'sale'"])
        with self.assertRaises(Unsupported):
            self.device.type_text("café")

    def test_settings_script(self):
        notes = self.device.apply_settings({
            "animations": "off", "appearance": "dark", "font_scale": 1.3, "time_zone": "Europe/Paris",
            "status_bar": {"time": "9:41", "battery_level": 80, "battery_state": "charging", "wifi_bars": 3},
            "content_size": "large"})
        self.assertIn("cmd uimode night yes", self.lines)
        self.assertIn("settings put global window_animation_scale 0", self.lines)
        self.assertIn("settings put global animator_duration_scale 0", self.lines)
        self.assertIn("settings put system font_scale 1.3", self.lines)
        self.assertIn("cmd alarm set-timezone Europe/Paris", self.lines)
        demo = "am broadcast -a com.android.systemui.demo -e command "
        self.assertIn(demo + "clock -e hhmm 0941", self.lines)
        self.assertIn(demo + "battery -e level 80 -e plugged true", self.lines)
        self.assertIn(demo + "network -e wifi show -e level 3", self.lines)
        self.assertTrue(any("content_size" in note for note in notes))

    def test_settings_refuse_bad_words(self):
        with self.assertRaises(Fail):
            self.device.apply_settings({"time_zone": "x; reboot"})
        with self.assertRaises(Fail):
            self.device.launch("com.example; rm", language=None)

    def test_not_responding_dialog_is_answered_wait(self):
        focus = ["  mCurrentFocus=Window{defa257 u0 Application Not Responding: com.android.systemui}"]
        self.device.shell = lambda script, timeout=120, check=True: (0, focus[0] if "mCurrentFocus" in script
                                                                     else "", "")
        self.device.ui_nodes = lambda: [
            {"text": "Close app", "id": "android:id/aerr_close", "desc": "", "x": 0, "y": 100, "w": 200, "h": 40},
            {"text": "Wait", "id": "android:id/aerr_wait", "desc": "", "x": 0, "y": 140, "w": 200, "h": 40}]
        taps = []
        self.device.tap = lambda x, y: taps.append((x, y))
        self.assertEqual(self.device.dismiss_not_responding(), "com.android.systemui")
        self.assertEqual(taps, [(100.0, 160.0)])
        focus[0] = "  mCurrentFocus=Window{deb1fb4 u0 com.android.settings/com.android.settings.Settings}"
        self.assertIsNone(self.device.dismiss_not_responding())
        self.assertEqual(len(taps), 1)

    def test_status_bar_is_set_again_until_its_clock_shows(self):
        folder = tempfile.mkdtemp(prefix="devqa-bar-")
        try:
            def screenshot(path):
                imagediff.save_png(picture(32, 64), path)
                return path
            self.device.screenshot = screenshot
            self.device.dismiss_not_responding = lambda: None
            reads = [[{"text": "10:26"}], [], [{"text": "9:41"}]]
            with mock.patch.object(devices.machelper, "ocr", side_effect=lambda path: reads.pop(0)), \
                    mock.patch.object(devices.time, "sleep"):
                note = self.device.ensure_status_bar({"time": "9:41"})
            self.assertEqual(note, "the demo status bar showed at try 3")
            self.assertEqual(sum("clock -e hhmm 0941" in line for line in self.lines), 3)
            with mock.patch.object(devices.machelper, "ocr", return_value=[{"text": "10:26"}]), \
                    mock.patch.object(devices.time, "sleep"):
                self.assertIn("did not show", self.device.ensure_status_bar({"time": "9:41"}, tries=2))
        finally:
            shutil.rmtree(folder)


class IosDeviceTests(unittest.TestCase):
    def test_host_pids_is_the_devices_launchd_sim_tree(self):
        udid = "8850EEDC-BFBA-4F14-AF6D-1BF8F280DBB7"
        table = {1: (0, "launchd"),
                 50: (1, "launchd_sim /Users/x/Library/Developer/CoreSimulator/Devices/%s/data/var/run/"
                         "launchd_bootstrap.plist" % udid),
                 51: (50, "SpringBoard"), 52: (51, "Preferences"),
                 60: (1, "launchd_sim /Users/x/Library/Developer/CoreSimulator/Devices/OTHER/data/x.plist"),
                 61: (60, "SpringBoard")}
        device = devices.IosDevice.__new__(devices.IosDevice)
        device.udid = udid.lower()
        with mock.patch.object(devices, "process_table", return_value=table):
            self.assertEqual(device.host_pids(), [50, 51, 52])


# ---- the whole run, with fake devices ---------------------------------------------------

class FakeDevice(devices.Device):
    """A device whose screen is a picture the test sets."""

    def __init__(self, platform, name, folder):
        super().__init__(name, lambda *a: None)
        self.platform = platform
        self.screen = picture(60, 120)
        self.text = []
        self.taps = []
        self.inputs = []

    def describe(self):
        return {"platform": self.platform, "name": self.name}

    def screen_size(self):
        return (30, 60) if self.platform == "ios" else (60, 120)

    def pixels_per_unit(self):
        return 2.0 if self.platform == "ios" else 1.0

    def screenshot(self, path):
        imagediff.save_png(self.screen, path)
        self.last_screenshot_size = (self.screen.width, self.screen.height)
        return path

    def texts(self, screenshot_path=None):
        return [dict(item) for item in self.text]

    def tap(self, x, y):
        self.taps.append((x, y))

    def swipe(self, *args):
        self.taps.append(("swipe",) + args)

    def launch(self, app, **kwargs):
        return {"app": app}

    def terminate(self, app):
        pass

    def apply_settings(self, settings):
        return ["fake: %s" % ", ".join(sorted(settings))]

    def set_audio_input(self, name):
        if self.platform == "android":
            raise Unsupported("not available yet")
        self.inputs.append(name)
        return {"name": name}

    def host_pids(self):
        return []


class FakeProvider:
    def __init__(self, fakes, busy_times=0):
        self.fakes = fakes
        self.busy_times = busy_times
        self.prepared = []

    def prepare(self, slot, taken_udids):
        if self.busy_times:
            self.busy_times -= 1
            raise Busy("shown by another pane")
        slot.device = self.fakes[slot.platform]
        self.prepared.append(slot.platform)
        return slot.device

    def close(self, slot):
        pass

    def close_all(self):
        pass


PROFILE = {"name": "unit", "max_concurrent": {"ios": 1, "android": 1}, "load_threshold": 0,
           "devices": {"ios": [{"name": "fake-iphone"}], "android": [{"name": "fake-pixel"}]},
           "audio": {"input": "Fake Input"}}


class RunTests(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.mkdtemp(prefix="devqa-run-")
        self.tests_folder = os.path.join(self.folder, "tests")
        os.makedirs(self.tests_folder)
        self.fakes = {"ios": FakeDevice("ios", "Fake iPhone", self.folder),
                      "android": FakeDevice("android", "Fake Pixel", self.folder)}

    def tearDown(self):
        shutil.rmtree(self.folder, ignore_errors=True)

    def make_test(self, **fields):
        test = {"name": "t", "_file": os.path.join(self.tests_folder, "t.json"), "_folder": self.tests_folder}
        test.update(fields)
        return test

    def run_tests(self, tests, profile=None, diff_workers=0, provider=None, **options):
        out = tempfile.mkdtemp(dir=self.folder, prefix="run-")
        options = dict({"diff_workers": diff_workers, "sample_cpu": False}, **options)
        runner = Runner(dict(profile or PROFILE), tests, options, lambda *a: None, out,
                        provider or FakeProvider(self.fakes))
        summary = runner.run()
        report.write(out, summary)
        return summary, out

    def test_baseline_then_pass_then_fail(self):
        test = self.make_test(platforms="both", app={"ios": "com.example", "android": "com.example.app"},
                         steps=[{"step": "launch", "wait_s": 0}, {"step": "screenshot", "name": "home"},
                                {"step": "compare", "name": "home"}])
        summary, _ = self.run_tests([test])
        steps_ios = summary["tests"][0]["platforms"]["ios"]["steps"]
        self.assertEqual(steps_ios[2]["status"], "baseline_created")
        self.assertEqual(summary["tests"][0]["status"], "passed")
        baseline = os.path.join(self.tests_folder, "baselines", "ios", "Fake-iPhone", "t", "home.png")
        self.assertTrue(os.path.exists(baseline))

        summary, _ = self.run_tests([test])
        self.assertEqual(summary["tests"][0]["status"], "passed")
        self.assertEqual(summary["tests"][0]["platforms"]["android"]["steps"][2]["status"], "passed")

        self.fakes["android"].screen = picture(60, 120, boxes=[((0, 0, 30, 30), (0, 0, 0, 255))])
        summary, out = self.run_tests([test], diff_workers=1)    # the diff in another process
        android = summary["tests"][0]["platforms"]["android"]
        self.assertEqual(android["status"], "failed")
        self.assertEqual(android["steps"][2]["details"]["diff_pixels"], 900)
        self.assertTrue(os.path.exists(os.path.join(out, android["steps"][2]["details"]["compare"])))
        self.assertEqual(summary["tests"][0]["platforms"]["ios"]["status"], "passed")
        self.assertEqual(summary["tests"][0]["status"], "failed")
        side = summary["tests"][0]["cross_platform"]
        self.assertEqual([item["name"] for item in side], ["home"])
        self.assertTrue(os.path.exists(os.path.join(out, side[0]["side_by_side"])))
        with open(os.path.join(out, "report.md")) as handle:
            text = handle.read()
        self.assertIn("t: FAIL", text)
        self.assertIn("baseline | actual | diff", text)

    def test_tap_text_and_points(self):
        self.fakes["ios"].text = [{"text": "Sign in", "x": 10, "y": 20, "w": 10, "h": 4}]
        test = self.make_test(platforms="ios", steps=[
            {"step": "tap_text", "text": "sign IN"},
            {"step": "tap", "x": 40, "y": 60, "pixels": True},
            {"step": "tap", "rel": [0.5, 0.5]},
            {"step": "assert_text", "text": "Nowhere", "soft": True},
            {"step": "assert_text", "text": "Sign in"}])
        summary, _ = self.run_tests([test])
        self.assertEqual(self.fakes["ios"].taps, [(15.0, 22.0), (20.0, 30.0), (15.0, 30.0)])
        steps_ios = summary["tests"][0]["platforms"]["ios"]["steps"]
        self.assertEqual([s["status"] for s in steps_ios], ["passed", "passed", "passed", "failed", "passed"])
        self.assertEqual(summary["tests"][0]["status"], "failed")

    def test_unsupported_stops_that_platform_alone(self):
        test = self.make_test(platforms="both", steps=[
            {"step": "tap_element", "id": "login"},
            {"step": "wait", "seconds": 0}])
        self.fakes["android"].element = lambda ident: (1, 2)
        summary, _ = self.run_tests([test])
        result = summary["tests"][0]
        self.assertEqual(result["platforms"]["ios"]["status"], "unsupported")
        self.assertEqual(result["platforms"]["ios"]["steps"][1]["status"], "not run")
        self.assertEqual(result["platforms"]["android"]["status"], "passed")
        self.assertEqual(result["status"], "unsupported")

    def test_platform_only_values_skip_elsewhere(self):
        test = self.make_test(platforms="both", steps=[{"step": "press", "button": {"android": "back"}}])
        summary, _ = self.run_tests([test])
        self.assertEqual(summary["tests"][0]["platforms"]["ios"]["steps"][0]["status"], "skipped")

    def test_audio_tests_take_turns(self):
        clip = os.path.join(self.tests_folder, "clip.wav")
        open(clip, "wb").close()
        playing, most = [0], [0]
        lock = threading.Lock()

        def fake_play(path, device):
            with lock:
                playing[0] += 1
                most[0] = max(most[0], playing[0])
            time.sleep(0.2)
            with lock:
                playing[0] -= 1
            return 0.2

        tests = [self.make_test(name="voice-ios", platforms="ios",
                           steps=[{"step": "play_audio", "clip": "clip.wav", "wait_after_s": 0}]),
                 self.make_test(name="voice-both", platforms="both",
                           steps=[{"step": "play_audio", "clip": "clip.wav", "wait_after_s": 0,
                                   "platform": "ios"}]),
                 self.make_test(name="voice-android", platforms="android",
                           steps=[{"step": "play_audio", "clip": "clip.wav", "wait_after_s": 0}])]
        with mock.patch.object(steps.machelper, "play", fake_play):
            summary, _ = self.run_tests(tests)
        self.assertEqual(most[0], 1)
        self.assertEqual(self.fakes["ios"].inputs, ["Fake Input", "Fake Input"])
        statuses = {t["name"]: t["status"] for t in summary["tests"]}
        self.assertEqual(statuses, {"voice-ios": "passed", "voice-both": "passed", "voice-android": "unsupported"})

    def test_a_free_device_runs_the_next_test_that_fits(self):
        launched = []
        for platform in ("ios", "android"):
            self.fakes[platform].launch = lambda app, **kwargs: launched.append(app) or {"app": app}
        tests = [self.make_test(name="android-long", platforms="android",
                                steps=[{"step": "wait", "seconds": 0.6}]),
                 self.make_test(name="both", platforms="both", steps=[{"step": "launch", "app": "both"}]),
                 self.make_test(name="ios-quick", platforms="ios", steps=[{"step": "launch", "app": "ios-quick",
                                                                           "wait_s": 0}])]
        summary, _ = self.run_tests(tests)
        # ios-quick goes ahead of both, which waits for the Android device
        # without holding the iPhone; both then launches on each.
        self.assertEqual(launched, ["ios-quick", "both", "both"])
        self.assertEqual([t["status"] for t in summary["tests"]], ["passed"] * 3)

    def test_busy_waits_or_refuses(self):
        test = self.make_test(platforms="ios", steps=[{"step": "wait", "seconds": 0}])
        profile = dict(PROFILE, busy_poll_s=0.05, busy_wait_s=5)
        summary, _ = self.run_tests([test], profile=profile, provider=FakeProvider(self.fakes, busy_times=2))
        self.assertEqual(summary["tests"][0]["status"], "passed")
        profile = dict(PROFILE, on_busy="refuse")
        summary, _ = self.run_tests([test], profile=profile, provider=FakeProvider(self.fakes, busy_times=1))
        self.assertEqual(summary["tests"][0]["status"], "busy")

    def test_load_gate_gives_up(self):
        test = self.make_test(platforms="ios", steps=[{"step": "wait", "seconds": 0}])
        profile = dict(PROFILE, load_threshold=0.0001, load_max_wait_s=0, load_poll_s=0.01)
        with mock.patch("devqa.scheduler.load_average", return_value=(5.0, 5.0, 5.0)):
            summary, _ = self.run_tests([test], profile=profile)
        self.assertEqual(summary["tests"][0]["status"], "load")


@unittest.skipUnless(shutil.which("xcrun") and shutil.which("qlmanage"), "needs Xcode and Quick Look")
class OcrTests(unittest.TestCase):
    def test_reads_rendered_text(self):
        from devqa import machelper
        folder = tempfile.mkdtemp(prefix="devqa-ocr-")
        try:
            source = os.path.join(folder, "words.txt")
            with open(source, "w") as handle:
                handle.write("General settings\nSoftware Update\n")
            subprocess.run(["qlmanage", "-t", "-s", "800", "-o", folder, source], capture_output=True, timeout=60)
            image = source + ".png"
            self.assertTrue(os.path.exists(image), "Quick Look rendered no thumbnail")
            words = " ".join(item["text"] for item in machelper.ocr(image))
            self.assertIn("General settings", words)
            self.assertIn("Update", words)   # small rendering: "Software" once read "Sottware"
        finally:
            shutil.rmtree(folder, ignore_errors=True)


class CliTests(unittest.TestCase):
    def test_dry_run_of_the_examples(self):
        script = os.path.join(os.path.dirname(HERE), "devqa.py")
        done = subprocess.run([sys.executable, script, "run", os.path.join(os.path.dirname(HERE), "tests"),
                               "--dry-run"], capture_output=True, text=True, timeout=120)
        self.assertEqual(done.returncode, 0, done.stderr)
        plan = json.loads(done.stdout)
        self.assertEqual(sorted(t["name"] for t in plan["tests"]),
                         ["android_settings_display", "both_settings_home", "ios_settings_general"])

    def test_dry_run_refuses_a_misspelt_step(self):
        folder = tempfile.mkdtemp(prefix="devqa-cli-")
        try:
            path = os.path.join(folder, "bad.json")
            with open(path, "w") as handle:
                json.dump({"platforms": "ios", "steps": [{"step": "tap", "xx": 1}]}, handle)
            script = os.path.join(os.path.dirname(HERE), "devqa.py")
            done = subprocess.run([sys.executable, script, "run", path, "--dry-run"], capture_output=True,
                                  text=True, timeout=120)
            self.assertEqual(done.returncode, 2)
            self.assertIn("takes no 'xx'", done.stderr)
        finally:
            shutil.rmtree(folder)


if __name__ == "__main__":
    unittest.main()
