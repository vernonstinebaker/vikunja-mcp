#!/bin/bash
# build-and-deploy.sh — build vikunja-mcp for macOS (native), aarch64 (Docker),
# and riscv64 (remote), then deploy binaries to remote hosts via scp.
#
# Environment variables (all optional):
#   DEPLOY_HOST     — ssh host to deploy riscv64 binary to  (default: orangepi)
#   DEPLOY_BIN_DIR  — bin directory on the remote host       (default: ~/bin)
#   LOCAL_BIN_DIR   — bin directory on the local machine     (default: ~/bin)
set -euo pipefail
cd "$(dirname "$0")"

DEPLOY_HOST=${DEPLOY_HOST:-orangepi}
DEPLOY_BIN_DIR=${DEPLOY_BIN_DIR:-~/bin}
LOCAL_BIN_DIR=${LOCAL_BIN_DIR:-~/bin}

echo "=== Building native ($(uname -m)) ==="
zig build -Doptimize=ReleaseSmall
rm -f "${LOCAL_BIN_DIR}/vikunja-mcp"
cp zig-out/bin/vikunja-mcp "${LOCAL_BIN_DIR}/vikunja-mcp"
echo "    Installed: ${LOCAL_BIN_DIR}/vikunja-mcp ($(du -h "${LOCAL_BIN_DIR}/vikunja-mcp" | cut -f1))"

echo ""
echo "=== Building aarch64-linux-musl (Docker) ==="
zig build -Dtarget=aarch64-linux-musl -Doptimize=ReleaseSmall
cp zig-out/bin/vikunja-mcp zig-out/bin/vikunja-mcp-aarch64

echo ""
echo "=== Building riscv64-linux-musl ==="
zig build -Dtarget=riscv64-linux-musl -Doptimize=ReleaseSmall
cp zig-out/bin/vikunja-mcp zig-out/bin/vikunja-mcp-riscv64

echo ""
echo "=== Deploying to ${DEPLOY_HOST}:${DEPLOY_BIN_DIR}/ ==="
ssh "${DEPLOY_HOST}" "rm -f ${DEPLOY_BIN_DIR}/vikunja-mcp"
scp zig-out/bin/vikunja-mcp-riscv64 "${DEPLOY_HOST}:${DEPLOY_BIN_DIR}/vikunja-mcp"
echo "    Deployed."

echo ""
echo "=== Restoring native build ==="
zig build -Doptimize=ReleaseSmall

echo ""
echo "=== Done ==="
ls -lh zig-out/bin/vikunja-mcp*
file zig-out/bin/vikunja-mcp*
