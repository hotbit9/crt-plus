# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com
# https://github.com/hotbit9
"""What every part of devqa uses: running a program, logging, failures."""

import json
import os
import re
import subprocess
import sys
import threading
import time

PLATFORMS = ("ios", "android")


class Fail(Exception):
    """A step, a test or the run cannot go on: the message says why."""


class Unsupported(Fail):
    """What was asked has no way in on this platform (yet): the test says so
    as "unsupported", not as a failure of the app under test."""


class Busy(Fail):
    """The device is someone else's for now: another pane shows it."""


class Log:
    """One run's log: every line to run.log, with the time and who wrote it,
    and to standard error unless quiet. Thread-safe."""

    def __init__(self, path=None, quiet=False):
        self._lock = threading.Lock()
        self._file = open(path, "a", encoding="utf-8") if path else None
        self._quiet = quiet

    def __call__(self, who, message):
        line = "%s [%s] %s" % (time.strftime("%H:%M:%S"), who, message)
        with self._lock:
            if self._file:
                self._file.write(line + "\n")
                self._file.flush()
            if not self._quiet:
                sys.stderr.write(line + "\n")
                sys.stderr.flush()

    def close(self):
        with self._lock:
            if self._file:
                self._file.close()
                self._file = None


def run(args, timeout=60, check=True, input=None, env=None, binary=False):
    """Run a program, wait for it, return (code, stdout, stderr). stdout and
    stderr are text unless `binary`. A program that does not end in `timeout`
    seconds is killed and is a Fail, as is a non-zero exit when `check`."""
    full_env = None
    if env:
        full_env = dict(os.environ)
        full_env.update(env)
    try:
        done = subprocess.run(args, input=input, capture_output=True, timeout=timeout, env=full_env,
                              stdin=None if input is not None else subprocess.DEVNULL)
    except subprocess.TimeoutExpired:
        raise Fail("%s did not finish in %d seconds" % (os.path.basename(args[0]), timeout))
    except OSError as error:
        raise Fail("%s could not be run: %s" % (args[0], error))
    out = done.stdout if binary else done.stdout.decode("utf-8", "replace")
    err = done.stderr.decode("utf-8", "replace")
    if check and done.returncode != 0:
        said = (err.strip() or (out.strip() if not binary else "")).splitlines()
        raise Fail("%s failed (exit %d)%s" % (" ".join(args[:3]), done.returncode,
                                              ": " + said[-1] if said else ""))
    return done.returncode, out, err


def pick(value, platform):
    """A test's value for `platform`: {"ios": a, "android": b} gives the one
    for it (None when it has none); anything else is the same for both."""
    if isinstance(value, dict) and value and set(value) <= set(PLATFORMS):
        return value.get(platform)
    return value


def resolve_platform_values(args, platform):
    """`args` with each value picked for `platform` (pick), at the top level."""
    return {key: pick(value, platform) for key, value in (args or {}).items()}


def slug(text):
    """`text` as a file name: letters, digits, '-' and '_' alone."""
    return re.sub(r"[^A-Za-z0-9_-]+", "-", str(text)).strip("-") or "x"


def load_json(path):
    with open(path, "r", encoding="utf-8") as handle:
        try:
            return json.load(handle)
        except ValueError as error:
            raise Fail("%s is not valid JSON: %s" % (path, error))


def write_json(path, value):
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as handle:
        json.dump(value, handle, indent=2, sort_keys=True)
        handle.write("\n")
    os.replace(tmp, path)


def load_average():
    """The Mac's load average over 1, 5 and 15 minutes."""
    return os.getloadavg()


def logical_cores():
    return os.cpu_count() or 1
