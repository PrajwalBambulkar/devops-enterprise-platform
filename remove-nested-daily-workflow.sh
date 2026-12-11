#!/usr/bin/env bash
set -Eeuo pipefail
# GitHub only discovers workflows under repository-root .github/workflows.
# Remove the stale nested copy so it cannot be mistaken for the active workflow.
rm -f enterprise-infrastructure/.github/workflows/postgres-daily-backup.yml
