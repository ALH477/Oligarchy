# Fixture: owner overrides in hosts/installed/local.nix take precedence over
# installer/platform.json without needing lib.mkForce.
{ ... }:
{
  custom.platform.nvidia.open = false;
  custom.platform.bootIntroResolution = "3840x2160";
}
