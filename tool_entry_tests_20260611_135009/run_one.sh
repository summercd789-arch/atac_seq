#!/usr/bin/env bash
set -euo pipefail
name="$1"; shift
log="${TEST}/logs/${name}.log"
echo "[$(date '+%F %T')] RUN $name" | tee "$log"
set +e
timeout 1800 nextflow run "$@" -ansi-log false >>"$log" 2>&1
rc=$?
set -e
echo "[$(date '+%F %T')] EXIT $rc $name" | tee -a "$log"
exit $rc
