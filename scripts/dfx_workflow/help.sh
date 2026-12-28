#!/usr/bin/env bash
set -euo pipefail
cat <<'EOF'
P4Fab DFX development workflow

  make help
  make build   DFX_P4=p4/main.p4 [DFX_PROGRAM=name] [DFX_THREADS=12]
  make deploy  DFX_PROGRAM=name DFX_TABLE_CONFIG=/absolute/script [DFX_DRY_RUN=1]
  make replace DFX_P4=... DFX_PROGRAM=... DFX_TABLE_CONFIG=... [DFX_DRY_RUN=1]
  make status  DFX_PROGRAM=name [DFX_DRY_RUN=1]
  make dfx-full-load [DFX_DRY_RUN=1]
  make dfx-restore   [DFX_DRY_RUN=1]

DFX_DRY_RUN defaults to 1.  Actual partial loading requires DFX_DRY_RUN=0.
DFX_TABLE_CONFIG is mandatory: an old program's table state is never reused.
All hardware-changing operations share /run/lock/p4fab-dfx-global.lock.
EOF
