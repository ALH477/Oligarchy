#!/usr/bin/env python3
"""xbox-binds — turn an Xbox pad's buttons into desktop key events.

WHY THIS EXISTS
---------------
The pad works in games (xpadneo + Steam Input). But the desktop has no idea
the pad exists: Hyprland binds are keyboard/mouse only. This script bridges
that gap by *passively* reading the pad's evdev node and re-emitting selected
buttons as key/mouse events through a uinput virtual device.

PASSIVE BY DESIGN (load-bearing — do not "simplify" into a grab):
  The pad's evdev node is opened read-only and NEVER EVIOCGRAB'd. Games and
  Steam Input keep full, exclusive-feeling access to the pad; this process
  only *also* watches. Consequence: while binds are on, a button press both
  plays in-game AND fires its desktop action. That is the intended trade for
  a desktop-navigation layer, and the Guide-chord design below makes it
  predictable (hold Guide to aim a press at the desktop).

SECURITY NOTES
--------------
  * No argv can mutate anything outside this process's own uinput device.
    `run` never writes to the pad, never talks to D-Bus, never spawns shells.
  * The pidfile lives in $XDG_RUNTIME_DIR (0700), the same rule record.sh
    uses — a world-writable /tmp pidfile would let another user plant a PID.
  * /dev/uinput access comes from 60-steam-input.rules' `TAG+="uaccess"`
    (installed via hardware.steam-hardware.enable). The user is deliberately
    NOT in the `input` group (configuration.nix), and this script must not
    require it.

BUTTON MAP (xpadneo's Linux Gamepad Specification layout, which the
GameSir-override in hosts/asher/default.nix preserves via quirks=512)
--------------------------------------------------------------------------
  Guide (BTN_MODE 0x13c)   hold = Super chord modifier (see below)
  A      (BTN_SOUTH 0x130) KEY_ENTER
  B      (BTN_EAST  0x131) KEY_ESC
  X      (BTN_NORTH 0x133) KEY_LEFTCTRL
  Y      (BTN_WEST  0x134) KEY_SPACE
  LB     (BTN_TL    0x136) KEY_PAGEUP
  RB     (BTN_TR    0x137) KEY_PAGEDOWN
  View   (BTN_SELECT 0x13a) KEY_F14  -> wofi launcher   (hyprland bind)
  Menu   (BTN_START  0x13b) KEY_F15  -> oligarchy-menu  (hyprland bind)
  Share  (BTN_TRIGGER_HAPPY1 0x2c0, xpadneo's Share mapping) KEY_PRINT
                                         -> screenshot.sh screen (hyprland bind)
  D-pad  (BTN_DPAD_* 0x220-0x223) KEY_UP/DOWN/LEFT/RIGHT
  L-stick (ABS_X/ABS_Y, deadzone) KEY_LEFT/RIGHT/UP/DOWN (edge-triggered)
  R-stick (ABS_RX/ABS_RY) relative mouse motion (rate-limited)
  LT     (ABS_Z)  mouse wheel down
  RT     (ABS_RZ) mouse wheel up
  L-thumb (BTN_THUMBL 0x13d) BTN_LEFT (mouse click)
  R-thumb (BTN_THUMBR 0x13e) BTN_RIGHT

GUIDE CHORDS
------------
While Guide is held, every other button emits KEY_LEFTMETA together with its
normal key — i.e. Guide+A is Super+Return (the terminal bind), Guide+DPAD is
Super+HJKL (window focus). Guide is therefore BOTH a panic modifier and the
only way to reach $mod binds from the pad. Two keys are deliberately excluded
from chord composition so a slip cannot kill/close the session: B (Escape)
and the Guide button itself.

The Guide button does nothing on its own press beyond arming the chord; a
1-second hold with no other button is a no-op (it does NOT toggle binds —
toggle is Super+F7 / the waybar module, so a panicked mash of the Guide
button cannot silently turn binds off mid-game).

STICK HANDLING
--------------
Left stick is edge-triggered with a 40% deadzone and a 250 ms repeat while
held (dpad-style, not analog scroll). Right stick emits relative mouse motion
scaled from deflection, rate-limited to ~125 events/s so a full-throw stick
does not flood the compositor.

AUTO-EXIT
---------
run() exits when the pad's evdev node disappears (pad off / Bluetooth drop),
which is what makes the toggle "active only while a pad is connected": the
user toggles once, the daemon lives as long as the pad does. Re-toggle to
re-arm. `status` reports off whenever the pid is gone, so waybar never shows
a stale "on".
"""

from __future__ import annotations

import errno
import json
import os
import re
import select
import signal
import sys
import time
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

# ── evdev constants (linux/input-event-codes.h) ──────────────────────────────
# Duplicated here rather than imported at module top so the pure mapping
# functions stay importable — and unit-testable — on machines without the
# evdev python package (the CI gate runner has no /dev/input either).
EV_SYN = 0x00
EV_KEY = 0x01
EV_REL = 0x02
EV_ABS = 0x03

REL_X = 0x00
REL_Y = 0x01
REL_HWHEEL = 0x06
REL_WHEEL = 0x08

ABS_X = 0x00
ABS_Y = 0x01
ABS_Z = 0x02
ABS_RX = 0x03
ABS_RY = 0x04
ABS_RZ = 0x05

BTN_SOUTH = 0x130  # A
BTN_EAST = 0x131   # B
BTN_C = 0x132
BTN_NORTH = 0x133  # X
BTN_WEST = 0x134   # Y
BTN_TL = 0x136     # LB
BTN_TR = 0x137     # RB
BTN_SELECT = 0x13A  # View / Back
BTN_START = 0x13B   # Menu / Forward
BTN_MODE = 0x13C    # Guide / Xbox logo
BTN_THUMBL = 0x13D  # left stick click
BTN_THUMBR = 0x13E  # right stick click
BTN_DPAD_UP = 0x220
BTN_DPAD_DOWN = 0x221
BTN_DPAD_LEFT = 0x222
BTN_DPAD_RIGHT = 0x223
BTN_TRIGGER_HAPPY1 = 0x2C0  # xpadneo's Share-button mapping

BTN_LEFT = 0x110
BTN_RIGHT = 0x111

KEY_ESC = 0x01
KEY_ENTER = 0x1C
KEY_LEFTCTRL = 0x1D
KEY_W = 0x11
KEY_A = 0x1E
KEY_S = 0x1F
KEY_D = 0x20
KEY_SPACE = 0x39
KEY_LEFTMETA = 0x7D  # Super
KEY_UP = 0x67
KEY_DOWN = 0x6C
KEY_LEFT = 0x69
KEY_RIGHT = 0x6A
KEY_PAGEUP = 0x68
KEY_PAGEDOWN = 0x6D
KEY_PRINT = 0xD2
KEY_F14 = 0xB8
KEY_F15 = 0xB9

# Keys that must NOT be composed with Guide into a Super chord: a slip while
# holding Guide must not be able to log the session out or kill the focused
# window. B/Escape and the stick clicks stay reachable unchorded.
CHORD_EXCLUDED = frozenset({KEY_ESC, BTN_LEFT, BTN_RIGHT})

# (event code) -> key code, for plain (Guide-released) presses.
BUTTON_KEYMAP: Dict[int, int] = {
    BTN_SOUTH: KEY_ENTER,
    BTN_EAST: KEY_ESC,
    BTN_NORTH: KEY_LEFTCTRL,
    BTN_WEST: KEY_SPACE,
    BTN_TL: KEY_PAGEUP,
    BTN_TR: KEY_PAGEDOWN,
    BTN_SELECT: KEY_F14,   # wofi launcher (bound to bare F14)
    BTN_START: KEY_F15,    # oligarchy-menu (bound to bare F15)
    BTN_TRIGGER_HAPPY1: KEY_PRINT,  # screenshot (bound to bare Print)
    BTN_DPAD_UP: KEY_UP,
    BTN_DPAD_DOWN: KEY_DOWN,
    BTN_DPAD_LEFT: KEY_LEFT,
    BTN_DPAD_RIGHT: KEY_RIGHT,
    BTN_THUMBL: BTN_LEFT,
    BTN_THUMBR: BTN_RIGHT,
}

STICK_DEADZONE = 0.40       # fraction of full deflection before a direction fires
STICK_REPEAT_S = 0.25       # auto-repeat period while a direction is held
RSTICK_RATE_HZ = 125        # max relative-motion events per second
RSTICK_SCALE = 12           # max REL_X/REL_Y units per event at full deflection
TRIGGER_DEADBAND_LOW = 32    # trigger axis is 0..255 after xpadneo; ignore rest noise
TRIGGER_DEADBAND_HIGH = 223  # fully pulled past this -> one wheel notch

PROC_INPUT_DEVICES = "/proc/bus/input/devices"

# evdev struct: timeval (2x long) + type + code + value. On 64-bit that is
# 16 + 2 + 2 + 4 = 24 bytes, native-endian, no padding surprises.
INPUT_EVENT_FMT = "@llHHI"
INPUT_EVENT_SIZE = 24

XBOX_VID_PID = ((0x045E, 0x0B13), (0x045E, 0x028E))  # real PID + xpadneo's spoof


# ── Pure mapping (unit-tested without any device) ────────────────────────────

def map_button(code: int, value: int, guide_held: bool) -> List[Tuple[int, int, int]]:
    """Translate one EV_KEY event into (type, code, value) uinput events.

    Pure: no I/O, no state. `guide_held` is the caller's Guide-button state.
    Returns an empty list for events that map to nothing (Guide itself,
    unknown codes, non-key events passed by mistake).

    Chord rule: with Guide held, the mapped key is emitted together with
    KEY_LEFTMETA (press: meta down, key down; release: key up, meta up), so
    Hyprland sees Super+<key>. CHORD_EXCLUDED keys are never chorded.
    """
    if code == BTN_MODE:
        return []  # Guide only arms the chord; it emits nothing itself
    key = BUTTON_KEYMAP.get(code)
    if key is None:
        return []
    if guide_held and key not in CHORD_EXCLUDED:
        if value:  # press or repeat
            return [(EV_KEY, KEY_LEFTMETA, 1), (EV_KEY, key, value)]
        return [(EV_KEY, key, 0), (EV_KEY, KEY_LEFTMETA, 0)]
    return [(EV_KEY, key, value)]


def stick_direction(x: int, y: int, deadzone: int) -> Optional[Tuple[int, int]]:
    """Left-stick deflection -> (dx, dy) in {-1, 0, 1}, or None in the deadzone.

    `deadzone` is in raw axis units (xpadneo reports ABS_X/ABS_Y in
    roughly [-32768, 32767]). Returns None when both axes are inside the
    deadzone. Pure.
    """
    dz = deadzone
    dx = 0
    dy = 0
    if x > dz:
        dx = 1
    elif x < -dz:
        dx = -1
    if y > dz:
        dy = 1
    elif y < -dz:
        dy = -1
    if dx == 0 and dy == 0:
        return None
    return dx, dy


STICK_KEY_FOR_DIR: Dict[Tuple[int, int], int] = {
    (1, 0): KEY_RIGHT,
    (-1, 0): KEY_LEFT,
    (0, 1): KEY_DOWN,
    (0, -1): KEY_UP,
}


def rstick_motion(rx: int, ry: int, scale: int = RSTICK_SCALE) -> Tuple[int, int]:
    """Right-stick deflection -> relative mouse motion, clamped to +-scale.

    Linear in deflection over the full [-32768, 32767] range; callers
    rate-limit. Pure.
    """
    mx = max(-scale, min(scale, rx * scale // 32767))
    my = max(-scale, min(scale, ry * scale // 32767))
    return mx, my


def trigger_wheel(z: int) -> int:
    """Trigger axis (ABS_Z/ABS_RZ, 0..255 after xpadneo) -> wheel notches.

    Returns a notch count (0 or 1). 0 inside the deadbands so a resting or
    half-pulled trigger does not scroll; a full pull past the high threshold
    emits one notch per event. The caller applies the per-side sign. Pure.
    """
    if z < TRIGGER_DEADBAND_LOW or z <= TRIGGER_DEADBAND_HIGH:
        return 0
    return 1


# ── Device discovery (read-only) ─────────────────────────────────────────────

def find_pad_event_node(devices_text: str) -> Optional[str]:
    """The pad's event node from /proc/bus/input/devices text.

    Keyed on vendor:product (both the real 045E:0B13 and xpadneo's 0x028E
    spoof) AND a js or event handler, never on the name — the same rule as
    hog_finish_bond.classify: a device calling itself "Xbox" proves nothing.
    Pure (takes the file text).
    """
    for block in devices_text.split("\n\n"):
        idm = re.search(r"^I: Bus=(\w+) Vendor=(\w+) Product=(\w+)", block, re.MULTILINE)
        hm = re.search(r"^H: Handlers=(.*)$", block, re.MULTILINE)
        if not idm or not hm:
            continue
        bus = int(idm.group(1), 16)
        vid = int(idm.group(2), 16)
        pid = int(idm.group(3), 16)
        if bus != 0x0005:  # BUS_BLUETOOTH
            continue
        if (vid, pid) not in XBOX_VID_PID:
            continue
        handlers = hm.group(1).split()
        # The pad's gamepad interface carries a jsN handler; a keyboard or
        # consumer-control interface on the same VID:PID does not. Require
        # it: xpadneo always creates one, and without it we would be reading
        # a pad's keyboard side (arrows/WASD from the fixup), which is not
        # the gamepad event stream we want to mirror.
        if not any(re.fullmatch(r"js\d+", h) for h in handlers):
            continue
        events = [h for h in handlers if re.fullmatch(r"event\d+", h)]
        if not events:
            continue
        # jsN sorts right after its eventN in practice; the js-carrying
        # event node is the gamepad one.
        return events[0]
    return None


# ── Pack/unpack (pure; the gate feeds synthetic bytes through these) ─────────

def unpack_event(buf: bytes) -> Tuple[int, int, int]:
    """One 24-byte input_event -> (type, code, value)."""
    import struct
    _sec, _usec, etype, code, value = struct.unpack(INPUT_EVENT_FMT, buf)
    return etype, code, value


def pack_event(etype: int, code: int, value: int) -> bytes:
    """(type, code, value) -> 24-byte input_event for a uinput write."""
    import struct
    return struct.pack(INPUT_EVENT_FMT, 0, 0, etype, code, value)


# ── uinput virtual devices (thin wrappers; evdev python package) ─────────────

def make_keyboard_mouse() -> "Tuple[object, object]":
    """Create the virtual keyboard + mouse pair via /dev/uinput.

    Requires evdev; imported lazily so the pure halves stay testable without
    the package and without /dev/uinput. The import is inside the function on
    purpose: the mapping tests run on CI runners with no evdev and no
    /dev/uinput, and a top-level import would break them.
    """
    try:
        import evdev as _evdev  # noqa: F401
        UInput = _evdev.UInput
        ecodes = _evdev.ecodes
    except ImportError as exc:  # pragma: no cover - depends on install env
        raise RuntimeError(
            "xbox-binds needs the python3 evdev package and /dev/uinput "
            "access (60-steam-input.rules uaccess); run via the home-manager "
            "xbox-binds wrapper, not bare python3"
        ) from exc

    keys = sorted(set(BUTTON_KEYMAP.values()) | {KEY_LEFTMETA})
    kb = UInput(
        events={ecodes.EV_KEY: keys},
        name="oligarchy-xbox-binds-kbd",
        vendor=0x1, product=0x1, version=0x1, bustype=0x3,
    )
    mouse = UInput(
        events={
            ecodes.EV_KEY: [ecodes.BTN_LEFT, ecodes.BTN_RIGHT],
            ecodes.EV_REL: [ecodes.REL_X, ecodes.REL_Y, ecodes.REL_WHEEL, ecodes.REL_HWHEEL],
        },
        name="oligarchy-xbox-binds-mouse",
        vendor=0x1, product=0x2, version=0x1, bustype=0x3,
    )
    return kb, mouse


# ── run loop ─────────────────────────────────────────────────────────────────

class Runner:
    def __init__(self, event_path: str) -> None:
        self.event_path = event_path
        self.guide_held = False
        self.stick_dir: Optional[Tuple[int, int]] = None
        self.stick_next_repeat = 0.0
        self.rx = 0
        self.ry = 0
        self.rstick_next = 0.0
        # Left-stick state lives on the runner because ABS_X and ABS_Y arrive
        # as separate events.
        self._sx = 0
        self._sy = 0

    def emit(self, kb, mouse, events: Sequence[Tuple[int, int, int]]) -> None:
        for etype, code, value in events:
            if etype == EV_KEY and code in (BTN_LEFT, BTN_RIGHT):
                mouse.write(EV_KEY, code, value)
            elif etype == EV_REL:
                mouse.write(EV_REL, code, value)
            else:
                kb.write(EV_KEY, code, value)
        kb.syn()
        mouse.syn()

    def handle(self, kb, mouse, etype: int, code: int, value: int, now: float) -> None:
        if etype == EV_KEY:
            if code == BTN_MODE:
                self.guide_held = bool(value)
                return
            self.emit(kb, mouse, map_button(code, value, self.guide_held))
        elif etype == EV_ABS:
            if code == ABS_X:
                self._stick_axis(kb, mouse, now, x=value)
            elif code == ABS_Y:
                self._stick_axis(kb, mouse, now, y=value)
            elif code == ABS_RX:
                self.rx = value
                self._rstick(kb, mouse, now)
            elif code == ABS_RY:
                self.ry = value
                self._rstick(kb, mouse, now)
            elif code in (ABS_Z, ABS_RZ):
                notches = trigger_wheel(value)
                if notches:
                    sign = 1 if code == ABS_RZ else -1
                    for _ in range(abs(notches)):
                        mouse.write(EV_REL, REL_WHEEL, sign)
                    mouse.syn()

    def _stick_axis(self, kb, mouse, now: float, x: Optional[int] = None, y: Optional[int] = None) -> None:
        if x is not None:
            self._sx = x
        if y is not None:
            self._sy = y
        dz = int(32767 * STICK_DEADZONE)
        new_dir = stick_direction(self._sx, self._sy, dz)
        if new_dir != self.stick_dir:
            # release the old direction before pressing the new one
            if self.stick_dir is not None:
                old_key = STICK_KEY_FOR_DIR.get(self.stick_dir)
                if old_key is not None:
                    kb.write(EV_KEY, old_key, 0)
                    kb.syn()
            self.stick_dir = new_dir
            self.stick_next_repeat = now + STICK_REPEAT_S
            if new_dir is not None:
                key = STICK_KEY_FOR_DIR.get(new_dir)
                if key is not None:
                    kb.write(EV_KEY, key, 1)
                    kb.syn()
        elif new_dir is not None and now >= self.stick_next_repeat:
            key = STICK_KEY_FOR_DIR.get(new_dir)
            if key is not None:
                kb.write(EV_KEY, key, 2)  # autorepeat
                kb.syn()
            self.stick_next_repeat = now + STICK_REPEAT_S

    def _rstick(self, kb, mouse, now: float) -> None:
        if now < self.rstick_next:
            return
        mx, my = rstick_motion(self.rx, self.ry)
        if mx or my:
            mouse.write(EV_REL, REL_X, mx)
            mouse.write(EV_REL, REL_Y, my)
            mouse.syn()
        self.rstick_next = now + 1.0 / RSTICK_RATE_HZ


def run(event_path: str) -> int:
    """Translate until the pad's node vanishes. Returns exit code."""
    try:
        import evdev as _evdev  # noqa: F401
        InputDevice = _evdev.InputDevice
    except ImportError as exc:  # pragma: no cover - depends on install env
        print("xbox-binds: python3 evdev package not available", file=sys.stderr)
        return 1

    kb, mouse = make_keyboard_mouse()
    runner = Runner(event_path)
    # read_loop() blocks in read(2) until an event OR the device vanishes.
    # A vanished pad surfaces as OSError(ENODEV) from the blocking read —
    # that is the auto-exit path, not a hang.
    try:
        dev = InputDevice(event_path)
    except OSError as exc:
        if exc.errno in (errno.ENODEV, errno.ENOENT):
            print(f"xbox-binds: {event_path} not present; exiting", file=sys.stderr)
            return 0
        raise
    try:
        for ev in dev.read_loop():
            runner.handle(kb, mouse, ev.type, ev.code, ev.value, time.monotonic())
    except OSError as exc:
        if exc.errno in (errno.ENODEV, errno.ENOENT):
            print("xbox-binds: pad disconnected; exiting", file=sys.stderr)
            return 0
        raise
    return 0


# ── Toggle CLI (pidfile in $XDG_RUNTIME_DIR, caffeine/record.sh pattern) ──────

def pidfile() -> Path:
    return Path(os.environ.get("XDG_RUNTIME_DIR", "/tmp")) / "oligarchy-xbox-binds.pid"


def is_running() -> bool:
    pf = pidfile()
    try:
        pid = int(pf.read_text().strip())
    except (OSError, ValueError):
        return False
    try:
        comm = Path(f"/proc/{pid}/comm").read_text().strip()
    except OSError:
        return False
    # The daemon is this same file, launched via the writePython3 wrapper
    # whose argv[0] is the store path ending in .../bin/xbox-binds; comm is
    # truncated to 15 chars so match on the stable prefix, not the pid alone
    # (PIDs recycle, and kill -0 on a recycled pid is a false "on").
    return comm.startswith("xbox-binds")


def find_and_run() -> int:
    try:
        devices_text = Path(PROC_INPUT_DEVICES).read_text()
    except OSError as exc:
        print(f"xbox-binds: cannot read {PROC_INPUT_DEVICES}: {exc}", file=sys.stderr)
        return 1
    node = find_pad_event_node(devices_text)
    if node is None:
        print("xbox-binds: no Xbox pad event node found; is the pad connected?",
              file=sys.stderr)
        return 1
    return run(f"/dev/input/{node}")


def cmd_start() -> int:
    if is_running():
        return 0
    # Double-fork so the daemon survives the Hyprland exec that launched it.
    pid = os.fork()
    if pid > 0:
        os.waitpid(pid, 0)
        return 0
    os.setsid()
    pid2 = os.fork()
    if pid2 > 0:
        os._exit(0)
    # grandchild: redirect stdio, write pidfile, run
    devnull = os.open(os.devnull, os.O_RDWR)
    os.dup2(devnull, 0)
    os.dup2(devnull, 1)
    os.dup2(devnull, 2)
    pidfile().write_text(str(os.getpid()))
    try:
        rc = find_and_run()
    finally:
        try:
            pidfile().unlink()
        except OSError:
            pass
    os._exit(rc)


def cmd_stop() -> int:
    pf = pidfile()
    try:
        pid = int(pf.read_text().strip())
        os.kill(pid, signal.SIGTERM)
    except (OSError, ValueError):
        pass
    try:
        pf.unlink()
    except OSError:
        pass
    return 0


def cmd_status(icon: bool = False) -> int:
    on = is_running()
    if icon:
        # waybar custom module, return-type=json, mirrors gamemode.sh status.
        if on:
            print(json.dumps({
                "text": "󰺥",
                "class": "active",
                "tooltip": "Xbox binds ON\nClick to disable",
            }))
        else:
            print(json.dumps({"text": "", "class": "idle",
                              "tooltip": "Xbox binds\nClick to enable"}))
        return 0
    print("on" if on else "off")
    return 0


def main(argv: Sequence[str]) -> int:
    arg = argv[0] if argv else "toggle"
    if arg in ("-h", "--help"):
        print("usage: xbox-binds {on|off|toggle|status|status --icon|run <event-node>}",
              file=sys.stderr)
        return 0
    if arg == "on":
        if is_running():
            return 0
        rc = cmd_start()
        if rc == 0 and not is_running():
            # Daemon failed to start (no pad, uinput denied): say so rather
            # than leaving waybar to discover it 2s later.
            print("xbox-binds: failed to start (no pad connected or /dev/uinput denied?)",
                  file=sys.stderr)
            return 1
        _notify("on — Xbox buttons drive the desktop (Guide = Super chord)")
        return rc
    if arg == "off":
        was = is_running()
        cmd_stop()
        if was:
            _notify("off")
        return 0
    if arg == "toggle":
        if is_running():
            cmd_stop()
            _notify("off")
            return 0
        rc = cmd_start()
        if rc == 0 and is_running():
            _notify("on — Xbox buttons drive the desktop (Guide = Super chord)")
            return 0
        print("xbox-binds: failed to start (no pad connected or /dev/uinput denied?)",
              file=sys.stderr)
        return 1
    if arg == "status":
        return cmd_status(icon="--icon" in argv)
    if arg == "run":
        if len(argv) < 2:
            print("usage: xbox-binds run <event-node>", file=sys.stderr)
            return 2
        return run(argv[1])
    print(f"xbox-binds: unknown command {arg!r}", file=sys.stderr)
    return 2


def _notify(msg: str) -> None:
    try:
        import subprocess
        subprocess.run(["notify-send", "󰺥 Xbox binds", msg],
                       check=False, timeout=5,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except Exception:
        print(msg, file=sys.stderr)


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
