# SPDX-License-Identifier: BSD-3-Clause
#
# platform.json -> custom.platform.* options, for a machine installed with
# hosts/installed/platform.json (written by `oligarchy-hw-detect --write-platform`).
#
# flake.nix's `mkInstalled` imports this module right after target.modules and
# before hosts/installed/local.nix whenever hosts/installed/platform.json
# exists. All option assignments use mkOverride 900 so they override the
# target's mkDefault (1000) values while still letting hosts/installed/local.nix
# (normal priority 100) override anything without mkForce.
{ platform, profile ? "nixos-generic" }:
{ lib, ... }:

let
  inherit (lib) mkIf mkOverride elem;

  p = mkOverride 900;

  validSchema = (platform.schema or null) == 1;
  apply = (profile == "nixos-generic") || (platform.applyToAllProfiles or false);

  validCpus = [ "amd" "intel" ];
  validGpus = [ "amd" "intel" "nvidia-optimus" "nvidia" "amd-nvidia" "auto" ];
  validIgpuVendors = [ "intel" "amd" ];
  validFormFactors = [ "laptop" "desktop" ];
  validFrameworkModels = [ "13" "16" ];

  hasCpu = platform ? cpu && platform.cpu != null;
  hasGpu = platform ? gpu && platform.gpu != null;
  hasIgpuVendor = platform ? igpuVendor && platform.igpuVendor != null;
  hasFormFactor = platform ? formFactor && platform.formFactor != null;
  hasFrameworkModel = platform ? frameworkModel && platform.frameworkModel != null;

  cpuOk = !hasCpu || elem platform.cpu validCpus;
  gpuOk = !hasGpu || elem platform.gpu validGpus;
  igpuVendorOk = !hasIgpuVendor || elem platform.igpuVendor validIgpuVendors;
  formFactorOk = !hasFormFactor || elem platform.formFactor validFormFactors;
  frameworkModelOk = !hasFrameworkModel || elem platform.frameworkModel validFrameworkModels;

  prime = platform.prime or null;
  gpu = if hasGpu && gpuOk then platform.gpu else null;
  enabled = apply && validSchema;
in
{
  assertions = [
    {
      assertion = validSchema;
      message = "hosts/installed/platform.json has schema ${builtins.toJSON (platform.schema or null)}; this tree reads schema 1.";
    }
    {
      assertion = cpuOk;
      message = "hosts/installed/platform.json has invalid cpu ${builtins.toJSON (platform.cpu or null)}; expected one of: ${lib.concatStringsSep ", " validCpus}.";
    }
    {
      assertion = gpuOk;
      message = "hosts/installed/platform.json has invalid gpu ${builtins.toJSON (platform.gpu or null)}; expected one of: ${lib.concatStringsSep ", " validGpus}.";
    }
    {
      assertion = igpuVendorOk;
      message = "hosts/installed/platform.json has invalid igpuVendor ${builtins.toJSON (platform.igpuVendor or null)}; expected null or one of: ${lib.concatStringsSep ", " validIgpuVendors}.";
    }
    {
      assertion = formFactorOk;
      message = "hosts/installed/platform.json has invalid formFactor ${builtins.toJSON (platform.formFactor or null)}; expected null or one of: ${lib.concatStringsSep ", " validFormFactors}.";
    }
    {
      assertion = frameworkModelOk;
      message = "hosts/installed/platform.json has invalid frameworkModel ${builtins.toJSON (platform.frameworkModel or null)}; expected null or one of: ${lib.concatStringsSep ", " validFrameworkModels}.";
    }
  ];

  custom.platform = mkIf enabled {
    cpu = mkIf (hasCpu && cpuOk) (p platform.cpu);
    gpu = mkIf (hasGpu && gpuOk) (p platform.gpu);
    hasDgpu = mkIf (platform ? hasDgpu && platform.hasDgpu != null) (p platform.hasDgpu);
    dgpuPciId = mkIf (platform ? dgpuPciId) (p platform.dgpuPciId);
    rocmGfxOverride = mkIf (platform ? rocmGfxOverride) (p platform.rocmGfxOverride);
    formFactor = mkIf (platform ? formFactor && formFactorOk) (p platform.formFactor);
    battery = mkIf (platform ? battery) (p platform.battery);
    touchpad = mkIf (platform ? touchpad) (p platform.touchpad);
    framework = mkIf (platform ? framework && platform.framework != null) (p platform.framework);
    frameworkModel = mkIf (platform ? frameworkModel && frameworkModelOk) (p platform.frameworkModel);

    nvidia = {
      igpuVendor = mkIf (platform ? igpuVendor && igpuVendorOk) (p platform.igpuVendor);
      intelBusId = mkIf (gpu == "nvidia-optimus" && prime != null && (prime.igpuBusId or null) != null) (p prime.igpuBusId);
      amdgpuBusId = mkIf (gpu == "amd-nvidia" && prime != null && (prime.igpuBusId or null) != null) (p prime.igpuBusId);
      nvidiaBusId = mkIf ((gpu == "nvidia-optimus" || gpu == "amd-nvidia") && prime != null && (prime.nvidiaBusId or null) != null) (p prime.nvidiaBusId);
    };
  };
}
