#!/usr/bin/env bash
# check-tool-versions.sh -- are the deployed tools the current ones? Run on the M5 AND on a cmmg login node.
#
# Read-only: prints one line per tool -- OK / STALE / MISSING / CHECK -- and changes nothing.
# Reference state = the repos on the M5 as of 2026-11-27 (designer 2026-11-27-1600-designer-inbox-and-tool-cards):
#   LEGO c4f5667 (2026-06-01; C source last changed 2026-03-24), dcreator 2.0.0 f212e49 (2026-04-11), LEGO-TOOLS ad8a3c2 (2026-10-07; lego-dislo added
#   2026-09-03), slurm-tools 4bb1ec7 (2026-10-12), canon slurm-notify.sh (SIGPIPE fix 2026-10-05), ovito-auto-viz 0.4.2,
#   disegreg 0.2.0, mu-scan 0.1.0, calphy 2.3.1 (cmmg), lmp_mcsites_v13_cmmg (cmmg).
# Compiled binaries carry no version stamp: they count as STALE when the installed file is older than the repo commit
# that changed them. Update the EXPECTED values below whenever a tool card's `version` changes.
#
# Usage:  bash check-tool-versions.sh            (machine detected from uname: Darwin = M5, Linux = cmmg)
# Author: <AUTHOR> (created with LLM-LAMMPS)   Date: 2026-11-27

set -uo pipefail          # no -e: a missing tool is a finding, not a crash (style/shell.md 3a)

OS=$(uname -s)
if [[ "$OS" == "Darwin" ]]; then MACHINE=M5; else MACHINE=cmmg; fi
echo "== check-tool-versions on $MACHINE ($(hostname -s)), $(date '+%F %T')"

md5of()   { if [[ "$OS" == "Darwin" ]]; then md5 -q "$1"; else md5sum "$1" | cut -d' ' -f1; fi; }
mdate()   { if [[ "$OS" == "Darwin" ]]; then stat -L -f %Sm -t %F "$1"; else date -r "$1" +%F; fi; }
line()    { printf '%-8s %-26s %s\n' "$1" "$2" "$3"; }

# --- compiled tools: installed file must be at least as new as the last repo change -----------------------------
check_bin() {   # name  min_date(YYYY-MM-DD)  note
  local p; p=$(command -v "$1" 2>/dev/null) || { line MISSING "$1" "not on PATH ($3)"; return; }
  local d; d=$(mdate "$p")
  if [[ "$d" < "$2" ]]; then line STALE "$1" "$p built $d, repo changed $2 -- rebuild + reinstall ($3)"
  else line OK "$1" "$p built $d (>= $2)"; fi
}
check_bin lego             2026-03-24 "LEGO repo: last change of src/+Makefile 6940529; c4f5667 (2026-06-01) touched only python/lego.py"
check_bin dcreator         2026-04-11 "dcreator 2.0.0"
for t in lego-cut lego-shift lego-analyze lego-change-box lego-pbc-wrap lego-make-box lego-nearest-atoms lego-remove-per-atom afc; do
  check_bin "$t" 2026-04-19 "LEGO-TOOLS"
done
check_bin lego-dislo       2026-09-03 "LEGO-TOOLS dislo/, make dislo"

# --- scripts: installed copy must be byte-identical to the repo ---------------------------------------------------
check_md5() {   # name  path-or-empty  expected_md5  note
  local p="$2"; [[ -n "$p" ]] || p=$(command -v "$1" 2>/dev/null) || true
  [[ -n "$p" && -r "$p" ]] || { line MISSING "$1" "not found ($4)"; return; }
  if [[ "$(md5of "$p")" == "$3" ]]; then line OK "$1" "$p identical to repo"
  else line STALE "$1" "$p differs from repo ($4)"; fi
}
if [[ "$MACHINE" == cmmg ]]; then
  check_md5 howfull "" a04c1e3810571f011261866d6ec5b356 "slurm-tools 4bb1ec7"
  check_md5 myruns  "" 4eba7851175a452667cf9783a7ad3085 "slurm-tools 4bb1ec7"
  check_md5 mywait  "" 505335a273bc09cef0b9862b630a92e5 "slurm-tools 4bb1ec7"
  check_md5 howlong "" 0db165fe388ec11c4a09e07fa9bee3a5 "slurm-tools 4bb1ec7 (howlong changed 2026-10-12)"
  check_md5 slurm-notify.sh "/cmmc/ptmp/$USER/BIN/slurm-notify.sh" 3be8648d81146e18b9e2a0490609d090 \
            "canon/templates/slurm-notify.sh, SIGPIPE fix 2026-10-05; deployed copy dates from 2026-08-26"
fi

# --- Python tools -------------------------------------------------------------------------------------------------
pyver() {       # label  expected  command...
  local label="$1" want="$2"; shift 2
  local got; got=$("$@" 2>/dev/null | head -1) || true
  if [[ -z "$got" ]]; then line MISSING "$label" "($*) gave nothing -- not installed here, or a different env"
  elif [[ "$got" == *"$want"* ]]; then line OK "$label" "$got"
  else line STALE "$label" "$got (want $want)"; fi
}
if [[ "$MACHINE" == M5 ]]; then
  pyver ovzm      0.4.2 python3 -c 'import ovzm; print(ovzm.__version__)'
  pyver disegreg  0.2.0 conda run -n disegreg disegreg version
  pyver mu-scan   0.1.0 conda run -n disegreg mu-scan --version   # mu-scan needs numpy+pandas: the disegreg env has both
else
  P=/cmmc/ptmp/$USER
  pyver disegreg  0.2.0 "$P/conda-envs/disegreg/bin/disegreg" version
  pyver ovzm      0.4.2 "$P/conda-envs/ovito_env/bin/python" -c 'import ovzm; print(ovzm.__version__)'
  pyver calphy    2.3.1 "$P/venvs/calphy-2.3.1/bin/python" -c 'import importlib.metadata as m; print(m.version("calphy"))'
  if [[ -x "/u/$USER/bin/lmp_mcsites_v13_cmmg" ]]; then line OK lmp_mcsites_v13_cmmg "/u/$USER/bin/lmp_mcsites_v13_cmmg present (CURRENT)"
  else line MISSING lmp_mcsites_v13_cmmg "not in /u/$USER/bin"; fi
fi
echo "== done. STALE/MISSING lines are what needs updating; send the whole output to Claude."
