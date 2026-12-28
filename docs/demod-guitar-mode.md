<!--
SPDX-FileCopyrightText: 2026 DeMoD LLC
SPDX-License-Identifier: BSD-3-Clause
-->
# DeMoD Guitar Mode (`custom.demod.guitarMode`)

DeMoD Guitar Mode turns an Oligarchy host into a low-latency guitar/bass rig on
top of the DeMoD desktop suite. It is **opt-in** and off by default
(`custom.demod.guitarMode.enable = false`). With it off, nothing described here
is installed or configured, and existing hosts evaluate exactly as before.

It is part of the DeMoD suite, so it requires `custom.demod.enable = true`.
Enabling Guitar Mode without the suite fails evaluation with an assertion
rather than switching the suite on silently.

```nix
custom.demod = {
  enable = true;
  guitarMode = {
    enable = true;
    # quantum = 64;        # tracking buffer, samples (128 is a safer start on weaker CPUs)
    # sampleRate = 48000;
    # host = "guitarix";   # guitarix | carla | demod-dsp-studio | none
  };
};
```

## What it configures

### PipeWire clock drop-in

Guitar Mode adds `/etc/pipewire/pipewire.conf.d/91-demod-guitar-mode.conf`
through `services.pipewire.extraConfig.pipewire."91-demod-guitar-mode"`:

| Key | Option | Default |
|---|---|---|
| `default.clock.rate` | `custom.demod.guitarMode.sampleRate` | `48000` |
| `default.clock.quantum` | `custom.demod.guitarMode.quantum` | `64` |
| `default.clock.min-quantum` | `custom.demod.guitarMode.minQuantum` | `32` |
| `default.clock.max-quantum` | `custom.demod.guitarMode.maxQuantum` | `2048` |

The persona system (`modules/personas.nix`) owns the `20-low-latency` clock
block. PipeWire merges `conf.d` fragments in file-name order, so the `91-`
drop-in is applied after `20-low-latency` and takes precedence for the keys it
sets, without editing the persona module. `max-quantum` is raised from the
persona value of 512 to 2048 so the desktop buffer can be restored live (see
below). 64 samples at 48 kHz is about 1.3 ms per period.

The drop-in takes effect when PipeWire next starts (log out and back in, or
`systemctl --user restart pipewire wireplumber`).

### JACK and realtime

Guitar Mode sets `services.pipewire.jack.enable` and `security.rtkit.enable`
with `mkDefault`, so JACK clients (guitarix, Carla, DSP rigs) run through the
PipeWire JACK bridge and audio threads can get realtime priority. Every
Oligarchy host already enables both, plus the `@audio` PAM limits (`rtprio`,
`memlock`, `nice`) in `configuration.nix`; a host can still override the
`mkDefault` values.

### Guitar/bass stack

The default package set (`custom.demod.guitarMode.packages = null`) is curated
from nixpkgs. Each package was checked to exist and not be broken in this
flake's pinned nixpkgs:

| Package | Role |
|---|---|
| `guitarix` | amp, cabinet and pedal simulation (JACK standalone and LV2) |
| `carla` | plugin rack / patchbay host for LV2, VST and LADSPA |
| `lsp-plugins` | EQ, compressors, gates, limiters, analysers |
| `calf` | studio effects suite |
| `dragonfly-reverb` | reverbs |
| `gxplugins-lv2` | Guitarix LV2 plugin collection |
| `neural-amp-modeler-lv2` | neural amp model captures (`.nam`) |
| `lingot` | tuner |
| `qjackctl` | JACK patchbay / transport GUI |
| `qpwgraph` | PipeWire graph manager |
| `jack-example-tools` | `jack_lsp` / `jack_connect` |

Set `packages` to a list to replace the default set. The `lib/lv2` directories
of the installed packages are added to `LV2_PATH` so hosts find the plugins.

Some of these packages are already installed by the default system package
list (`guitarix`, `carla`, `qjackctl`); listing them again is harmless.

## `oligarchy-guitar-mode`

```text
oligarchy-guitar-mode status          (default) clock, devices, JACK bridge, DeMoD
oligarchy-guitar-mode on [--launch]   force the tracking quantum
oligarchy-guitar-mode off             force the desktop quantum
oligarchy-guitar-mode reset           drop the forced quantum (back to config)
oligarchy-guitar-mode launch          start the configured host
```

- `on` sets `clock.force-quantum` through `pw-metadata -n settings 0` to
  `custom.demod.guitarMode.quantum`, the same live mechanism `dsp-quantum` and
  the persona switch use. `off` forces
  `custom.demod.guitarMode.desktopQuantum` (default `1024`). `reset` sets the
  forced quantum to `0`, so PipeWire returns to the configured default.
- A forced quantum lasts until it is changed again or PipeWire restarts.
- `status` reports the drop-in, the live quantum and rate with the resulting
  period in ms, PipeWire sinks and sources (`wpctl status`), whether the JACK
  bridge answers (`pw-jack jack_lsp`), and whether DeMoD is installed and
  `demod-engine.service` is active.
- `launch` and `on --launch` start `custom.demod.guitarMode.host` (default
  `guitarix`). A **DeMoD Guitar Mode** desktop entry runs
  `oligarchy-guitar-mode on --launch` in a terminal.

The helper runs as the logged-in user and needs no privileges.

## Limits

- Real round-trip latency depends on the audio interface, its driver and the
  USB controller, not only on the quantum. Very small buffers can cause xruns
  on busy systems; raise `quantum` to `128` if you hear dropouts.
- Guitar Mode does not change the kernel, CPU isolation or the DSP VM. For the
  isolated ArchibaldOS DSP coprocessor, see `custom.vm.dsp` and DSP rigs
  (`custom.dsp`).

## Tests

`nix build .#demod-contract` checks that Guitar Mode is off by default and
leaves hosts unchanged, that enabling it evaluates cleanly, installs the
drop-in, helper and package stack, and that enabling it without
`custom.demod.enable` fails an assertion.
