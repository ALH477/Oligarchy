# TODO — what still needs doing in this distro

Single index so an agent landing cold reads one file, not seven roadmaps. One
line per item: priority, status, a one-line summary, difficulty, and a pointer
to the owning doc or `file:line` where the load-bearing detail lives. Keep it
an index — the reasoning stays in the linked docs, never duplicated here.

**Status words:** `open` · `in-progress` · `done`. Flip a status in the same
commit that ships the work; never delete a line (append a new one instead —
the history is the audit trail).

**Difficulty scale** (time + risk for an agent with repo context, not a new
hire):
- **S** — small: one touchpoint, mechanical, gates exist. (< ~half day)
- **M** — medium: a real change across 1–2 subsystems, needs a gate or test.
- **L** — large: multi-subsystem, new mechanism, or new gate must be authored.
- **XL** — long-horizon/research: dependency-chained, hardware-blocked, or
  "until there's a need" — listed so it isn't lost, not planned.

**Priorities:** P0 blocks installs · P1 shipped-subsystem gaps · P2 shipped
but deferred · P3 cutover tails · P4+ later/deferred work.

---

## P0 — Hosts (block installs on real hardware)

```
[P0] [open]      hosts — nixos-fw13 (Framework 13 AMD 7040, iGPU only) is a UUID
                 stub "not yet verified on real hardware". Needs a real-hardware
                 boot + display validation pass; no expansion-bay dGPU path to
                 trip rule 7, but iGPU/DP audio/wifi still unverified.  M
                 → flake.nix:944-970, hosts/framework13/hardware-configuration.nix

[P0] [open]      hosts — nixos-intel (any Intel laptop, iGPU, CPU inference) stub,
                 unverified. Same class of pass as fw13 plus the CPU-only AI
                 inference path.  M
                 → flake.nix:971, hosts/intel/hardware-configuration.nix

[P0] [open]      hosts — nixos-optimus (Intel+Nvidia hybrid) stub, unverified.
                 The only host where the iGPU/dGPU split is live, so it needs the
                 display-path rule-7 check plus PRIME offload validation.  M
                 → flake.nix (nixos-optimus block), home/hyprland/default.nix assertion
```

## Cross-cutting / operational (live risk, not a subsystem)

```
[OP] [in-progress] disk — root was 100% full (home-manager activation + clamav
                 failed with ENOSPC). AutoUpgrade is now armed and rebuilds the
                 store daily, so without a GC/retention policy it re-fills.
                 Decide: keep N generations, `nix-collect-garbage -d` cadence,
                 autoUpgrade store-budget guard.  S–M
                 → configuration.nix system.autoUpgrade, docs/security-hardening.md
                   Phase 6.6

[OP] [open]      docs — docs/fr/ French translations are untracked on disk and an
                 in-flight artifact. Decide keep/merge/translate-forward, then
                 commit or remove. AGENTS.md rule: no `git add -A`.  S
                 → docs/fr/
```

## P1 — Plugins tier roadmap  (`docs/plugins-roadmap.md`; one stage per commit)

```
[P1] [open]      plugins stage 2 leftover — signed-path naming /
                 `custom.p2pCache.servePackages` wiring is the only still-open
                 stage-2 gap; mechanism is complete and proven.
                 → docs/plugins-roadmap.md "Stage 2 leftovers" (~line 812)  M

[P1] [done]      plugins stage 4 — tier-2 gate exercises qemu only, but the
                 workstation hypervisor is cloud-hypervisor; the transports
                 differ (kernel vhost-vsock vs userspace-vsock-behind-unix).
                 Added `tier2-runtime-cloud-hypervisor`; it found and fixed a
                 real bug where cloud-hypervisor's own umask left the vsock
                 socket 0700, so the host proxy could not connect even though
                 the guest booted. Both hypervisor gates pass.  L
                 → docs/plugins-roadmap.md gap 8 (~line 947),
                   modules/oligarchy-plugins/flake.nix, modules/plugins.nix

[P1] [done]      plugins stage 4 — cids are name-derived (`lib/cids.nix`), not
                 sorted-position, so add/remove/reorder no longer renumbers a
                 guest. Explicit `vsockCid` pins/collision escape hatch; duplicate
                 CID is an eval-time assertion. Gate: `nix build
                 .#plugins-cid-stability` evaluates declared.json and the
                 microvm runner config for three plugin sets.  M
                 → docs/plugins-roadmap.md gap 10

[P1] [open]      plugins stage 4 — each tier-2 plugin is a full NixOS closure;
                 no warning tells an operator that 4 plugins = 4 systems + 4
                 rebuilds. Surface it.  S
                 → docs/plugins-roadmap.md gap 11

[P1] [open]      plugins — vm-manager/ (quickemu/QEMU guests) and microvm.nix
                 will manage VMs on the same host; that interaction is unexercised
                 (no option collision today, but unverified).  M
                 → docs/plugins-roadmap.md gap 9, vm-manager/, modules/dsp-vm.nix
```

## P2 — P2P substituter  (`docs/p2p-substituter-roadmap.md`)

```
[P2] [done]      p2p gap 20 — mDNS peer discovery (`_oligarchy-p2p._tcp`) now
                 browses and advertises via pure-Rust mdns-sd. Addresses only:
                 filtered to private ranges, merged with static peers, capped
                 at 64, still bounded by rule 2 (trust stays in Nix). Gate:
                 `nix build .#p2p-mdns` (leecher has no static peers).  L
                 → docs/p2p-substituter-roadmap.md gap 20

[P2] [open]      p2p gap 37 — `acceptFromPeers` can't express "everything in that
                 closure": a large local rebuild (patched kernel, toolchain bump)
                 yields many paths, each must be listed, and publishing the
                 peer's closureInfo list is circular. Consumer with the same pinned
                 flake can name roots; one that can't is left with `"*"`.
                 Documented as by-design; only revisit if multi-admin peers appear.  L / XL
                 → docs/p2p-substituter-roadmap.md gap 37

[P2] [open]      p2p maintenance — periodic cache scrub belongs with stage-4
                 seeding (a rotted entry is caught next time it's asked for, but
                 seeding re-serves stale data); a `p2p-daemon-down` eval/VM gate is
                 still on the list.  M
                 → docs/p2p-substituter-roadmap.md gaps 1/seed, stage 5 notes

[P2] [by-design, deferred] p2p gap 38 — peer key + daemon-RCE two-compromise fix is
                 deliberately NOT built (needs Ed25519 + Nix fingerprint-format
                 reimplementation + IPC out of an AF_UNIX-blocked daemon; reverses
                 "Nix does the crypto"). Only becomes the right call if peers the
                 operator doesn't administer appear. Listed so it's not lost.  XL
                 → docs/p2p-substituter-roadmap.md gap 38
```

## P3 — MCP servers  (`docs/mcp-servers-roadmap.md`)

```
[P3] [open]      mcp — Phase 6 "Cutover + cleanup" is the open tail. Phases 0–5
                 (scaffold, aspect servers, ports-sec, umbrella router, NixOS
                 wiring) landed.  M
                 → docs/mcp-servers-roadmap.md "Phase 6" (~line 501)

[P3] [open]      mcp — keep the seven `aspectNames` lists in sync or silent
                 `exec failed`. Add/confirm a gate that fails eval if they drift
                 (allowlist.rs, umbrella/main.rs, flake.nix, nixos-module.nix,
                 .mcp.json, README, architecture.md §9).  M
                 → AGENTS.md "Adding an MCP aspect", .mcp.json, modules/mcp-servers/
```

## P4 — Forge  (`docs/oligarchy-forge-roadmap.md`)

```
[P4] [deferred]  forge — `oligarchy-forge serve` web frontend (Axum over
                 forge-core). Only worth building once usage is multi-user; local
                 web UI is the worst fit for an SSH/terminal-first workflow.  L
                 → docs/oligarchy-forge-roadmap.md "Deferred"

[P4] [deferred]  forge — gVisor/microVM as the DEFAULT isolation tier. Rootless
                 Podman + seccomp stays default; gVisor/microVM opt-in
                 (security-strict) until there are untrusted-code users.  L
                 → docs/oligarchy-forge-roadmap.md "Deferred"

[P4] [deferred]  forge — `nix-bindings-rust` C-FFI backend (devenv-style sub-100ms
                 cached evals). Only worth it if `nix eval` shell-out latency
                 becomes a felt problem in the interactive picker.  L
                 → docs/oligarchy-forge-roadmap.md "Deferred"

[P4] [deferred]  forge — hosted extension/skill hub. Zero-cost start: flake
                 registry + curated `extensions/` dir + static index. Graduate to
                 a hub only if a community forms.  M
                 → docs/oligarchy-forge-roadmap.md "Deferred"
```

## P5 — Localization  (`docs/localization-roadmap.md`; stages 0–2 landed)

```
[P5] [open]      locale stage 3 — Nix and bash strings.  M
                 → docs/localization-roadmap.md stage 3 (~line 826)

[P5] [open]      locale stage 4 — Rust strings.  M–L
                 → docs/localization-roadmap.md stage 4 (~line 838)

[P5] [open]      locale stage 5 — content and voice.  L
                 → docs/localization-roadmap.md stage 5 (~line 845)
```

## P6 — Exsecutor kernel  (`docs/exsecutor-kernel-roadmap.md`; K0–K7, dependency-chained)

```
[P6] [open]      exsecutor K0 — hardened baseline (no prerequisites; starts the
                 ladder).  XL
                 → docs/exsecutor-kernel-roadmap.md "K0" (~line 444)

[P6] [open]      exsecutor K1 — the policy compiler; its consumers need K0 only.  XL
                 → docs/exsecutor-kernel-roadmap.md "K1" (~450)

[P6] [deferred]  exsecutor K2–K7 — kernel-eligible (K2) → emits kernel objects
                 (K3) → sealed in-kernel ruleset (K4) → agent isolation (K5) →
                 stronger hardware tiers (K6, blocked on hardware) → fork
                 maintenance (K7, continuous from K3). Long-horizon; don't
                 schedule, revisit per dependency.  XL
                 → docs/exsecutor-kernel-roadmap.md K2–K7 (~458–497)
```

## P7 — Security-hardening tail  (`docs/security-hardening.md`)

```
[P7] [done]     steam sandbox — Phase 7 verified live 2026-12-09 (pre-switch,
                 gen 306): the slice exists and MemorySwapMax=0, a transient
                 unit lands in steam-noswap.slice (its process's cgroup was
                 .../steam.slice/steam-noswap.slice/…), and NoNewPrivs reads 1
                 from INSIDE the wrapped process. NOTE: `systemctl --user show
                 <transient> -p NoNewPrivileges` reports `no` even when it IS
                 set — a stale systemd-258 show-dbus readout for transient user
                 units, not enforcement. Verify from inside: read
                 /proc/self/status in the wrapped process. The launcher wires
                 the full property set through configuration.nix's
                 steamNoSwapLauncher + home/apps/desktop-entries.nix.  S
                 → docs/security-hardening.md "Phase 7" (~252),
                   configuration.nix steamNoSwapLauncher, home/apps/desktop-entries.nix

[P7] [opt-in, last] p2p-substituter Phase 8 — enable LAST, in the doc's order,
                 only after every prior phase soaks.  n/a until opted-in
                 → docs/security-hardening.md "Phase 8" (~303)
```

---

## Long-horizon roadmaps not itemized above (kept off this tracker on purpose)

These exist and carry their own living status; pull from them only when their
preconditions land:
- `docs/agent-sandbox-design.md` — declarative tier-2 coding-agent sandbox shape
  (K5 design note), needs plugins stage-5 plumbing first.
- `docs/exsecutor-kernel-roadmap.md` — full K-ladder, dependency-chained, some
  hardware-blocked.

A tracker that lists 2-year-out items rots; these stay linked, not duplicated.

---

_Last reconciled: 2026-12-09 @ `65b7872` + P7 steam-sandbox verification
(feat/forge-sandbox-lockdown post-PR #58) + P1 cloud-hypervisor tier-2 gate
(closed; both hypervisor gates pass) + P2 mDNS discovery (closed; `.#p2p-mdns`
passes, along with the full p2p subflake check) + P1 stable plugin cids
(closed; `.#plugins-cid-stability` plus both tier-2 hypervisor gates). If this
header is more than a couple of weeks behind `git log`, trust the roadmap docs
over this file and refresh the stale lines._
