#!/usr/bin/env bash
# lint-submit-lock.sh -- a resumable submit script must lock its run dir (canon/style/shell.md 7b).
#
# A submit script that continues from a restart in a run dir shared by
# resubmission must take an exclusive lock right after `mkdir -p "$RUN_DIR"`:
#     exec 9>"$RUN_DIR/.run.lock"; flock -n 9 || { echo "another job already owns $RUN_DIR" >&2; exit 3; }
# Without it a second copy (hand-off pasted twice, the user's own resubmission)
# runs concurrently in the same dir and writes the same restart / stream /
# dumps (Nb-Au 05 2026-10-13; Cu-AT-DISLOCS 07 Lee-Shim -0.05 kT 2026-11-21).
#
# Rule checked: the script mentions a restart (`RESTART=`, `read_restart`,
# `.restart`, `.lmprst`) AND changes into a run dir (`cd "$...`) -> it must
# contain `flock`. Probe scripts (*.probe.*) are skipped: they run in their own
# throw-away dir.
#
# Usage:  canon/templates/lint-submit-lock.sh <submit.slurm|renderer.py> [...]
#         Works on rendered submit scripts AND on renderers (Python files that
#         embed the script text), so an old renderer is caught before it
#         renders.
# Exit:   0 = clean, 1 = at least one finding (stderr).
#
# Written 2026-11-27 (designer 2026-11-27-1600-designer-inbox-and-tool-cards)
# from inbox 2026-11-21 "thread renderers that predate shell.md 7b have no
# run-dir lock". Audit of that day: render-thread04.py (Cu-AT-DISLOCS),
# render-thread05.py (Nb-Au), render-thread50.py (TURLO-REDO),
# render-thread07.py (Cu-AT-DISLOCS) fail.

set -uo pipefail
rc=0
for f in "$@"; do
  [[ -r "$f" ]] || { echo "lint-submit-lock: cannot read $f" >&2; rc=1; continue; }
  case "$f" in *.probe.*) continue ;; esac
  restart=0; cdrun=0; lock=0
  grep -qE 'RESTART=|read_restart|\.restart\b|\.lmprst' "$f" && restart=1
  grep -qE '(^|[;&|[:space:]])cd[[:space:]]+"?\$' "$f" && cdrun=1
  grep -q 'flock' "$f" && lock=1
  if (( restart && cdrun && !lock )); then
    echo "lint-submit-lock: $f: resumable (restart + cd into run dir) but no flock on the run dir -- add the shell.md 7b lock" >&2
    rc=1
  fi
done
exit $rc
