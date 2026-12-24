{ config, lib, pkgs, ... }:

# ============================================================================
# Hardware platform abstraction
# ============================================================================
# Extracts the GPU / CPU / AI-acceleration decisions that used to be hardcoded
# for the Framework 16 AMD board so the same tree can also target pure-Intel and
# Intel + Nvidia Optimus laptops. The `amd` + `framework` defaults reproduce the
# original Framework-16 configuration exactly, so the `nixos` target is unchanged.
# ============================================================================

with lib;

let
  cfg = config.custom.platform;
  isOptimus = cfg.gpu == "nvidia-optimus";
in
{
  options.custom.platform = {
    gpu = mkOption {
      type = types.enum [
        "amd"
        "intel"
        "nvidia-optimus"
        # Generic-hardware modes (PR 1 of the portability series). Nothing
        # selects these by default; the three modes above are unchanged.
        "nvidia" # desktop Nvidia driving the display
        "amd-nvidia" # AMD iGPU/CPU + Nvidia dGPU, PRIME render offload
        "auto" # unknown/unsupported GPU: modesetting only, no vendor stack
        "apple" # Apple Silicon (Asahi AGX / Mesa via nixos-apple-silicon)
      ];
      default = "amd";
      description = "Primary GPU stack to configure.";
    };

    cpu = mkOption {
      type = types.enum [ "amd" "intel" "apple" ];
      default = "amd";
      description = "CPU vendor (selects pstate/thermal policy).";
    };

    displayGpu = mkOption {
      type = types.enum [ "dgpu" "igpu" ];
      # Default tracks hasDgpu rather than hardcoding "dgpu": on the intel /
      # nvidia-optimus hosts "dgpu" is a lie that only survives because both
      # consumers gate on gpu == "amd". Carry the honest value instead.
      default = if cfg.hasDgpu then "dgpu" else "igpu";
      description = ''
        Which AMD GPU an app gets when it OPTS IN to offload, on hosts with
        both an iGPU and a dGPU, via Mesa's DRI_PRIME device-select. "dgpu"
        (default) sends opted-in apps to the discrete GPU; "igpu" keeps them
        on the integrated GPU for battery/thermal efficiency. Only applied
        when custom.platform.gpu == "amd".

        This is NOT a session-wide setting, and must not become one. Apps
        that do not opt in are unaffected and render on whatever Mesa picks
        by default, which is the device driving the panel. There are exactly
        three opt-in routes:

          - Steam          -> programs.steam `extraEnv` (configuration.nix)
          - anything else  -> `dgpu-run <cmd>` (home/scripts/default.nix)
          - a systemd unit -> `Environment=` on that unit

        Exporting DRI_PRIME for the whole session instead (e.g. an `env=`
        line in hyprland.conf, which also reaches the systemd user manager)
        is a bug, not a shortcut: the internal panel hangs off the iGPU, so
        it makes every client's every frame a cross-device dmabuf import —
        visible artifacts and flicker — and pins the dGPU resident at 0%
        busy where amdgpu runtime PM can never suspend it. See
        docs/dgpu-steam-forcing.md.

        This does NOT affect Hyprland/Aquamarine's own backend device — the
        compositor always uses whatever Mesa/KMS picks by default (the
        iGPU). Do not try to steer Aquamarine's own device (e.g. via
        AQ_DRM_DEVICES) to the dGPU: its own outputs are the Graphics
        Module's rear ports, and it has no path at all to the internal panel
        (see docs/dgpu-steam-forcing.md), so telling the compositor's
        backend to open it as primary is a fatal, unrecoverable crash
        (CCompositor::initServer -> throwError -> SIGABRT) with no
        fallback — this took the whole session and greetd down when tried.
      '';
    };

    dgpuPciId = mkOption {
      type = types.nullOr types.str;
      default = "0000:03:00.0"; # Navi 33 / RX 7700S dGPU expansion module
      description = ''
        PCI bus id of the discrete AMD GPU (from `lspci`). null means no
        discrete GPU id is known (generic hardware); the DRI_PRIME opt-in
        routes (Steam extraEnv, dgpu-run) then skip dGPU routing.
      '';
    };

    igpuPciId = mkOption {
      type = types.nullOr types.str;
      default = "0000:c5:00.0"; # Phoenix1 780M, drives eDP
      description = "PCI bus id of the integrated AMD GPU (from `lspci`). null when unknown.";
    };

    rocmGfxOverride = mkOption {
      type = types.nullOr types.str;
      default = "11.0.2"; # RDNA3 (Framework 16: 780M / RX 7700S)
      description = ''
        HSA_OVERRIDE_GFX_VERSION passed to the ROCm AI stack on gpu = "amd"
        hosts. The default keeps the Framework 16's RDNA3 override. Set null
        to let ROCm detect the GFX version itself (other AMD generations).
        Ignored on non-amd GPU modes.
      '';
    };

    framework = mkOption {
      type = types.bool;
      default = true;
      description = "Apply Framework-specific tweaks (USB quirks, fan control) common to both the 13 and 16.";
    };

    frameworkModel = mkOption {
      type = types.nullOr (types.enum [ "13" "16" ]);
      default = if cfg.framework then "16" else null;
      description = ''
        Which Framework chassis this is, for banner/display text only (the
        16-specific "You are based" boot banner, the boot-intro bottom
        text). Has no effect on kernel params, fan control, or USB quirks —
        those are shared by `framework = true` regardless of model. Leave
        null on non-Framework hardware.
      '';
    };

    hasDgpu = mkOption {
      type = types.bool;
      default = cfg.gpu == "amd";
      description = ''
        Whether this host actually has a second, discrete AMD GPU to route
        client-app rendering to (e.g. the Framework 16 expansion-bay dGPU).
        The Framework 13 (and a bare Framework 16 without the dGPU module)
        have only the iGPU — set this to false there so displayGpu/dgpuPciId
        DRI_PRIME routing is skipped instead of pointing at a PCI device
        that doesn't exist.
      '';
    };

    nvidia = {
      open = mkOption {
        type = types.bool;
        default = true;
        description = "Use the open Nvidia kernel module (Turing/RTX 20xx and newer).";
      };
      intelBusId = mkOption {
        type = types.str;
        default = "";
        description = "Intel iGPU PCI bus id for PRIME, e.g. \"PCI:0:2:0\".";
      };
      nvidiaBusId = mkOption {
        type = types.str;
        default = "";
        description = "Nvidia dGPU PCI bus id for PRIME, e.g. \"PCI:1:0:0\".";
      };
      amdgpuBusId = mkOption {
        type = types.str;
        default = "";
        description = "AMD iGPU PCI bus id for PRIME offload on gpu = \"amd-nvidia\" hosts, e.g. \"PCI:5:0:0\".";
      };
      igpuVendor = mkOption {
        type = types.nullOr (types.enum [ "intel" "amd" ]);
        default = if cfg.gpu == "nvidia-optimus" then "intel" else null;
        description = "Vendor of the integrated GPU paired with an Nvidia dGPU, when there is one.";
      };
    };

    formFactor = mkOption {
      type = types.nullOr (types.enum [ "laptop" "desktop" ]);
      default = null;
      description = "Chassis form factor, laptop or desktop. null means unspecified (legacy hosts).";
    };

    battery = mkOption {
      type = types.nullOr types.bool;
      default = null;
      description = "Whether the machine has a system battery. null means unspecified (consumers keep their legacy behaviour).";
    };

    touchpad = mkOption {
      type = types.nullOr types.bool;
      default = null;
      description = "Whether the machine has a touchpad. null means unspecified (consumers keep their legacy behaviour).";
    };

    bootIntroResolution = mkOption {
      type = types.str;
      default = "2560x1600";
      description = "Default services.boot-intro.resolution for this target (Framework 16 panel by default; generic hosts use 1920x1080).";
    };

    disablePcieAspm = mkOption {
      type = types.bool;
      default = true;
      description = "Pass pcie_aspm=off in boot.kernelParams. Kept true on legacy targets; false on generic hosts to avoid laptop battery drain.";
    };

    threadIrqs = mkOption {
      type = types.bool;
      default = true;
      description = "Pass threadirqs in boot.kernelParams so rtkit can prioritize audio IRQ handlers. Opt-in on generic hosts.";
    };

    fingerprint = mkOption {
      type = types.bool;
      default = true;
      description = "Default value for services.fprintd.enable. False on generic hosts where a fingerprint reader may not exist.";
    };

    lidSwitchAction = mkOption {
      type = types.str;
      default = "ignore";
      description = "Default logind HandleLidSwitch* action. Legacy targets keep \"ignore\"; generic hosts use \"suspend\".";
    };
  };

  config = mkMerge [
    # ── Assertions ──────────────────────────────────────────────────────────
    {
      assertions = [
        {
          assertion = !isOptimus || (cfg.nvidia.intelBusId != "" && cfg.nvidia.nvidiaBusId != "");
          message = ''
            custom.platform.gpu = "nvidia-optimus" requires both
            custom.platform.nvidia.intelBusId and .nvidiaBusId to be set.
            Find them with: lspci | grep -E 'VGA|3D|Display'  (convert "01:00.0" -> "PCI:1:0:0").
          '';
        }
        {
          assertion = cfg.gpu != "amd-nvidia" || (cfg.nvidia.amdgpuBusId != "" && cfg.nvidia.nvidiaBusId != "");
          message = ''
            custom.platform.gpu = "amd-nvidia" requires both
            custom.platform.nvidia.amdgpuBusId and .nvidiaBusId to be set.
            Find them with: lspci | grep -E 'VGA|3D|Display'  (convert "01:00.0" -> "PCI:1:0:0").
          '';
        }
        {
          # displayGpu/hasDgpu only matter on the AMD dual-GPU path — both
          # consumers (home/hyprland's gpuEnv, the Steam package override)
          # gate their DRI_PRIME routing on gpu == "amd" already.
          assertion = cfg.gpu != "amd" || cfg.displayGpu != "dgpu" || cfg.hasDgpu;
          message = ''
            custom.platform.displayGpu = "dgpu" requires custom.platform.hasDgpu = true
            (this host has no discrete GPU configured).
          '';
        }
      ];
    }

    # ── GPU: AMD (Framework 16 default — reproduces the original config) ─────
    (mkIf (cfg.gpu == "amd") {
      boot.kernelParams = [
        "amdgpu.abmlevel=0"
        "amdgpu.sg_display=0"
        "amdgpu.exp_hw_support=1"
      ];
      boot.initrd.kernelModules = [ "amdgpu" ];
      boot.kernelModules = [ "amdgpu" ];
      hardware.graphics.extraPackages = with pkgs; [
        rocmPackages.clr
        rocmPackages.clr.icd
      ];
      services.ollamaAgentic.acceleration = mkDefault "rocm";
    })

    # Split out so rocmGfxOverride = null leaves the option unset (ROCm
    # auto-detects). With the default "11.0.2" this is the original definition.
    (mkIf (cfg.gpu == "amd" && cfg.rocmGfxOverride != null) {
      services.ollamaAgentic.advanced.rocm.gfxVersionOverride = mkDefault cfg.rocmGfxOverride;
    })

    # ── GPU: pure Intel ──────────────────────────────────────────────────────
    # The iGPU userspace + i915 module are provided by nixos-hardware's
    # common-gpu-intel (wired per-host in flake.nix).
    (mkIf (cfg.gpu == "intel") {
      environment.sessionVariables.LIBVA_DRIVER_NAME = "iHD";
      services.ollamaAgentic.acceleration = mkDefault null; # CPU inference
    })

    # ── GPU: Intel + Nvidia Optimus (PRIME render offload) ───────────────────
    # videoDrivers, prime.offload.enable and the `nvidia-offload` command come
    # from nixos-hardware's common-gpu-nvidia (prime.nix); the Intel iGPU (i915,
    # media driver) from common-gpu-intel — both wired per-host in flake.nix.
    # This branch supplies the rest (bus ids, open module, CUDA, etc.).
    (mkIf isOptimus {
      environment.sessionVariables.LIBVA_DRIVER_NAME = "iHD";

      hardware.nvidia = {
        modesetting.enable = true;
        open = cfg.nvidia.open;
        nvidiaSettings = true;
        powerManagement.enable = true;
        powerManagement.finegrained = true; # dGPU sleeps when offload-idle
        package = config.boot.kernelPackages.nvidiaPackages.stable;
        prime = {
          intelBusId = cfg.nvidia.intelBusId;
          nvidiaBusId = cfg.nvidia.nvidiaBusId;
        };
      };

      # CUDA for the local AI stack (ollama cuda image + container runtime)
      hardware.nvidia-container-toolkit.enable = true;
      services.ollamaAgentic.acceleration = mkDefault "cuda";
    })

    # ── GPU: desktop Nvidia (Nvidia drives the display) ──────────────────────
    (mkIf (cfg.gpu == "nvidia") {
      services.xserver.videoDrivers = [ "nvidia" ];

      hardware.nvidia = {
        modesetting.enable = true;
        open = mkDefault cfg.nvidia.open;
        nvidiaSettings = true;
        powerManagement.enable = true;
        powerManagement.finegrained = false; # no iGPU to hand off to
        package = config.boot.kernelPackages.nvidiaPackages.stable;
      };

      hardware.nvidia-container-toolkit.enable = true;
      services.ollamaAgentic.acceleration = mkDefault "cuda";
    })

    # ── GPU: AMD iGPU + Nvidia dGPU (PRIME render offload) ───────────────────
    # Unlike Optimus, no nixos-hardware nvidia module is assumed here, so this
    # branch sets videoDrivers and prime.offload itself.
    (mkIf (cfg.gpu == "amd-nvidia") {
      services.xserver.videoDrivers = [ "amdgpu" "nvidia" ];

      hardware.nvidia = {
        modesetting.enable = true;
        open = mkDefault cfg.nvidia.open;
        nvidiaSettings = true;
        powerManagement.enable = true;
        prime = {
          offload = {
            enable = true;
            enableOffloadCmd = true;
          };
          amdgpuBusId = cfg.nvidia.amdgpuBusId;
          nvidiaBusId = cfg.nvidia.nvidiaBusId;
        };
        package = config.boot.kernelPackages.nvidiaPackages.stable;
      };

      hardware.nvidia-container-toolkit.enable = true;
      services.ollamaAgentic.acceleration = mkDefault "cuda";
    })

    # ── GPU: auto (generic fallback) ─────────────────────────────────────────
    # Modesetting/Mesa only; no vendor kernel params or AI acceleration.
    (mkIf (cfg.gpu == "auto") {
      hardware.graphics.enable = true;
      services.ollamaAgentic.acceleration = mkDefault null; # CPU inference
    })

    # ── GPU: Apple Silicon (Asahi Linux) ─────────────────────────────────────
    # Graphics and Mesa AGX stack are configured by nixos-apple-silicon.
    (mkIf (cfg.gpu == "apple") {
      services.ollamaAgentic.acceleration = mkDefault null; # CPU inference
    })

    # ── CPU: AMD ─────────────────────────────────────────────────────────────
    (mkIf (cfg.cpu == "amd") {
      boot.kernelParams = [ "amd_pstate=active" ];
    })

    # ── CPU: Intel ───────────────────────────────────────────────────────────
    (mkIf (cfg.cpu == "intel") {
      services.thermald.enable = true; # Intel-only; manages thermals on Intel CPUs
    })

    # ── Framework-16-specific tweaks ─────────────────────────────────────────
    (mkIf cfg.framework {
      boot.kernelParams = [
        "usbcore.autosuspend=-1"
        # Prefer single bandwidth schedule under multi USB-audio; dual schemes
        # add scheduling complexity on AMD XHCI (c5:00.3 HC death thrash 2026-07-11).
        "usbcore.use_both_schemes=n"
        # DO NOT force xhci_hcd.quirks=0x40 (XHCI_TRUST_TX_LENGTH). That global
        # quirk co-occurred with "stop endpoint" / "HC died" under dual isoc
        # USB audio patchbay thrash on 1022:15b9. Let the driver pick AMD quirks.
        "usb-storage.quirks=:u"
      ];

      # ── Fan control ────────────────────────────────────────────────────────
      # The fw-fanctrl module is wired in from flake.nix but was never enabled,
      # which left the EC's stock curve as the *only* thermal actuator. That
      # curve is tuned for light desktop use and lags badly under a sustained
      # all-core load (nix builds, cargo), so the package rides 85-95C and the
      # fans only wake up once it is already too late.
      #
      # `agile` is the `medium` speed curve (15% -> 40C, 30% -> 60C, 40% -> 70C,
      # 80% -> 75C, 100% -> 85C) with a 15s moving average and a 3s update tick
      # instead of medium's 30s/5s, so it actually tracks bursty build load
      # rather than smoothing it away. On battery we fall back to `lazy` for
      # runtime and noise.
      hardware.fw-fanctrl = {
        enable = true;
        config = {
          defaultStrategy = "agile";
          strategyOnDischarging = "lazy";
        };
      };

      # Framework hardware check: any genuine Framework board (13 or 16) gets
      # told it's based, printed straight to the boot console before the
      # splash/display-manager claim the tty.
      systemd.services.framework-based-banner = {
        description = "Tell the user they are based (Framework ${cfg.frameworkModel or "?"} detected)";
        wantedBy = [ "sysinit.target" ];
        after = [ "systemd-udevd.service" ];
        before = [ "boot-intro-player.service" "display-manager.service" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = pkgs.writeShellScript "framework-based-banner" ''
            printf '\n\033[1;32mYou are based.\033[0m\n' > /dev/console 2>/dev/null || true
          '';
        };
      };
    })
  ];
}
