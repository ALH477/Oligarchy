# SPDX-FileCopyrightText: 2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause

# custom.security.cpuFirmwareHardening — opt-in OS-level controls and audit.
# Nothing here removes CPU silicon or ROM microcode, or turns off Intel ME or
# AMD PSP. See docs/cpu-firmware-hardening.md.
{ config, lib, pkgs, ... }:

let
  cfg = config.custom.security.cpuFirmwareHardening;
  inherit (lib) mkOption mkIf mkMerge types optional optionals;

  normalize = name: builtins.replaceStrings [ "-" ] [ "_" ] name;
  intelModules = [ "mei" "mei_me" "mei_hdcp" "mei_pxp" "mei_gsc" ];
  # Mainline Linux builds AMD PSP support into ccp; psp covers kernels that
  # expose it separately.
  amdModules = [ "ccp" "ccp_crypto" "psp" ];
  blocked =
    optionals cfg.blacklist.intelME intelModules
    ++ optionals cfg.blacklist.amdPsp amdModules;

  cpu = config.custom.platform.cpu or null;
  # The hardware-neutral generic profile keeps cpu = "amd" by default.
  generic = (config.custom.platform.gpu or "auto") == "auto";

  params = config.boot.kernelParams;
  blacklistParam = "module_blacklist=" + lib.concatStringsSep "," blocked;

  hasValue = key: values: lib.any
    (p:
      lib.hasPrefix (key + "=") p
      && lib.any (v: lib.elem v values) (lib.splitString "," (lib.removePrefix (key + "=") p)))
    params;

  explicitModules = map normalize (config.boot.kernelModules ++ config.boot.initrd.kernelModules);
  explicitConflicts = lib.filter (m: lib.elem m explicitModules) blocked;

  otherBlacklists = lib.filter
    (p: lib.hasPrefix "module_blacklist=" p && p != blacklistParam)
    params;

  microcodeWarning = ''
    Disabling microcode updates leaves known CPU errata and vulnerabilities
    unpatched. It does NOT remove the microcode built into the CPU's ROM or
    microcode already loaded by the system firmware.
  '';

  toggle = default: description: mkOption {
    type = types.bool;
    inherit default description;
  };

  # An explicit opt-out must override the normal-priority microcode enable in
  # hardware.cpuSecurity. mkForce (50) still takes precedence over this.
  microcodeValue = enabled: if enabled then true else lib.mkOverride 90 false;

  audit = pkgs.writeShellApplication {
    name = "oligarchy-cpu-firmware-audit";
    runtimeInputs = with pkgs; [ coreutils gawk gnugrep util-linux ];
    text = builtins.readFile ./cpu-firmware-audit.sh;
  };

  mitigationConflicts = lib.filter
    (p:
      lib.hasPrefix "mitigations=" p
      && p != "mitigations=${cfg.mitigations}"
      # hardware.cpuSecurity always emits mitigations=auto. The stronger
      # auto,nosmt setting is appended after it with mkAfter.
      && !(cfg.mitigations == "auto,nosmt" && p == "mitigations=auto"))
    params;

  iommuConflicts = lib.filter
    (p:
      let
        parts = lib.splitString "=" p;
        key = builtins.head parts;
        values = lib.splitString "," (lib.concatStringsSep "=" (builtins.tail parts));
        bad =
          if key == "iommu" then [ "off" "pt" "soft" "noforce" ]
          else if key == "iommu.passthrough" then [ "1" "true" "yes" "on" "y" ]
          else if key == "intel_iommu" then [ "off" ]
          else if key == "amd_iommu" then [ "off" ]
          else [ ];
      in
      lib.any (v: lib.elem v bad) values)
    params;

  loaderDisabledElsewhere = lib.elem "dis_ucode_ldr" params
    || hasValue "microcode" [ "dis_ucode_ldr" ];
in
{
  options.custom.security.cpuFirmwareHardening = {
    enable = lib.mkEnableOption ''
      OS-level CPU firmware hardening and the oligarchy-cpu-firmware-audit command.
      This does not remove hardware backdoors or disable Intel ME or AMD PSP.
      Enabling it alone keeps microcode updates enabled and installs the audit command;
      driver blacklists, stricter mitigations and IOMMU settings are separate opt-ins
    '';

    blacklist = {
      intelME = toggle false ''
        Block the Linux host drivers for Intel Management Engine: mei, mei_me,
        mei_hdcp, mei_pxp, mei_gsc. This only removes the host driver interface;
        Intel ME itself continues to run. May break HDCP, protected media,
        graphics firmware updates and some firmware TPM access.
      '';
      amdPsp = toggle false ''
        Block the Linux host drivers for AMD Secure Processor: ccp, ccp_crypto
        and psp. WARNING: blacklisting ccp can disable hardware crypto,
        hardware random number generation, SEV/TEE and TPM-adjacent features.
        It does NOT turn off the AMD PSP co-processor itself; it only removes
        the Linux host driver attack surface.
      '';
    };

    microcode = {
      intel = toggle true (''
        Include Intel microcode updates in the initrd
        (hardware.cpu.intel.updateMicrocode). Enabled by default for both
        vendors so generic x86 hosts receive updates regardless of CPU vendor;
        the CPU applies only matching microcode. WARNING: '' + microcodeWarning);
      amd = toggle true (''
        Include AMD microcode updates in the initrd
        (hardware.cpu.amd.updateMicrocode). Enabled by default for both
        vendors so generic x86 hosts receive updates regardless of CPU vendor;
        the CPU applies only matching microcode. WARNING: '' + microcodeWarning);
      disableLoader = toggle false (''
        Add dis_ucode_ldr to disable the Linux microcode loader entirely,
        including early and late loading. Requires microcode.intel and
        microcode.amd to be false. WARNING: '' + microcodeWarning);
    };

    mitigations = mkOption {
      type = types.enum [ "preserve" "auto" "auto,nosmt" ];
      default = "preserve";
      description = ''
        Kernel CPU vulnerability mitigations. "preserve" leaves existing
        settings unchanged, "auto" adds mitigations=auto, and "auto,nosmt"
        adds mitigations=auto,nosmt, which disables SMT when needed to mitigate
        cross-thread vulnerabilities and can substantially reduce performance.
      '';
    };

    iommu = toggle false ''
      Force IOMMU DMA translation with iommu=force and iommu.passthrough=0,
      plus intel_iommu=on for Intel and generic hosts. Requires Intel VT-d or
      AMD-Vi to be enabled in firmware. Does not isolate the system from
      Intel ME or AMD PSP themselves.
    '';
  };

  config = mkIf cfg.enable (mkMerge [
    {
      assertions = [
        {
          assertion = pkgs.stdenv.hostPlatform.isx86;
          message = "custom.security.cpuFirmwareHardening supports x86 systems only.";
        }
        {
          assertion = !cfg.microcode.disableLoader || (!cfg.microcode.intel && !cfg.microcode.amd);
          message = ''
            custom.security.cpuFirmwareHardening.microcode.disableLoader requires
            both microcode.intel = false and microcode.amd = false.
          '';
        }
        {
          assertion = cfg.microcode.disableLoader || !loaderDisabledElsewhere;
          message = ''
            custom.security.cpuFirmwareHardening: another configuration disables
            the kernel microcode loader. Remove that kernel parameter or explicitly
            opt out with custom.security.cpuFirmwareHardening.microcode.
          '';
        }
        {
          assertion = explicitConflicts == [ ];
          message = ''
            custom.security.cpuFirmwareHardening blacklists kernel modules that
            boot.kernelModules or boot.initrd.kernelModules explicitly loads:
            ${lib.concatStringsSep ", " explicitConflicts}.
          '';
        }
        {
          assertion = blocked == [ ] || config.boot.modprobeConfig.enable;
          message = "custom.security.cpuFirmwareHardening driver blacklisting requires boot.modprobeConfig.enable.";
        }
        {
          assertion = blocked == [ ] || otherBlacklists == [ ];
          message = ''
            custom.security.cpuFirmwareHardening: conflicting module_blacklist
            kernel parameter(s): ${lib.concatStringsSep " " otherBlacklists}.
            The kernel uses only the last module_blacklist parameter.
          '';
        }
        {
          assertion = cfg.mitigations == "preserve" || mitigationConflicts == [ ];
          message = ''
            custom.security.cpuFirmwareHardening.mitigations conflicts with:
            ${lib.concatStringsSep " " mitigationConflicts}.
          '';
        }
        {
          assertion = !cfg.iommu || iommuConflicts == [ ];
          message = ''
            custom.security.cpuFirmwareHardening.iommu conflicts with:
            ${lib.concatStringsSep " " iommuConflicts}.
          '';
        }
      ];

      warnings =
        optional (!cfg.microcode.intel || !cfg.microcode.amd || cfg.microcode.disableLoader)
          ("custom.security.cpuFirmwareHardening: " + microcodeWarning)
        ++ optional cfg.blacklist.intelME ''
          custom.security.cpuFirmwareHardening: Intel ME host drivers are blocked.
          Intel ME itself continues to run; HDCP, protected media or firmware TPM access may stop working.
        ''
        ++ optional cfg.blacklist.amdPsp ''
          custom.security.cpuFirmwareHardening: AMD CCP/PSP host drivers are blocked.
          Hardware crypto, random number generation, SEV/TEE and TPM-adjacent features may stop working.
          AMD PSP itself continues to run.
        ''
        ++ optional ((cfg.microcode.intel || cfg.microcode.amd) && !config.hardware.enableRedistributableFirmware) ''
          custom.security.cpuFirmwareHardening enables CPU microcode updates even though
          hardware.enableRedistributableFirmware is false. CPU microcode is vendor-supplied firmware.
        '';

      hardware.cpu.intel.updateMicrocode = microcodeValue cfg.microcode.intel;
      hardware.cpu.amd.updateMicrocode = microcodeValue cfg.microcode.amd;

      environment.systemPackages = [ audit ];
    }

    (mkIf (blocked != [ ]) {
      boot.blacklistedKernelModules = blocked;
      # A modprobe blacklist only stops alias-based autoloading. install also
      # stops modprobe from loading these as dependencies, and module_blacklist
      # makes the kernel refuse to load the modules, including during initrd.
      boot.extraModprobeConfig = lib.concatLines (map
        (m: "install ${m} ${pkgs.coreutils}/bin/false")
        blocked);
      boot.kernelParams = [ blacklistParam ];
    })

    (mkIf cfg.microcode.disableLoader {
      boot.kernelParams = [ "dis_ucode_ldr" ];
    })

    (mkIf (cfg.mitigations != "preserve") {
      boot.kernelParams = lib.mkAfter [ "mitigations=${cfg.mitigations}" ];
    })

    (mkIf cfg.iommu {
      # AMD IOMMU is enabled by default in Linux; current kernels no longer
      # recognize the legacy amd_iommu=on parameter. iommu=force applies to both.
      boot.kernelParams =
        optional (cpu == "intel" || generic) "intel_iommu=on"
        ++ [ "iommu=force" "iommu.passthrough=0" ];
    })
  ]);
}
