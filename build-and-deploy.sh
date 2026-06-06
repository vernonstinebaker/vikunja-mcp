#!/bin/bash
# build-and-deploy.sh — Build vikunja-mcp for all supported platforms and deploy
# to the three main targets in this environment:
#
#   - vdsmini / localhost (macOS arm64)   → local ~/bin
#   - radxa                               → aarch64-linux-musl to radxa:~/bin
#   - orangepi                            → riscv64-linux-musl  to orangepi:~/bin
#
# No single host is favored by default. All three are deployed unless you
# override with DEPLOY_TARGETS.
#
# Environment variables (all optional):
#   DEPLOY_TARGETS   Comma-separated list of targets (default: vdsmini,radxa,orangepi)
#   LOCAL_BIN_DIR    Where to install the native macOS binary (default: ~/bin)
#   DEPLOY_BIN_DIR   Base directory on remote hosts (default: ~/bin)
#                    Use absolute paths for remotes to avoid ~ expansion issues.
#
# Examples:
#   # Deploy everywhere (default)
#   bash build-and-deploy.sh
#
#   # Only the two remotes (skip local)
#   DEPLOY_TARGETS=radxa,orangepi bash build-and-deploy.sh
#
#   # Custom remote bin dir
#   DEPLOY_BIN_DIR=/home/vds/bin bash build-and-deploy.sh
set -euo pipefail
cd "$(dirname "$0")"

LOCAL_BIN_DIR=${LOCAL_BIN_DIR:-/Users/vds/bin}
# Default to /home/vds/bin for remotes since most Linux hosts use that.
# Override with DEPLOY_BIN_DIR=/some/path if needed.
DEPLOY_BIN_DIR=${DEPLOY_BIN_DIR:-/home/vds/bin}
DEPLOY_TARGETS=${DEPLOY_TARGETS:-vdsmini,radxa,orangepi}

echo "=== Building native ($(uname -m)) ==="
zig build -Doptimize=ReleaseSmall
rm -f "${LOCAL_BIN_DIR}/vikunja-mcp"
cp zig-out/bin/vikunja-mcp "${LOCAL_BIN_DIR}/vikunja-mcp"
echo "    Installed locally: ${LOCAL_BIN_DIR}/vikunja-mcp ($(du -h "${LOCAL_BIN_DIR}/vikunja-mcp" | cut -f1))"

echo ""
echo "=== Building aarch64-linux-musl ==="
zig build -Dtarget=aarch64-linux-musl -Doptimize=ReleaseSmall
cp zig-out/bin/vikunja-mcp zig-out/bin/vikunja-mcp-aarch64

echo ""
echo "=== Building riscv64-linux-musl ==="
zig build -Dtarget=riscv64-linux-musl -Doptimize=ReleaseSmall
cp zig-out/bin/vikunja-mcp zig-out/bin/vikunja-mcp-riscv64

echo ""
echo "=== Deploying to targets: $DEPLOY_TARGETS ==="

IFS=',' read -ra TARGETS <<< "$DEPLOY_TARGETS"
for raw_target in "${TARGETS[@]}"; do
  target=$(echo "$raw_target" | xargs)   # trim whitespace
  case "$target" in
    vdsmini|localhost|$(hostname -s 2>/dev/null || hostname))
      echo "  [local] vdsmini — native binary already installed above"
      ;;
    radxa)
      echo "  Deploying aarch64 to radxa:${DEPLOY_BIN_DIR}/"
      ssh radxa "mkdir -p '${DEPLOY_BIN_DIR}'"
      scp zig-out/bin/vikunja-mcp-aarch64 "radxa:${DEPLOY_BIN_DIR}/vikunja-mcp"
      echo "    Deployed to radxa"
      ;;
    orangepi)
      echo "  Deploying riscv64 to orangepi:${DEPLOY_BIN_DIR}/"
      ssh orangepi "rm -f '${DEPLOY_BIN_DIR}/vikunja-mcp'"
      scp zig-out/bin/vikunja-mcp-riscv64 "orangepi:${DEPLOY_BIN_DIR}/vikunja-mcp"
      echo "    Deployed to orangepi"
      ;;
    *)
      echo "  Unknown target '$target' — skipping" >&2
      ;;
  esac
done

echo ""
echo "=== Restoring native build (for local development) ==="
zig build -Doptimize=ReleaseSmall

echo ""
echo "=== Done ==="
ls -lh zig-out/bin/vikunja-mcp*
file zig-out/bin/vikunja-mcp*
