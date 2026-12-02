#!/usr/bin/env bash
#
# mayhem/test.sh — RUN this repo's OWN functional test suite (already built by mayhem/build.sh).
# exit 0 = pass. EDIT per repo. PATCH-grade oracle: after an agent patches the source, the grader
# rebuilds (build.sh) then runs this. DELETE this file if the repo has no meaningful tests.
#
# IMPORTANT:
#  * Must assert BEHAVIOR/OUTPUT, not just exit status. The oracle has to check asserted values /
#    golden-output diffs / known-answer results — so a PATCH that "fixes" a bug by making the program
#    exit(0) (or any no-op) FAILS here. Running inputs and checking only "exit 0 / didn't crash" is
#    NOT a functional test (it's trivially reward-hackable) — use the project's real assertion suite.
#  * Do NOT build here — mayhem/build.sh already compiled the test suite (with the project's normal
#    flags). This script only RUNS the pre-built tests and reports counts. If the test runner is
#    missing, that's a build.sh bug — fail loudly rather than silently rebuilding.
#  * REQUIRED OUTPUT — a CTRF (https://ctrf.io) summary so Mayhem/the PATCH grader reads the counts:
#      - writes a CTRF JSON report to ${CTRF_REPORT:-$SRC/ctrf-report.json}, and
#      - prints a one-line `CTRF {...}` marker to stdout (same JSON, compact).
#    Only `results.summary` (with tests/passed/failed/pending/skipped/other) is required.
#    Use the emit_ctrf helper below; it computes tests = passed+failed+skipped and sets the exit
#    code (0 iff failed==0). Map your framework's output to passed/failed/skipped.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${MAYHEM_JOBS:=$(nproc)}"   # build parallelism; env-overridable, falls back to nproc (use -j"$MAYHEM_JOBS")
cd "$SRC"

# emit_ctrf <tool> <passed> <failed> [skipped] [pending] [other]
# Writes a CTRF report (file + stdout `CTRF {...}` marker) and returns non-zero iff failed>0.
emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

# Known-answer self-test built by mayhem/build.sh (normal flags): G-code reader/processor results
# (parsed values, producer detection, time estimate) and admesh STL import (facets, manifoldness,
# volume, shared vertices) on upstream's tests/data/test_stl box, and the OBJ reader on tests/data/pyramid.obj.
RUNNER="$SRC/mayhem/out/selftest"
if [ ! -x "$RUNNER" ]; then
  echo "test.sh: $RUNNER missing — run mayhem/build.sh first" >&2
  emit_ctrf "prusaslicer-selftest" 0 1 0
  exit 1
fi
out=$("$RUNNER" "$SRC/tests/data/test_stl/ASCII/20mmbox-LF.stl" "$SRC/tests/data/pyramid.obj" 2>&1); rc=$?
echo "$out"
passed=$(grep -c '^PASS ' <<<"$out" || true)
failed=$(grep -c '^FAIL ' <<<"$out" || true)
EXPECTED=12
# A runner that dies early or prints nothing has not proven the behavior: count what is missing as failed.
if [ "$rc" -ne 0 ] && [ "$failed" -eq 0 ]; then failed=1; fi
if [ $(( passed + failed )) -lt "$EXPECTED" ]; then failed=$(( EXPECTED - passed )); fi

# Upstream's own Catch2 suites, each run from its source dir like its CMake add_test():
# the macro language (src/slic3r-biz-parser/test) and the preset expression language
# (src/slic3r-shared/test/Slic3r/Biz/Expr). Each Catch2 test case counts as one test.
run_catch2() {  # run_catch2 <binary> <dir>
  local bin="$1" dir="$2" pout prc
  if [ ! -x "$bin" ]; then
    echo "test.sh: $bin missing — run mayhem/build.sh first" >&2
    failed=$(( failed + 1 )); return
  fi
  pout=$(cd "$dir" && "$bin" --rng-seed 1 2>&1); prc=$?
  echo "$pout" | tail -5
  local f0=$failed
  if [[ "$pout" =~ All\ tests\ passed\ \([0-9]+\ assertions?\ in\ ([0-9]+)\ test\ cases?\) ]]; then
    passed=$(( passed + BASH_REMATCH[1] ))
  elif [[ "$pout" =~ test\ cases:\ *([0-9]+)\ \|\ *([0-9]+)\ passed\ \|\ *([0-9]+)\ failed ]]; then
    passed=$(( passed + BASH_REMATCH[2] )); failed=$(( failed + BASH_REMATCH[3] ))
  else
    failed=$(( failed + 1 ))   # no summary: the runner died or was neutered
  fi
  if [ "$prc" -ne 0 ] && [ "$failed" -eq "$f0" ]; then failed=$(( failed + 1 )); fi
}
run_catch2 "$SRC/mayhem/out/slic3r-biz-parser-tests" "$SRC/src/slic3r-biz-parser"
run_catch2 "$SRC/mayhem/out/slic3r-expr-tests" "$SRC/src/slic3r-shared"
emit_ctrf "prusaslicer-selftest+catch2" "$passed" "$failed" 0
