#!/bin/bash
# build-and-deploy.sh — build vikunja-mcp for macOS (native) and OrangePi (riscv64),
# then deploy binaries to ~/bin/ and orangepi:~/bin/.
set -euo pipefail
cd "$(dirname "$0")"

echo "=== Building native ($(uname -m)) ==="
zig build -Doptimize=ReleaseSmall
rm -f ~/bin/vikunja-mcp
cp zig-out/bin/vikunja-mcp ~/bin/vikunja-mcp
echo "    Installed: ~/bin/vikunja-mcp ($(du -h ~/bin/vikunja-mcp | cut -f1))"

echo ""
echo "=== Building riscv64-linux-musl ==="
zig build -Dtarget=riscv64-linux-musl -Doptimize=ReleaseSmall
cp zig-out/bin/vikunja-mcp zig-out/bin/vikunja-mcp-riscv64

echo ""
echo "=== Deploying to orangepi:~/bin/ ==="
ssh orangepi "rm -f ~/bin/vikunja-mcp"
scp zig-out/bin/vikunja-mcp-riscv64 orangepi:~/bin/vikunja-mcp
echo "    Deployed."

echo ""
echo "=== Restoring native build ==="
zig build -Doptimize=ReleaseSmall

echo ""
echo "=== Done ==="
ls -lh zig-out/bin/vikunja-mcp*
file zig-out/bin/vikunja-mcp*
