# SPDX-FileCopyrightText: 2025-2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause
#
# Oligarchy Docker image builder: Nix in a linux/amd64 container, a preflight
# check and a local web wizard on port 8787. See README.md.
#
# The base image tag is pinned together with its manifest digest, so the same
# Dockerfile always starts from the same bytes.
FROM nixos/nix:2.24.10@sha256:a09d508c2e46d3a4c7205ff3fa0d506d626a5a966c31e879df7efe737e22f003

# sandbox and syscall filtering need privileges Docker Desktop does not give
# ordinary containers; builds substitute from cache.nixos.org where possible.
RUN mkdir -p /etc/nix && printf '%s\n' \
      'experimental-features = nix-command flakes' \
      'sandbox = false' \
      'filter-syscalls = false' \
      'max-jobs = auto' \
      'trusted-users = root' \
      'cores = 0' \
      >> /etc/nix/nix.conf

RUN nix-env -iA nixpkgs.python3 nixpkgs.jq nixpkgs.git nixpkgs.bash \
      nixpkgs.coreutils nixpkgs.gnutar nixpkgs.gzip nixpkgs.cacert \
 && nix-collect-garbage >/dev/null

ENV SSL_CERT_FILE=/root/.nix-profile/etc/ssl/certs/ca-bundle.crt \
    NIX_SSL_CERT_FILE=/root/.nix-profile/etc/ssl/certs/ca-bundle.crt \
    OLIGARCHY_REPO=/repo \
    OLIGARCHY_OUT=/out \
    OLIGARCHY_CONFIG=/config \
    OLIGARCHY_WORK=/var/lib/oligarchy-builder \
    PYTHONUNBUFFERED=1

COPY builder.py server.py ui.html preflight.sh entrypoint.sh /opt/oligarchy-builder/
RUN chmod 0755 /opt/oligarchy-builder/*.sh /opt/oligarchy-builder/*.py \
 && mkdir -p /out /config /repo /var/lib/oligarchy-builder

WORKDIR /opt/oligarchy-builder
EXPOSE 8787
ENTRYPOINT ["/opt/oligarchy-builder/entrypoint.sh"]
CMD ["serve"]
