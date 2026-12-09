"""Unit tests for xbox-binds. No /dev/input, no /dev/uinput, no evdev import."""

import unittest

import xbox_binds as xb


class MapButtonTests(unittest.TestCase):
    def test_a_maps_to_enter(self):
        self.assertEqual(
            xb.map_button(xb.BTN_SOUTH, 1, guide_held=False),
            [(xb.EV_KEY, xb.KEY_ENTER, 1)],
        )

    def test_b_maps_to_escape(self):
        self.assertEqual(
            xb.map_button(xb.BTN_EAST, 1, guide_held=False),
            [(xb.EV_KEY, xb.KEY_ESC, 1)],
        )

    def test_share_maps_to_print(self):
        self.assertEqual(
            xb.map_button(xb.BTN_TRIGGER_HAPPY1, 1, guide_held=False),
            [(xb.EV_KEY, xb.KEY_PRINT, 1)],
        )

    def test_view_and_menu_map_to_f14_f15(self):
        self.assertEqual(xb.map_button(xb.BTN_SELECT, 1, False)[0][1], xb.KEY_F14)
        self.assertEqual(xb.map_button(xb.BTN_START, 1, False)[0][1], xb.KEY_F15)

    def test_dpad_maps_to_arrows(self):
        self.assertEqual(xb.map_button(xb.BTN_DPAD_UP, 1, False)[0][1], xb.KEY_UP)
        self.assertEqual(xb.map_button(xb.BTN_DPAD_DOWN, 1, False)[0][1], xb.KEY_DOWN)
        self.assertEqual(xb.map_button(xb.BTN_DPAD_LEFT, 1, False)[0][1], xb.KEY_LEFT)
        self.assertEqual(xb.map_button(xb.BTN_DPAD_RIGHT, 1, False)[0][1], xb.KEY_RIGHT)

    def test_bumpers_map_to_pageup_pagedown(self):
        self.assertEqual(xb.map_button(xb.BTN_TL, 1, False)[0][1], xb.KEY_PAGEUP)
        self.assertEqual(xb.map_button(xb.BTN_TR, 1, False)[0][1], xb.KEY_PAGEDOWN)

    def test_thumb_clicks_map_to_mouse_buttons(self):
        self.assertEqual(xb.map_button(xb.BTN_THUMBL, 1, False)[0][1], xb.BTN_LEFT)
        self.assertEqual(xb.map_button(xb.BTN_THUMBR, 1, False)[0][1], xb.BTN_RIGHT)

    def test_guide_emits_nothing(self):
        # Guide only arms the chord; it must never synthesize a key itself,
        # or a Guide press alone would become a bare Super tap.
        self.assertEqual(xb.map_button(xb.BTN_MODE, 1, False), [])
        self.assertEqual(xb.map_button(xb.BTN_MODE, 0, True), [])

    def test_unknown_code_emits_nothing(self):
        self.assertEqual(xb.map_button(0x999, 1, False), [])

    def test_guide_chord_presses_meta_then_key(self):
        events = xb.map_button(xb.BTN_SOUTH, 1, guide_held=True)
        self.assertEqual(
            events,
            [(xb.EV_KEY, xb.KEY_LEFTMETA, 1), (xb.EV_KEY, xb.KEY_ENTER, 1)],
        )

    def test_guide_chord_releases_key_then_meta(self):
        # Release order is key-up BEFORE meta-up so the compositor sees a
        # complete chord, not a stray Super tap after the key is gone.
        events = xb.map_button(xb.BTN_SOUTH, 0, guide_held=True)
        self.assertEqual(
            events,
            [(xb.EV_KEY, xb.KEY_ENTER, 0), (xb.EV_KEY, xb.KEY_LEFTMETA, 0)],
        )

    def test_guide_chord_dpad_gives_super_arrows(self):
        # Guide + dpad-left is Super+Left = the movefocus bind.
        events = xb.map_button(xb.BTN_DPAD_LEFT, 1, guide_held=True)
        self.assertEqual(
            events,
            [(xb.EV_KEY, xb.KEY_LEFTMETA, 1), (xb.EV_KEY, xb.KEY_LEFT, 1)],
        )

    def test_escape_is_never_chorded(self):
        # Guide+B must stay a plain Escape: a slip while holding Guide must
        # not become Super+Escape (the logout bind).
        events = xb.map_button(xb.BTN_EAST, 1, guide_held=True)
        self.assertEqual(events, [(xb.EV_KEY, xb.KEY_ESC, 1)])

    def test_mouse_buttons_are_never_chorded(self):
        events = xb.map_button(xb.BTN_THUMBL, 1, guide_held=True)
        self.assertEqual(events, [(xb.EV_KEY, xb.BTN_LEFT, 1)])

    def test_release_without_guide_is_plain(self):
        self.assertEqual(
            xb.map_button(xb.BTN_SOUTH, 0, guide_held=False),
            [(xb.EV_KEY, xb.KEY_ENTER, 0)],
        )


class StickTests(unittest.TestCase):
    DZ = int(32767 * xb.STICK_DEADZONE)

    def test_centered_stick_is_none(self):
        self.assertIsNone(xb.stick_direction(0, 0, self.DZ))

    def test_inside_deadzone_is_none(self):
        self.assertIsNone(xb.stick_direction(self.DZ - 1, -(self.DZ - 1), self.DZ))

    def test_full_deflection_each_direction(self):
        self.assertEqual(xb.stick_direction(32767, 0, self.DZ), (1, 0))
        self.assertEqual(xb.stick_direction(-32768, 0, self.DZ), (-1, 0))
        self.assertEqual(xb.stick_direction(0, 32767, self.DZ), (0, 1))
        self.assertEqual(xb.stick_direction(0, -32768, self.DZ), (0, -1))

    def test_diagonal_returns_both(self):
        self.assertEqual(xb.stick_direction(32767, -32768, self.DZ), (1, -1))

    def test_direction_keys(self):
        self.assertEqual(xb.STICK_KEY_FOR_DIR[(1, 0)], xb.KEY_RIGHT)
        self.assertEqual(xb.STICK_KEY_FOR_DIR[(-1, 0)], xb.KEY_LEFT)
        self.assertEqual(xb.STICK_KEY_FOR_DIR[(0, 1)], xb.KEY_DOWN)
        self.assertEqual(xb.STICK_KEY_FOR_DIR[(0, -1)], xb.KEY_UP)


class RstickTests(unittest.TestCase):
    def test_centered_is_zero(self):
        self.assertEqual(xb.rstick_motion(0, 0), (0, 0))

    def test_full_deflection_clamps_to_scale(self):
        self.assertEqual(xb.rstick_motion(32767, -32768), (xb.RSTICK_SCALE, -xb.RSTICK_SCALE))

    def test_partial_deflection_scales(self):
        mx, my = xb.rstick_motion(16384, -16384)
        self.assertTrue(0 < mx <= xb.RSTICK_SCALE)
        self.assertTrue(-xb.RSTICK_SCALE <= my < 0)


class TriggerTests(unittest.TestCase):
    def test_resting_trigger_is_zero(self):
        self.assertEqual(xb.trigger_wheel(0), 0)
        self.assertEqual(xb.trigger_wheel(xb.TRIGGER_DEADBAND_LOW), 0)

    def test_half_pull_is_zero(self):
        self.assertEqual(xb.trigger_wheel(128), 0)

    def test_full_pull_is_one_notch(self):
        self.assertEqual(xb.trigger_wheel(xb.TRIGGER_DEADBAND_HIGH + 1), 1)
        self.assertEqual(xb.trigger_wheel(255), 1)


class FindPadTests(unittest.TestCase):
    PAD_BLOCK = """\
I: Bus=0005 Vendor=045e Product=028e Version=1130
N: Name="Xbox Wireless Controller"
P: Phys=fc:b0:de:17:f6:88
S: Sysfs=/devices/virtual/misc/uhid/0005:045E:0B13.0009/input/input24
U: Uniq=78:86:2e:ba:73:6e
H: Handlers=event24 js0
B: PROP=0
"""

    OTHER_BLOCK = """\
I: Bus=0003 Vendor=093a Product=0274 Version=0111
N: Name="PIXA3854:00 093A:0274 Touchpad"
H: Handlers=event12 mouse1
"""

    KEYBOARD_NAMED_XBOX = """\
I: Bus=0005 Vendor=045e Product=028e Version=1130
N: Name="Xbox Wireless Controller"
H: Handlers=event30 kbd
"""

    def test_finds_pad_event_node(self):
        text = self.OTHER_BLOCK + "\n" + self.PAD_BLOCK
        self.assertEqual(xb.find_pad_event_node(text), "event24")

    def test_real_pid_also_matches(self):
        block = self.PAD_BLOCK.replace("Product=028e", "Product=0b13")
        self.assertEqual(xb.find_pad_event_node(block), "event24")

    def test_usb_xbox_pad_ignored(self):
        # BUS_USB (0003) even with the Xbox VID:PID must not match: USB pads
        # use in-tree xpad, not xpadneo, and their axes differ.
        block = self.PAD_BLOCK.replace("Bus=0005", "Bus=0003")
        self.assertIsNone(xb.find_pad_event_node(block))

    def test_keyboard_named_xbox_without_js_ignored(self):
        # Same rule as hog_finish_bond.classify: names prove nothing. A pad
        # block with only a kbd handler and no event/js is not our node.
        self.assertIsNone(xb.find_pad_event_node(self.KEYBOARD_NAMED_XBOX))

    def test_non_xbox_bluetooth_ignored(self):
        block = self.PAD_BLOCK.replace("Vendor=045e", "Vendor=054c")
        self.assertIsNone(xb.find_pad_event_node(block))

    def test_empty_input(self):
        self.assertIsNone(xb.find_pad_event_node(""))


class PackTests(unittest.TestCase):
    def test_roundtrip(self):
        buf = xb.pack_event(xb.EV_KEY, xb.KEY_ENTER, 1)
        self.assertEqual(len(buf), xb.INPUT_EVENT_SIZE)
        self.assertEqual(xb.unpack_event(buf), (xb.EV_KEY, xb.KEY_ENTER, 1))


class RunnerTests(unittest.TestCase):
    class FakeDev:
        def __init__(self):
            self.events = []

        def write(self, etype, code, value):
            self.events.append((etype, code, value))

        def syn(self):
            self.events.append(("SYN",))

    def test_button_press_writes_key_and_syn(self):
        kb, mouse = self.FakeDev(), self.FakeDev()
        r = xb.Runner("/dev/input/event0")
        r.handle(kb, mouse, xb.EV_KEY, xb.BTN_SOUTH, 1, now=0.0)
        self.assertIn((xb.EV_KEY, xb.KEY_ENTER, 1), kb.events)
        self.assertIn(("SYN",), kb.events)

    def test_guide_chord_via_runner(self):
        kb, mouse = self.FakeDev(), self.FakeDev()
        r = xb.Runner("/dev/input/event0")
        r.handle(kb, mouse, xb.EV_KEY, xb.BTN_MODE, 1, now=0.0)   # Guide down
        r.handle(kb, mouse, xb.EV_KEY, xb.BTN_SOUTH, 1, now=0.1)  # A
        self.assertIn((xb.EV_KEY, xb.KEY_LEFTMETA, 1), kb.events)
        self.assertIn((xb.EV_KEY, xb.KEY_ENTER, 1), kb.events)

    def test_thumb_click_goes_to_mouse_not_keyboard(self):
        kb, mouse = self.FakeDev(), self.FakeDev()
        r = xb.Runner("/dev/input/event0")
        r.handle(kb, mouse, xb.EV_KEY, xb.BTN_THUMBL, 1, now=0.0)
        self.assertIn((xb.EV_KEY, xb.BTN_LEFT, 1), mouse.events)
        self.assertNotIn((xb.EV_KEY, xb.BTN_LEFT, 1), kb.events)

    def test_left_stick_press_and_release(self):
        kb, mouse = self.FakeDev(), self.FakeDev()
        r = xb.Runner("/dev/input/event0")
        dz = int(32767 * xb.STICK_DEADZONE)
        r.handle(kb, mouse, xb.EV_ABS, xb.ABS_X, 32767, now=0.0)
        self.assertIn((xb.EV_KEY, xb.KEY_RIGHT, 1), kb.events)
        r.handle(kb, mouse, xb.EV_ABS, xb.ABS_X, 0, now=0.1)
        self.assertIn((xb.EV_KEY, xb.KEY_RIGHT, 0), kb.events)

    def test_left_stick_autorepeats_while_held(self):
        kb, mouse = self.FakeDev(), self.FakeDev()
        r = xb.Runner("/dev/input/event0")
        r.handle(kb, mouse, xb.EV_ABS, xb.ABS_X, 32767, now=0.0)
        kb.events.clear()
        r.handle(kb, mouse, xb.EV_ABS, xb.ABS_X, 32767, now=0.0 + xb.STICK_REPEAT_S + 0.01)
        self.assertIn((xb.EV_KEY, xb.KEY_RIGHT, 2), kb.events)

    def test_right_stick_emits_relative_motion(self):
        kb, mouse = self.FakeDev(), self.FakeDev()
        r = xb.Runner("/dev/input/event0")
        r.handle(kb, mouse, xb.EV_ABS, xb.ABS_RX, 32767, now=0.0)
        rels = [e for e in mouse.events if e[0] == xb.EV_REL and e[1] == xb.REL_X]
        self.assertTrue(rels)
        self.assertGreater(rels[0][2], 0)

    def test_right_trigger_scrolls_up(self):
        kb, mouse = self.FakeDev(), self.FakeDev()
        r = xb.Runner("/dev/input/event0")
        r.handle(kb, mouse, xb.EV_ABS, xb.ABS_RZ, 255, now=0.0)
        wheels = [e for e in mouse.events if e[0] == xb.EV_REL and e[1] == xb.REL_WHEEL]
        self.assertEqual(wheels, [(xb.EV_REL, xb.REL_WHEEL, 1)])

    def test_left_trigger_scrolls_down(self):
        kb, mouse = self.FakeDev(), self.FakeDev()
        r = xb.Runner("/dev/input/event0")
        r.handle(kb, mouse, xb.EV_ABS, xb.ABS_Z, 255, now=0.0)
        wheels = [e for e in mouse.events if e[0] == xb.EV_REL and e[1] == xb.REL_WHEEL]
        self.assertEqual(wheels, [(xb.EV_REL, xb.REL_WHEEL, -1)])


class NoGrabTests(unittest.TestCase):
    """The passive-read invariant: nothing in this module may grab the pad."""

    def test_no_grab_anywhere(self):
        import inspect
        src = inspect.getsource(xb)
        # The docstring names EVIOCGRAB to say we never call it; strip
        # comments and docstrings before asserting, so the assertion is on
        # CODE, not on prose that mentions the ioctl.
        import ast
        tree = ast.parse(src)
        for node in ast.walk(tree):
            if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef, ast.Module)):
                if (node.body and isinstance(node.body[0], ast.Expr)
                        and isinstance(node.body[0].value, ast.Constant)
                        and isinstance(node.body[0].value.value, str)):
                    node.body = node.body[1:]
        code = ast.unparse(tree)
        self.assertNotIn("EVIOCGRAB", code)
        self.assertNotIn(".grab(", code)
        self.assertNotIn("grab_context", code)


if __name__ == "__main__":
    unittest.main()
