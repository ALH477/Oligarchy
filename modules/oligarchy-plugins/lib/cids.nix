{ lib }:

let
  # 2^30 IDs, offset past the reserved 0/1/2. Staying well below 2^32 keeps
  # every value clear of VMADDR_CID_ANY.
  cidSpace = 1073741824;

  derive = name:
    3 + lib.mod
      (lib.fromHexString (builtins.substring 0 8 (builtins.hashString "sha256" name)))
      cidSpace;

  cidOf = plugins: name:
    let
      plugin = plugins.${name};
    in
    if (plugin.vsockCid or null) == null then derive name else plugin.vsockCid;

  cidsOf = plugins: lib.mapAttrs (name: _: cidOf plugins name) plugins;

  duplicateCids = plugins:
    let
      cids = lib.attrValues (cidsOf plugins);
    in
    lib.unique (lib.filter
      (cid: lib.length (lib.filter (other: other == cid) cids) > 1)
      cids);
in
{
  inherit cidSpace derive cidOf cidsOf duplicateCids;
}
