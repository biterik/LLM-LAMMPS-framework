# LLM-LAMMPS — Style guide for shell commands

Pilot consults before any shell command Write. Rules here are the
materialization of relevant entries in `../lessons.md` plus standing
conventions.

---

## 1. SSH / SCP / SSHFS — always explicit user (L21)

**Every** ssh, scp, rsync, sshfs command in this project includes the
username explicitly:

```bash
ssh <CLUSTER_USER>@<CLUSTER_HOST> "<remote command>"
scp <CLUSTER_USER>@<CLUSTER_HOST>:<remote path> <local path>
sshfs <CLUSTER_USER>@<CLUSTER_HOST>:/cmmc/ptmp/<CLUSTER_USER> ~/cluster-mounts/cmmg
```

Never the bare-host form (`ssh <CLUSTER_HOST>…`). The user's local SSH config may
resolve it, but every other context (this session, a different agent, a
different machine, a script copy-pasted into a notebook for sharing)
does not have that config. Explicit-user is portable.

For ssh that runs a long-lived command (mount, tunneling), include
`-o ServerAliveInterval=30 -o ServerAliveCountMax=3` to detect dead
connections promptly.

## 2. Compression — zstd default; `-19` for mile-pebble curation (L17)

`zstd` over `gzip` for everything in this project. Faster compress,
smaller ratio, much faster decompress, on the file types we care about
(LAMMPS `.data`, `.dump`, `.log`).

Defaults:

```bash
# In-flight / scratch — fast
zstd <file>             # level 3 default

# Mile-pebble curation (cluster → Mac archival) — max ratio
zstd -19 -c <file> > <file>.zst

# Streaming compress over ssh (for mile-pebble pulls)
ssh <CLUSTER_USER>@<CLUSTER_HOST> "zstd -19 -c <remote-path>" > <local-path>.zst
```

Decompress: `zstd -d <file>.zst` (or `unzstd <file>.zst`).

`.zst` extension always. Do not double-suffix (`.data.zst`, not
`.data.zst.zstd`).

## 3. Bash strictness — every submit script

Every submit script (and any non-trivial standalone shell script in
this project) starts with:

```bash
#!/bin/bash
set -euo pipefail
```

For submit scripts specifically (`learnings.md` Submit-script discipline):

```bash
module purge
module load <lammps/version>
cd "$SLURM_SUBMIT_DIR"

# Existence check for every referenced file
for f in <input.in> <potential files...> <data files...>; do
  [[ -r "$f" ]] || { echo "Missing: $f" >&2; exit 1; }
done

LMP_BIN="${LMP_BIN:-lmp}"

# Notification helper -- pre-flighted like any other input (see 6)
export LMPS_NOTIFY_EMAIL="<NOTIFY_EMAIL>"
NOTIFY_LIB="${LMPS_NOTIFY_LIB:-/cmmc/ptmp/<CLUSTER_USER>/BIN/slurm-notify.sh}"
[[ -r "$NOTIFY_LIB" ]] || { echo "Missing notify helper: $NOTIFY_LIB" >&2; exit 1; }
# shellcheck source=/dev/null
source "$NOTIFY_LIB"
lmps_notify_context PROJECT <project-id>
lmps_notify_context THREAD  <thread-dir>
lmps_notify_arm

srun "$LMP_BIN" -in <input.in> -screen none
```

`--job-name` is descriptive (matches the run-dir slug, no
`job1`/`test`). `--reservation=the user` only when the user says "urgent".

### 3a. `pipefail` traps: an early-closing reader or an empty match kills the script silently

Under `set -euo pipefail` a pipeline fails if ANY member fails, and `set -e` then ends the script - with no message,
because nothing went wrong in the command you are looking at. Two forms have cost jobs (2026-10-05):

- **`... | head -N` (or `grep -q`, `awk '...;exit'`) after a producer that writes more than N lines**: the reader
  exits, the producer dies of SIGPIPE, the job ends with exit code 141. Nondeterministic (depends on output size), so
  it passes tests and fails in production. Use a reader that consumes all input (`sed -n '1p'`, `awk 'NR==1'`), or
  append `|| true` and test the captured value.
- **`grep` that may legitimately find nothing**: exit 1 ends the script. Append `|| true` and check the result
  with its own error message.
- The main computation runs as `rc=0; cmd || rc=$?; echo "exit code $rc"` so the `.out` always says how it ended.

### 3b. Execute before hand-over: the local preflight (added 2026-10-12)

A submit script and the LAMMPS inputs it drives are handed to the user only after they have **executed once outside the
cluster**: `canon/templates/preflight-local.sh --script <submit.slurm> --cluster-dir <its cluster directory> [...]`.
The harness mirrors the cluster tree under a local sandbox (every `/cmmc/ptmp/<CLUSTER_USER>/...` path rewritten),
stubs `srun`/`sbatch`/`module`/`scontrol`, sets the `SLURM_*` variables from the `#SBATCH` header and runs the script
under `bash -x` with the real LAMMPS (`pip install lammps` gives the same 22 Jul 2025 version as `lammps/250722` on cmmg,
with MANYBODY, MEAM, MC, VORONOI; no ML-PACE -> `--substitute-pace` runs the same logic with an EAM block). Large
inputs the script expects (relaxed cells) are supplied with `--standin`. Its verdict is exit 0 + the DONE marker.

Why: pattern lints (lint-lammps-input.sh, `bash -n`) cannot see execution-order errors. Between 2026-10-07 and
2026-10-12 FOUR probe rounds on two projects were lost to exactly such errors, each costing the user an rsync, a submit and a
paste: `reset_timestep` with a time-dependent fix defined; `$(v_x)` whose formula read `f_ID` after `unfix ID`; `max()`
inside an equal-style variable; a relative path used after `cd "$RUN_DIR"`. The local run finds all four in seconds to
minutes. The cluster probe keeps its job (environment, MPI decomposition, performance, the mail transport) -- it is no
longer the first execution of the script.

What the preflight does not cover, so the cluster probe still must: `processors` grids (commented out locally), the
pace pair style when substituted, walltime calibration, the notification mail (the helper falls back to a file locally).

## 4. Rules from lessons.md

- **L11** — `module purge` before any `module load` (deterministic env).
- **L16** — `set -euo pipefail` + file-existence pre-flight in every submit script.
- **L17** — zstd default; `-19` for mile-pebble curation (§2).
- **L21** — always explicit SSH user (§1).
- **L52 / L53** — RNG guard and PREFLIGHT_ONLY dry run (§7e, §7f).

(No remaining placeholder slots — L11 and L16 reconstructed from
transcript on 2026-05-30, see lessons.md numbering notes.)

## 5. Standing conventions (not lessons)

### Path quoting

Quote variables in paths: `cd "$SLURM_SUBMIT_DIR"`, not `cd
$SLURM_SUBMIT_DIR`. Spaces in user-folder paths (e.g.,
`~/Library/Application Support/…`) break unquoted expansion.

### Heredoc for multi-line remote commands

```bash
ssh <CLUSTER_USER>@<CLUSTER_HOST> bash <<'EOF'
  cd /cmmc/ptmp/<CLUSTER_USER>/Ni-A0-CIJ-EAM-MEAM
  ls -la
EOF
```

Single-quoted `'EOF'` prevents local shell from expanding `$variables`
before sending.

### No bare `rm -rf` on cluster paths

Cluster cleanup is a separate, explicit operation. Pilot proposes; the user
runs. Never embedded inside a chained `&&` sequence.

## 6. Job notification e-mail -- Slurm's mail is a backstop, not the message

**Slurm's `--mail-type` mail has a subject line and an EMPTY BODY, and the
subject is boilerplate-first.** What arrives is

```
Slurm Job_id=22730593 Name=NiH-CYC2-RATEB-EAM Ended, Run time 03:41:12, COMPLETED, ExitCode 0
```

so a phone or a narrow mail list shows `Slurm Job_id=2273...` and nothing
else: the job name is off the right edge, the status never appears, and the
submission directory -- the only thing that makes the mail actionable -- is
not in the message at all. Slurm offers no way to add a body. Therefore:

**Every submit script sends its own notification.** Source
`slurm-notify.sh` (canonical copy `canon/templates/slurm-notify.sh`,
deployed per cluster at the `notify.helper` path in `canon/clusters.yaml`)
and call `lmps_notify_arm` after the pre-flight checks, before the `srun`.
It sends STARTED at arm time and exactly one of COMPLETED / FAILED
(with the exit code) / TIMEOUT-OR-CANCELLED (on Slurm's SIGTERM) at the end.

- **Subject**: `[LMPS] <STATUS> <job name> <job id>`. Status is
  front-loaded so it survives truncation at any width; `[LMPS]` is there so
  the mail is filterable.
- **Body**: full job name, **absolute** `SLURM_SUBMIT_DIR` (L-absolute-paths
  applies to mail exactly as it applies to hand-overs), working directory,
  status + exit code, cluster/partition/ranks/node, start + end + wall,
  the stdout and stderr paths, and the last 15 lines of each. Add whatever
  else identifies the run with `lmps_notify_context KEY VALUE` -- at minimum
  PROJECT and THREAD.
- **The helper is pre-flighted, not defaulted away.** A missing helper
  aborts the submit script before the run, in the same existence-check loop
  as the `.in` and the potential. Never `source ... || true`: a
  notification that silently stops arriving is the exact failure class
  (`learnings.md`, "a stale write-listing looks like a successful no-op").
- **Slurm's own mail stays armed as a backstop**, `--mail-type=FAIL,TIME_LIMIT`
  only. BEGIN and END are off -- the helper covers those with a real body.
  FAIL and TIME_LIMIT stay because they are the cases where the helper cannot
  run: node failure, OOM-kill, SIGKILL. A doubled FAIL mail is intended.
- **If no MTA answers on the compute node**, the helper writes the message
  to `NOTIFY-<jobid>.txt` in the submission directory and prints a
  `NOTIFY FALLBACK:` line to stdout. That is a degraded state to fix, not a
  normal one; the per-cluster `notify.mta_on_compute_nodes` field in
  `clusters.yaml` records whether it has been verified. **Verify it once
  per cluster with `canon/templates/slurm-notify.probe.slurm`** -- one
  core-minute, and it is not optional: "the job exited 0" says nothing
  about whether a mail left the node.
- **Probe a mailer BOTH ways -- on PATH and at its absolute path.** On cmmg
  compute nodes (verified 2026-08-26, job 22731708) `command -v sendmail`
  finds nothing while `/usr/sbin/sendmail` is executable. Testing only the
  first silently degrades to `mail` and loses the MIME header; testing only
  the second breaks on a cluster that ships sendmail on PATH. `slurm-notify.sh`
  tests `command -v` first, then `-x /usr/sbin/sendmail`.
- **Slurm's cluster name need not be ours.** The body prints
  `SLURM_CLUSTER_NAME`, which on cmmg is `cmmc`; a mail therefore reads
  `cmmc / s.cmmg`. Expected, not a bug -- but the same class as L42: our
  key for a machine is not the machine's name for itself.

## 7. Submit-script and renderer guards (2026-10/11 campaign; Merged 2026-11-02 (designer 2026-11-02-1453-designer-inbox-merge))

### 7a. After a `cd`, every path is absolute
Every path a submit script uses after `cd "$RUN_DIR"` is anchored at
`"$SLURM_SUBMIT_DIR"` or copied into the run dir before the `cd`; a pre-flight
`[[ -r file ]]` on a relative path proves nothing once the script changes
directory (Cu-AT-DISLOCS 04 probes 22960372-75, four jobs dead in 1 s).
Lint candidate: in a script containing `cd "`, a later relative path passed to
python / srun / `-in` = FAIL.

### 7b. Resumable scripts lock their run dir; hand-offs say "paste ONCE"
A submit script that continues from a restart in a shared run dir takes an
exclusive lock right after `mkdir -p "$RUN_DIR"`:
```bash
exec 9>"$RUN_DIR/.run.lock"; flock -n 9 || { echo "another job already owns $RUN_DIR" >&2; exit 3; }
```
A duplicate then dies in 1 s instead of writing the same restart / stream /
dumps concurrently (Nb-Au 05, 2026-10-13: two submit loops pasted twice).
Every hand-off with a submit loop says "paste ONCE" and gives the `squeue`
line with the expected job count. Lint: `canon/templates/lint-submit-lock.sh
<submit.slurm|renderer.py>` (restart + `cd "$..."` without `flock` = FAIL;
implemented 2026-11-27). Run it on every renderer before it renders, not only on
its output.

**The hand-off guards against double submission itself** (added 2026-11-27,
designer 2026-11-27-1600-designer-inbox-and-tool-cards, from inbox 2026-11-21):
the lock only stops the duplicate once it starts; the queued duplicate still
costs a slot and a confusing `.out`. Every sbatch line for a resumable or seeded
run in a hand-off is wrapped with an exact-name check (7c):
```bash
squeue -h -u $USER -n <job-name> -o %i | grep -q . && echo "<job-name> already queued/running -- not submitted" || sbatch <script>
```
Where it bit: Cu-AT-DISLOCS 07 Lee-Shim -0.05 kT, 2026-11-21 -- the user ran the
hand-off block on his own, then again on the session's request 25 min later;
render-thread07.py predates 7b, so the queued copy would have run concurrently
in the same run dir. Caught only because the user pasted `squeue`.
Renderers still failing the lint on 2026-11-27 (a pilot-side to-do for their
projects, NOT yet patched): Cu-AT-DISLOCS 04 render-thread04.py and 07
render-thread07.py, Nb-Au 05 render-thread05.py, TURLO-REDO 50
render-thread50.py.

### 7c. "Already submitted" checks: exact names, one pattern per test
- Never `ls "$name"*.out`: it matches the probe's own `"$name".probe.out`
  (TURLO-REDO, 2026-10-29: all 18 productions skipped). Use
  `compgen -G "$name.out" || compgen -G "$name-[0-9]*.out"` plus an exact
  `squeue --me -h -o %j | grep -qx "$name"`.
- Never use multi-operand `ls a b` as an existence test (non-zero if ANY
  operand is missing).
- Probe helpers refuse to submit a probe when the production `.out` already
  exists (TURLO-REDO, 2026-10-17: 18 redundant probe tasks would have
  rewritten finished structures).

### 7d. Renderers refuse non-finite parameters -- probes included
Every renderer asserts that every number it writes into an input or script is
finite and skips (or stops on) a row that is not (Cu-AT-DISLOCS 07,
2026-10-29: a `nan` lattice parameter from an unharvested row killed the ACE
probe 22994186 in cell preparation).

### 7e. RNG-BUG GUARD in every MC submit script (L52)
Any submit script whose input contains a non-comment `fix ... atom/swap` or
`fix ... gcmc` line runs only with a per-rank-seeded binary:
```bash
module purge; module load gcc/13 impi/2021.16; export OMP_NUM_THREADS=1
LMP_BIN="${LMP_BIN:-/u/$USER/bin/lmp_mcsites_v13_cmmg}"
if grep -qE '^[^#]*(atom/swap|fix +[^ ]+ +[^ ]+ +gcmc)' "$CHUNK_IN"; then
  case "$(basename "$LMP_BIN")" in
    lmp_mcsites_v13_cmmg|lmp_cmmg_22Jul2025u3_atomswap-rankseed) echo "RNG guard OK: $LMP_BIN" ;;
    *) echo "RNG-BUG GUARD: $CHUNK_IN uses atom/swap or gcmc but LMP_BIN=$LMP_BIN is not a per-rank-seeded build" >&2; exit 1 ;;
  esac
fi
grep -q '^variable *SEED equal' "$CHUNK_IN" || { echo "RNG-BUG GUARD: no per-chunk SEED line" >&2; exit 1; }   # chunked runs only
```
The module `lmp`, `*_v12_*` and `*fork24da74*` are refused. Lint candidate
(lint-submit): an MC input run with any other binary = FAIL.

### 7f. `PREFLIGHT_ONLY=1` dry run of every production script (L53)
Every submit template honours `PREFLIGHT_ONLY=1`: run all input / file /
guard / continuation checks, print `PREFLIGHT OK <script>`, exit 0 before
`mkdir`/`srun`. A production hand-off first runs it for ALL scripts on the
login node (seconds, no queue):
```bash
for s in /abs/path/submit-*.slurm; do PREFLIGHT_ONLY=1 bash "$s" || echo "PREFLIGHT FAIL $s"; done
```
and ends with a check within ~10 min of the expected start (`sacct` State +
the `.err`). When an invalidation retires run dirs, grep every renderer for
paths into them the same day.
