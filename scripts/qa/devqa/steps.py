# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com
# https://github.com/hotbit9
"""The steps a test is made of: one function a step, registered by name.

    from devqa.steps import step

    @step("open_settings", optional=("section",))
    def open_settings(ctx, args):
        \"\"\"Open the app's settings, at `section` if given.\"\"\"
        ctx.device.tap(*ctx.point(args, "gear"))
        return {"section": args.get("section")}

A step function takes the StepContext (the device, the test, the run) and the
step's arguments, each already picked for the platform it runs on; it returns
a dict of details for the report, or None. It raises Fail when the step
failed, Unsupported when it cannot be done on this platform. `required` and
`optional` name its arguments, so a test with a misspelt one is refused
before it runs (devqa.py run --dry-run checks them).
"""

import os
import re
import shutil
import time

from . import machelper
from .util import PLATFORMS, Fail, Unsupported, pick, slug

STEPS = {}

# Every step takes these besides its own.
COMMON = ("step", "platform", "optional", "soft", "note")


class StepInfo:
    def __init__(self, name, function, platforms, required, optional):
        self.name = name
        self.function = function
        self.platforms = tuple(platforms)
        self.required = tuple(required)
        self.optional = tuple(optional)
        self.doc = (function.__doc__ or "").strip()

    def check(self, args, where):
        """The problems with `args` for this step, as a list of words."""
        problems = []
        known = set(COMMON) | set(self.required) | set(self.optional)
        for key in args:
            if key not in known:
                problems.append("%s: %s takes no %r (it takes %s)" % (where, self.name, key,
                                                                      ", ".join(self.required + self.optional) or
                                                                      "nothing"))
        for key in self.required:
            if key not in args:
                problems.append("%s: %s needs %r" % (where, self.name, key))
        return problems


def step(name, platforms=PLATFORMS, required=(), optional=()):
    """Register a step function under `name`."""
    def register(function):
        STEPS[name] = StepInfo(name, function, platforms, required, optional)
        return function
    return register


def load_step_file(path):
    """Run a Python file that registers more steps with @step."""
    import importlib.util
    spec = importlib.util.spec_from_file_location("devqa_steps_" + slug(os.path.basename(path)), path)
    if spec is None or spec.loader is None:
        raise Fail("%s cannot be loaded as steps" % path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)


class StepContext:
    """What a step works with: `device`, `test` (the test's JSON), `runner`
    (the run: its options, its log, its diff pool), and this platform's
    screenshots so far."""

    def __init__(self, runner, test, device, folder):
        self.runner = runner
        self.test = test
        self.device = device
        self.platform = device.platform
        self.folder = folder
        self.screenshots = {}
        self.pending = []      # (step record, future) resolved once the test has run
        self.index = 0

    def log(self, message):
        self.runner.log("%s/%s" % (self.test["name"], self.platform), message)

    def app(self, args):
        app = args.get("app") or pick(self.test.get("app"), self.platform)
        if not app:
            raise Fail("no app: give app in the step or the test")
        return app

    def path_of(self, value):
        """A path in a test, from the test file's folder."""
        if not value:
            return value
        value = os.path.expanduser(value)
        return value if os.path.isabs(value) else os.path.join(self.test["_folder"], value)

    def shot_path(self, name):
        return os.path.join(self.folder, "%02d-%s.png" % (self.index, slug(name)))

    def take_screenshot(self, name):
        path = self.device.screenshot(self.shot_path(name))
        self.screenshots[name] = path
        return path

    def point(self, args, what="the point"):
        """x, y from a step in tap units: x and y as they are (points on a
        simulated Apple device, pixels on Android); with "pixels": true, the
        screenshot's pixels; "rel": [fx, fy], fractions of the screen."""
        if "rel" in args:
            fx, fy = args["rel"]
            width, height = self.device.screen_size()
            return fx * width, fy * height
        if "x" not in args or "y" not in args:
            raise Fail("%s needs x and y, or rel" % what)
        x, y = float(args["x"]), float(args["y"])
        if args.get("pixels"):
            if not self.device.last_screenshot_size:
                self.device.screenshot(self.shot_path("scale"))
            scale = self.device.pixels_per_unit()
            x, y = x / scale, y / scale
        return x, y

    def defer(self, record, future):
        record["status"] = "pending"
        self.pending.append((record, future))


# ---- finding text -----------------------------------------------------------------------

def _normal(text):
    return re.sub(r"\s+", " ", text).strip().casefold()


def find_text(ctx, text, exact=False, timeout_s=0.0, gone=False):
    """The texts on the screen matching `text` (Fail when none, before
    timeout_s), each with its centre; with `gone`, waits for none to match."""
    wanted = _normal(text)
    deadline = time.monotonic() + float(timeout_s or 0)
    while True:
        found = [item for item in ctx.device.texts()
                 if (_normal(item["text"]) == wanted if exact else wanted in _normal(item["text"]))]
        if bool(found) != bool(gone):
            found.sort(key=lambda item: (round(item["y"]), item["x"]))
            for item in found:
                item["cx"] = item["x"] + item["w"] / 2.0
                item["cy"] = item["y"] + item["h"] / 2.0
            return found
        if time.monotonic() >= deadline:
            if gone:
                raise Fail("%r is still on the screen" % text)
            raise Fail("%r is not on the screen" % text)
        time.sleep(1.0)


# ---- the steps --------------------------------------------------------------------------

@step("launch", optional=("app", "relaunch", "arguments", "environment", "language", "locale", "time_zone",
                          "wait_s"))
def launch(ctx, args):
    """Launch the app (its bundle id or package, from the test's app when not
    given); relaunch (true by default) ends it first. A simulated Apple
    device's app may get arguments, environment, and language, locale and
    time_zone for this launch alone; an Android app language or locale, its
    own from then on. Waits wait_s (2) afterwards."""
    details = ctx.device.launch(ctx.app(args), relaunch=args.get("relaunch", True),
                                arguments=args.get("arguments"), environment=args.get("environment"),
                                language=args.get("language"), locale=args.get("locale"),
                                time_zone=args.get("time_zone"))
    time.sleep(float(args.get("wait_s", 2)))
    return details


@step("terminate", optional=("app",))
def terminate(ctx, args):
    """End the app."""
    ctx.device.terminate(ctx.app(args))


@step("install", required=("path",), optional=("grant_permissions",))
def install(ctx, args):
    """Install an app: an .app or .ipa on a simulated Apple device, an .apk
    on Android, from the test file's folder when the path is relative;
    grant_permissions grants an Android app every runtime permission."""
    path = ctx.path_of(args["path"])
    if not os.path.exists(path):
        raise Fail("there is no %s" % path)
    ctx.device.install(path, grant_permissions=bool(args.get("grant_permissions")))
    return {"path": path}


@step("uninstall", optional=("app",))
def uninstall(ctx, args):
    """Uninstall the app."""
    ctx.device.uninstall(ctx.app(args))


@step("clear_data", optional=("app",))
def clear_data(ctx, args):
    """Give the app back its state as installed: Android clears its data; a
    simulated Apple device's app is copied out, uninstalled and installed
    again from the copy."""
    ctx.device.clear_data(ctx.app(args))


@step("tap", optional=("x", "y", "rel", "pixels", "text", "element", "exact", "index", "timeout_s", "scroll"))
def tap(ctx, args):
    """Tap: at x, y (tap units; see point), at rel [fx, fy], on the text
    `text` (as tap_text), or on the element `element` (as tap_element)."""
    if "text" in args:
        return tap_text(ctx, args)
    if "element" in args:
        return tap_element(ctx, {"id": args["element"]})
    x, y = ctx.point(args)
    ctx.device.tap(x, y)
    return {"x": round(x, 1), "y": round(y, 1)}


@step("tap_text", required=("text",), optional=("exact", "index", "timeout_s", "scroll"))
def tap_text(ctx, args):
    """Tap the centre of text on the screen: the first match from the top,
    or the index-th (0 the first); exact matches the whole text, else a part
    of it, case left out either way. Read by OCR from a screenshot (and on
    Android, uiautomator's texts first). Waits up to timeout_s (5) for it;
    with scroll, swipes up (scrolling down) that many times at most until it
    shows."""
    scrolls = int(args.get("scroll", 0))
    for attempt in range(scrolls + 1):
        try:
            found = find_text(ctx, args["text"], exact=args.get("exact", False),
                              timeout_s=args.get("timeout_s", 5) if attempt == 0 else 0)
            break
        except Fail:
            if attempt == scrolls:
                raise
            width, height = ctx.device.screen_size()
            # A slow drag: a short one can reach a starved emulator with no
            # move in it, as a tap (measured once at load 25-48).
            ctx.device.swipe(width * 0.5, height * 0.7, width * 0.5, height * 0.35, 800)
            time.sleep(1.0)
    index = int(args.get("index", 0))
    if index >= len(found):
        raise Fail("%r is on the screen %d times, not %d" % (args["text"], len(found), index + 1))
    item = found[index]
    ctx.device.tap(item["cx"], item["cy"])
    return {"x": round(item["cx"], 1), "y": round(item["cy"], 1), "matched": item["text"],
            "source": item.get("source"), "scrolled": attempt}


@step("tap_element", required=("id",))
def tap_element(ctx, args):
    """Tap the element with this resource id or content description, from
    uiautomator: Android only. A simulated Apple device's accessibility tree
    is not reachable from the Mac without XCUITest or idb: tap_text there."""
    if not hasattr(ctx.device, "element"):
        raise Unsupported("tap_element needs the UI's elements, which a simulated Apple device does not give the "
                          "Mac without XCUITest or idb: use tap_text or x, y")
    x, y = ctx.device.element(args["id"])
    ctx.device.tap(x, y)
    return {"x": round(x, 1), "y": round(y, 1)}


@step("long_press", optional=("x", "y", "rel", "pixels", "duration_ms"))
def long_press(ctx, args):
    """Press and hold at x, y (or rel) for duration_ms (1000)."""
    x, y = ctx.point(args)
    ctx.device.long_press(x, y, args.get("duration_ms", 1000))


@step("type", optional=("text", "key"))
def type_(ctx, args):
    """Type text into what has the keyboard focus (tap a field first), then
    press key, if given (return, tab, escape, backspace, delete, an arrow).
    A simulated Apple device types through CRT Plus, which needs "Let AI
    tools type instructions into other tabs" on in Settings > AI; Android
    through adb, ASCII alone."""
    if not args.get("text") and not args.get("key"):
        raise Fail("type needs text, key or both")
    ctx.device.type_text(args.get("text") or "", key=args.get("key"))


@step("press", required=("button",))
def press(ctx, args):
    """Press a button: home, lock, volume_up, volume_down, app_switcher; back
    on Android; or a key (return, tab, escape, backspace, delete)."""
    ctx.device.press(args["button"])


@step("swipe", optional=("x1", "y1", "x2", "y2", "from", "to", "direction", "duration_ms", "pixels"))
def swipe(ctx, args):
    """Swipe from x1, y1 to x2, y2 (tap units), or from [fx, fy] to [fx, fy]
    (fractions of the screen), or in a direction (up, down, left, right)
    across the middle of the screen; over duration_ms (300). Swipe up to
    scroll a list down."""
    width, height = ctx.device.screen_size()
    if "direction" in args:
        ends = {"up": ((0.5, 0.75), (0.5, 0.25)), "down": ((0.5, 0.25), (0.5, 0.75)),
                "left": ((0.8, 0.5), (0.2, 0.5)), "right": ((0.2, 0.5), (0.8, 0.5))}
        if args["direction"] not in ends:
            raise Fail("direction is up, down, left or right")
        (fx1, fy1), (fx2, fy2) = ends[args["direction"]]
        x1, y1, x2, y2 = fx1 * width, fy1 * height, fx2 * width, fy2 * height
    elif "from" in args and "to" in args:
        x1, y1 = args["from"][0] * width, args["from"][1] * height
        x2, y2 = args["to"][0] * width, args["to"][1] * height
    else:
        x1, y1 = ctx.point({"x": args.get("x1"), "y": args.get("y1"), "pixels": args.get("pixels")}, "a swipe")
        x2, y2 = ctx.point({"x": args.get("x2"), "y": args.get("y2"), "pixels": args.get("pixels")}, "a swipe")
    ctx.device.swipe(x1, y1, x2, y2, args.get("duration_ms", 300))
    return {"from": [round(x1, 1), round(y1, 1)], "to": [round(x2, 1), round(y2, 1)]}


@step("wait", required=("seconds",))
def wait(ctx, args):
    """Wait so many seconds."""
    time.sleep(float(args["seconds"]))


@step("wait_text", required=("text",), optional=("exact", "timeout_s", "gone"))
def wait_text(ctx, args):
    """Wait until text is on the screen (or, with gone, off it), up to
    timeout_s (15)."""
    found = find_text(ctx, args["text"], exact=args.get("exact", False), timeout_s=args.get("timeout_s", 15),
                      gone=args.get("gone", False))
    return {"matched": [item["text"] for item in found][:5]}


@step("screenshot", required=("name",))
def screenshot(ctx, args):
    """Take a screenshot, kept under this name for compare and for the
    report: a test's screenshots of the same name on both platforms are put
    side by side."""
    path = ctx.take_screenshot(args["name"])
    return {"path": os.path.relpath(path, ctx.runner.folder), "size": list(ctx.device.last_screenshot_size or [])}


@step("compare", required=("name",), optional=("tolerance", "max_diff_ratio", "masks", "baseline", "take"))
def compare(ctx, args):
    """Compare the screenshot `name` (taken now when this test has none, or
    when take is true) with its baseline: baselines/<platform>/<device>/
    <test>/<name>.png unless baseline names another. A pixel differs when a
    colour channel differs by more than tolerance (8, of 255); the step fails
    when more than max_diff_ratio (0.001) of the pixels differ. masks leaves
    rectangles out: [x, y, w, h] in screenshot pixels, or {"frac": [x, y, w,
    h]} in fractions of it. With no baseline yet, this screenshot becomes it
    (or with --update-baselines, always), and the report says so. The diff
    runs in the run's low-priority pool while the device goes on."""
    name = args["name"]
    shot = ctx.screenshots.get(name)
    if shot is None or args.get("take"):
        shot = ctx.take_screenshot(name)
    baseline = ctx.path_of(args["baseline"]) if args.get("baseline") else ctx.runner.baseline_path(
        ctx.test, ctx.device, name)
    if ctx.runner.options.get("update_baselines") or not os.path.exists(baseline):
        if ctx.runner.options.get("strict_baselines") and not os.path.exists(baseline):
            raise Fail("there is no baseline %s" % baseline)
        os.makedirs(os.path.dirname(baseline), exist_ok=True)
        existed = os.path.exists(baseline)
        shutil.copyfile(shot, baseline)
        return {"baseline": baseline, "status": "baseline_updated" if existed else "baseline_created"}
    stem = os.path.splitext(shot)[0]
    future = ctx.runner.submit_diff(baseline, shot, stem + "-diff.png", stem + "-compare.png",
                                    args.get("tolerance", 8), args.get("masks"), args.get("max_diff_ratio", 0.001))
    return {"baseline": baseline, "future": future}


@step("assert_text", required=("text",), optional=("exact", "gone", "timeout_s"))
def assert_text(ctx, args):
    """Fail unless text is on the screen (a string or a list, each one), or,
    with gone, unless it is not; waits up to timeout_s (0) for it. soft: true
    records a failure and goes on."""
    texts = args["text"] if isinstance(args["text"], list) else [args["text"]]
    matched = {}
    for text in texts:
        found = find_text(ctx, text, exact=args.get("exact", False), timeout_s=args.get("timeout_s", 0),
                          gone=args.get("gone", False))
        matched[text] = [item["text"] for item in found][:3]
    return {"matched": matched}


@step("play_audio", required=("clip",), optional=("input", "output", "wait_after_s"))
def play_audio(ctx, args):
    """Play a clip (WAV, AIFF, CAF, M4A, MP3; from the test file's folder when
    relative) into the device's microphone: the device is set to hear the
    Mac's audio input `input` (the profile's audio.input, BlackHole 16ch by
    default), and the clip is played to the Mac's output `output` (the
    profile's audio.output) that loops into it. Simulated Apple devices only,
    through CRT Plus's simulator_audio_input, which needs "Let AI tools
    choose the audio input of simulated devices" on in Settings > AI;
    Android's is not available yet. One test at a time a Mac input."""
    clip = ctx.path_of(args["clip"])
    if not os.path.exists(clip):
        raise Fail("there is no clip %s" % clip)
    audio = ctx.runner.profile.get("audio", {})
    source = args.get("input") or audio.get("input") or "BlackHole 16ch"
    sink = args.get("output") or audio.get("output") or source
    heard = ctx.device.set_audio_input(source)
    seconds = machelper.play(clip, sink)
    time.sleep(float(args.get("wait_after_s", 1)))
    return {"input": source, "output": sink, "seconds": seconds,
            "heard": heard.get("name") if isinstance(heard, dict) else None}


@step("settings", optional=("settings", "appearance", "animations", "animation_scale", "reduce_motion",
                            "status_bar", "language", "locale", "time_zone", "font_scale", "content_size"))
def settings(ctx, args):
    """Set the device's determinism settings, as CRT Plus's
    simulator_settings does: appearance, animations (on/off), animation_scale
    (Android), reduce_motion (simulated Apple devices), status_bar ({time,
    battery_level, battery_state, wifi_bars, cellular_bars, data_network,
    operator} or "clear"), language, locale, time_zone (Android), font_scale,
    content_size (simulated Apple devices). Notes say what did not apply."""
    values = dict(args.get("settings") or {})
    values.update({key: value for key, value in args.items() if key not in COMMON and key != "settings"})
    return {"notes": ctx.device.apply_settings(values)}


def check_test(test, where):
    """The problems with a test's steps, before it runs."""
    problems = []
    for number, entry in enumerate(test.get("steps", []), 1):
        place = "%s step %d" % (where, number)
        if not isinstance(entry, dict) or "step" not in entry:
            problems.append("%s: a step is an object with \"step\": its name" % place)
            continue
        info = STEPS.get(entry["step"])
        if info is None:
            problems.append("%s: there is no step %r (devqa.py steps lists them)" % (place, entry["step"]))
            continue
        problems += info.check(entry, place)
        only = entry.get("platform")
        if only is not None and only not in PLATFORMS:
            problems.append("%s: platform is ios or android" % place)
    return problems
