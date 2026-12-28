<!--
SPDX-FileCopyrightText: 2026 DeMoD LLC
SPDX-License-Identifier: BSD-3-Clause
-->

# CPU Firmware Hardening and Audit

`custom.security.cpuFirmwareHardening` is an opt-in set of operating-system controls for x86 CPU firmware and management co-processors. It is disabled by default. It complements the preset-driven `hardware.cpuSecurity` module in `modules/cpu-security.nix`.

NixOS cannot remove hardware backdoors from x86 silicon or ROM microcode. This module only changes what the Linux host does.

## What NixOS can do

- Reduce the Linux host driver attack surface exposed by Intel Management Engine (ME) and AMD Platform Security Processor (PSP).
- Enable kernel CPU vulnerability mitigations and IOMMU DMA translation.
- Control whether NixOS supplies CPU microcode updates and whether Linux loads them.
- Report the microcode revision, CPU vulnerability status, loaded drivers, device nodes, BIOS/UEFI information and relevant kernel log messages.

## What NixOS cannot do

- Remove or rewrite backdoors or undocumented functions in x86 silicon or in the microcode stored in CPU ROM. Chris Domas's Black Hat 2018 talk, "GOD MODE unlocked: Hardware backdoors in x86 CPUs", described undocumented cores in some x86 processors. An operating-system configuration cannot remove such hardware.
- Physically disable Intel ME or AMD PSP. Both run independently of Linux, and Intel ME starts before the operating system. Blacklisting a driver does not stop the co-processor.
- Prove that a machine is free of hardware backdoors. The audit command reports only information exposed by Linux.

Reducing or disabling management co-processors requires board-specific firmware work, such as `me_cleaner`, coreboot or Libreboot, and support varies by motherboard. Flashing modified firmware can make a machine unbootable. Even these tools often cannot remove every proprietary component. Another option is to move to hardware with more open firmware, such as some RISC-V boards; openness still depends on the specific board and its firmware.

## Configuration

Add the controls you want to your NixOS configuration, rebuild, and reboot. Driver and kernel command-line changes take full effect after a reboot.

```nix
custom.security.cpuFirmwareHardening = {
  enable = true;

  blacklist.intelME = true;
  blacklist.amdPsp = false;

  mitigations = "auto,nosmt";
  iommu = true;
};
```

All options below are under `custom.security.cpuFirmwareHardening`.

| Option | Default | Effect |
|---|---|---|
| `enable` | `false` | Enables this module. When enabled with all other options at their defaults, it enables microcode updates and installs the audit command. When disabled, the module changes nothing. |
| `blacklist.intelME` | `false` | Blocks `mei`, `mei_me`, `mei_hdcp`, `mei_pxp` and `mei_gsc`. |
| `blacklist.amdPsp` | `false` | Blocks `ccp`, `ccp_crypto` and `psp`. |
| `microcode.intel` | `true` | Sets `hardware.cpu.intel.updateMicrocode`. |
| `microcode.amd` | `true` | Sets `hardware.cpu.amd.updateMicrocode`. |
| `microcode.disableLoader` | `false` | Adds `dis_ucode_ldr`. Requires both microcode update options to be `false`. |
| `mitigations` | `"preserve"` | `"preserve"`, `"auto"` or `"auto,nosmt"`. |
| `iommu` | `false` | Forces IOMMU DMA translation. |

### Driver blacklists

The Intel and AMD switches are independent. Each selected driver is added to `boot.blacklistedKernelModules`, blocked through a modprobe `install` rule, and listed in the kernel's `module_blacklist=` boot parameter so that the initrd also refuses to load it.

These controls do not remove drivers compiled directly into the kernel. A privileged user may still be able to load a module by other means. The audit command reports built-in drivers when the running kernel provides that information.

Blocking Intel ME drivers can break HDCP, protected media, Intel graphics firmware updates and, on some systems, access to firmware TPM features.

**Warning:** blacklisting `ccp` can disable hardware crypto, hardware random number generation, AMD SEV/TEE and TPM-adjacent features. It does **not** turn off the AMD PSP co-processor itself; it only removes the Linux host driver attack surface. In mainline Linux, AMD PSP support is part of the `ccp` driver. If you unlock disks with a TPM, verify that your unlock method still works before relying on this configuration.

### Microcode

Microcode updates fix CPU errata and security vulnerabilities, so keeping them enabled is recommended. When this module is enabled, both Intel and AMD updates are included by default. This covers generic x86 installations, and each CPU applies only microcode intended for it.

**Warning:** disabling microcode updates leaves known CPU errata and vulnerabilities unpatched. It does **not** remove ROM microcode or microcode that the BIOS/UEFI firmware already loaded.

To opt out completely:

```nix
custom.security.cpuFirmwareHardening = {
  enable = true;
  microcode = {
    intel = false;
    amd = false;
    disableLoader = true;
  };
};
```

An explicit opt-out overrides the normal microcode setting made by `hardware.cpuSecurity`. A definition made with `lib.mkForce` still has higher priority. Disabling only one vendor's updates does not disable the global kernel loader. NixOS prints a warning during evaluation when updates or drivers are disabled.

### Mitigations and IOMMU

`mitigations = "auto,nosmt"` disables simultaneous multithreading when the kernel needs to do so to mitigate cross-thread vulnerabilities. This can substantially reduce performance. The parameter is placed after the `mitigations=auto` parameter added by `hardware.cpuSecurity`, so the stricter setting takes effect.

`iommu = true` adds `iommu=force` and `iommu.passthrough=0`. On Intel hosts and on the hardware-neutral generic profile (`custom.platform.gpu = "auto"`), it also adds `intel_iommu=on`. Enable Intel VT-d or AMD-Vi in the firmware settings as well. AMD IOMMU is enabled by default on supported systems; Linux 7.0 no longer recognizes the legacy `amd_iommu=on` parameter that some existing configurations still emit. The IOMMU does not prevent Intel ME or AMD PSP from accessing memory with their own privileges.

Evaluation fails if the selected controls conflict with other settings, such as `mitigations=off`, `iommu=pt`, an explicit request to load a blacklisted driver, or a separate `module_blacklist=` kernel parameter.

## Audit

```sh
oligarchy-cpu-firmware-audit
sudo oligarchy-cpu-firmware-audit
```

The command is read-only. It prints:

- CPU vendor, model and microcode revision from `/proc/cpuinfo`.
- CPU vulnerability status from `/sys/devices/system/cpu/vulnerabilities/`.
- Loaded and built-in Intel ME and AMD CCP/PSP drivers, related device nodes including `/dev/mei*`, and configured blacklists.
- The current kernel command line and IOMMU devices.
- BIOS/UEFI vendor, version and date, and system and board information.
- Relevant kernel log messages. `hardware.cpuSecurity` restricts `dmesg` to privileged users, so use `sudo` to include these messages.

Missing or restricted information is reported as unavailable.

## Verification

```sh
nix build .#cpu-firmware-hardening-contract
```
