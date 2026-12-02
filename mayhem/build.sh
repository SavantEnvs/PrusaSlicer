#!/usr/bin/env bash
# mayhem/build.sh — PrusaSlicer fuzz targets + known-answer self-test.
#
# Upstream's CMake tree only configures with the full GUI dependency set (wxWidgets, OCCT, CGAL,
# OpenVDB, ... built by deps/ for hours; SLIC3R_GUI=OFF is a FATAL_ERROR), so this compiles the
# GUI-free libraries the harnesses reach straight from their upstream sources, with the same
# include layout and dependencies their CMakeLists declare:
#   bundled_deps/{localesutils,semver,admesh}, src/slic3r-base (subset), src/slic3r-gcode-reader,
#   src/libpgcode, src/slic3r-domain, src/slic3r-biz-parser, src/slic3r-shared Biz/Expr and
#   Biz/Format/objparser.cpp (the OBJ reader; needs only slic3r-base Log, boost.nowide, localesutils).
set -euo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
: "${SRC:=/mayhem}"
cd "$SRC"

DEPS=/opt/toolchains/deps
EXPECTED=$DEPS/tl-expected-1.1.0
CPPTRACE=$DEPS/cpptrace-1.0.4
NANOSVG=$DEPS/nanosvg-abcd277
LIBASSERT=$DEPS/libassert-2.2.1
OUT=$SRC/mayhem/out          # gitignored (mayhem/.gitignore)

SOURCES=(
  bundled_deps/localesutils/LocalesUtils.cpp
  bundled_deps/admesh/admesh/connect.cpp
  bundled_deps/admesh/admesh/normals.cpp
  bundled_deps/admesh/admesh/shared.cpp
  bundled_deps/admesh/admesh/stl_io.cpp
  bundled_deps/admesh/admesh/stlinit.cpp
  bundled_deps/admesh/admesh/util.cpp
  src/slic3r-base/src/Slic3r/Assert.cpp
  src/slic3r-base/src/Slic3r/Log.cpp
  src/slic3r-base/src/Slic3r/Utils.cpp
  src/slic3r-base/src/Slic3r/Time.cpp
  src/slic3r-base/src/Slic3r/Uuid.cpp
  src/slic3r-biz-parser/src/Slic3r/Biz/Parser/IO.cpp
  src/slic3r-biz-parser/src/Slic3r/Biz/Parser/PlaceholderParser.cpp
  src/slic3r-shared/src/Slic3r/Biz/Expr/Parser.cpp
  src/slic3r-shared/src/Slic3r/Biz/Expr/Eval.cpp
  src/slic3r-shared/src/Slic3r/Biz/Expr/Simplify.cpp
  src/slic3r-shared/src/Slic3r/Biz/Format/objparser.cpp
  src/slic3r-gcode-reader/src/Slic3r/Biz/GCodeReader/GCodeReader.cpp
  src/slic3r-gcode-reader/src/Slic3r/Biz/GCodeReader/Utils.cpp
)
for f in src/libpgcode/src/Slic3r/Biz/libpgcode/*.cpp; do SOURCES+=("$f"); done
while IFS= read -r f; do SOURCES+=("$f"); done < <(find src/slic3r-domain/src -name '*.cpp' | LC_ALL=C sort)
C_SOURCES=(bundled_deps/semver/semver.c)

INCLUDES=(
  -I"$OUT/gen/include"
  -Ibundled_deps -Ibundled_deps/localesutils -Ibundled_deps/fast_float -Ibundled_deps/semver
  -Ibundled_deps/admesh -Ibundled_deps/slic3r-domain-types/include
  -Isrc/slic3r-base/include -Isrc/slic3r-base/src
  -Isrc/slic3r-domain/include -Isrc/slic3r-domain/src
  -Isrc/slic3r-biz-parser/include -Isrc/slic3r-biz-parser/src
  -Isrc/slic3r-shared/include
  -Isrc/slic3r-gcode-reader/include -Isrc/slic3r-gcode-reader/src
  -Isrc/libpgcode/include -Isrc/libpgcode/src
  -I/usr/include/eigen3 -I"$EXPECTED/include" -I"$LIBASSERT/include" -I"$CPPTRACE/include" -I"$NANOSVG/include"
)
DEFS=(-DSPDLOG_FMT_EXTERNAL -DLIBASSERT_STATIC_DEFINE -DCPPTRACE_STATIC_DEFINE)
LIBS=("$LIBASSERT/lib/libassert.a" "$CPPTRACE/lib/libcpptrace.a" -lspdlog -lfmt -lboost_filesystem -ltbb -ltbbmalloc -ldl -lpthread)

# Version.hpp is configured by upstream's CMake from version.inc; regenerate it the same way.
gen_version() {
  mkdir -p "$OUT/gen/include/Slic3r"
  local v; v=$(sed -n 's/^set(SLIC3R_VERSION "\(.*\)")/\1/p' version.inc)
  sed -e "s|@SLIC3R_APP_NAME@|PrusaSlicer|" -e "s|@SLIC3R_APP_KEY@|PrusaSlicer|" \
      -e "s|@SLIC3R_VERSION@|$v|" -e "s|@SLIC3R_BUILD_ID@|PrusaSlicer-$v+UNKNOWN|" \
      src/slic3r-base/include/Slic3r/Version.hpp.in > "$OUT/gen/include/Slic3r/Version.hpp.tmp"
  cmp -s "$OUT/gen/include/Slic3r/Version.hpp.tmp" "$OUT/gen/include/Slic3r/Version.hpp" \
    || mv "$OUT/gen/include/Slic3r/Version.hpp.tmp" "$OUT/gen/include/Slic3r/Version.hpp"
  rm -f "$OUT/gen/include/Slic3r/Version.hpp.tmp"
}

# build_lib <dir> <cflags...>: compile every source into <dir>/libprusa.a (parallel, make-style
# up-to-date check on the source + flags so a re-run only recompiles edited files).
build_lib() {
  local dir=$1; shift
  local flags="$*"
  mkdir -p "$dir"
  local stamp="$dir/flags"
  if [ "$(cat "$stamp" 2>/dev/null)" != "$flags" ]; then rm -f "$dir"/*.o; echo "$flags" > "$stamp"; fi
  local objs=() jobs=0 s o
  for s in "${SOURCES[@]}" "${C_SOURCES[@]}"; do
    o="$dir/$(echo "$s" | tr '/' '_').o"; objs+=("$o")
    # Recompile when the source or any project header is newer than the object.
    if [ ! -f "$o" ] || [ "$s" -nt "$o" ] || [ -n "$(find bundled_deps src/slic3r-base src/slic3r-domain src/slic3r-gcode-reader src/libpgcode src/slic3r-biz-parser src/slic3r-shared/include/Slic3r/Biz/Expr src/slic3r-shared/src/Slic3r/Biz/Format/objparser.hpp -name '*.h*' -newer "$o" -print -quit)" ]; then
      case "$s" in
        *.c) $CC $flags -c "$s" -o "$o" "${INCLUDES[@]}" & ;;
        # slic3r-biz-parser's CMakeLists adds SLIC3R_VERSION="3.0.0" as a PRIVATE definition.
        src/slic3r-biz-parser/*) $CXX -std=c++20 $flags "${DEFS[@]}" -DSLIC3R_VERSION='"3.0.0"' -c "$s" -o "$o" "${INCLUDES[@]}" & ;;
        *)   $CXX -std=c++20 $flags "${DEFS[@]}" -c "$s" -o "$o" "${INCLUDES[@]}" & ;;
      esac
      jobs=$((jobs+1)); if [ "$jobs" -ge "$MAYHEM_JOBS" ]; then wait -n; jobs=$((jobs-1)); fi
    fi
  done
  wait
  for o in "${objs[@]}"; do [ -f "$o" ] || { echo "missing $o" >&2; exit 1; }; done
  rm -f "$dir/libprusa.a"; ar rcs "$dir/libprusa.a" "${objs[@]}"
}

gen_version

# 1) Sanitized + instrumented library build (the fuzzed code), DWARF 3.
FUZZ_CFLAGS="-O1 $SANITIZER_FLAGS -fsanitize=fuzzer-no-link $DEBUG_FLAGS"
build_lib "$OUT/fuzz" $FUZZ_CFLAGS

$CXX $SANITIZER_FLAGS $DEBUG_FLAGS -c mayhem/lsan_off.cc -o "$OUT/lsan_off.o"
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o "$OUT/standalone_main.o"

# 2) Harnesses: libFuzzer binary + standalone reproducer each.
for h in fuzz_gcode_processor fuzz_stl fuzz_placeholder_parser fuzz_expr fuzz_obj; do
  $CXX -std=c++20 $FUZZ_CFLAGS "${DEFS[@]}" "${INCLUDES[@]}" -Isrc/slic3r-shared/src -c "mayhem/harnesses/$h.cpp" -o "$OUT/$h.o"
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS $LIB_FUZZING_ENGINE "$OUT/$h.o" "$OUT/lsan_off.o" \
       "$OUT/fuzz/libprusa.a" "${LIBS[@]}" -o "$SRC/$h"
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS "$OUT/$h.o" "$OUT/standalone_main.o" "$OUT/lsan_off.o" \
       "$OUT/fuzz/libprusa.a" "${LIBS[@]}" -o "$SRC/$h-standalone"
done

# 3) Known-answer self-test (mayhem/test.sh runs it), project's normal flags (no sanitizers).
build_lib "$OUT/test" -O2 $COVERAGE_FLAGS
$CXX -std=c++20 -O2 $COVERAGE_FLAGS "${DEFS[@]}" "${INCLUDES[@]}" -Isrc/slic3r-shared/src mayhem/selftest/selftest.cpp \
     "$OUT/test/libprusa.a" "${LIBS[@]}" -o "$OUT/selftest"
# Upstream's own Catch2 suite for slic3r-biz-parser (src/slic3r-biz-parser/test), as its CMakeLists builds it.
PT_OBJS=()
for t in src/slic3r-biz-parser/test/Slic3r/Biz/Parser/*.cpp; do
  o="$OUT/test/t_$(basename "$t").o"; PT_OBJS+=("$o")
  if [ ! -f "$o" ] || [ "$t" -nt "$o" ] || [ "$OUT/test/libprusa.a" -nt "$o" ]; then
    $CXX -std=c++20 -O2 $COVERAGE_FLAGS "${DEFS[@]}" "${INCLUDES[@]}" -Isrc/slic3r-biz-parser/test \
         -c "$t" -o "$o" &
  fi
done
wait
for o in "${PT_OBJS[@]}"; do [ -f "$o" ] || { echo "missing $o" >&2; exit 1; }; done
$CXX $COVERAGE_FLAGS "${PT_OBJS[@]}" "$OUT/test/libprusa.a" /usr/lib/libCatch2Main.a /usr/lib/libCatch2.a \
     "${LIBS[@]}" -o "$OUT/slic3r-biz-parser-tests"
# Upstream's Catch2 tests for the preset expression language (src/slic3r-shared/test/Slic3r/Biz/Expr).
ET_OBJS=()
for t in src/slic3r-shared/test/Slic3r/Biz/Expr/*.cpp; do
  o="$OUT/test/e_$(basename "$t").o"; ET_OBJS+=("$o")
  if [ ! -f "$o" ] || [ "$t" -nt "$o" ] || [ "$OUT/test/libprusa.a" -nt "$o" ]; then
    $CXX -std=c++20 -O2 $COVERAGE_FLAGS "${DEFS[@]}" "${INCLUDES[@]}" -Isrc/slic3r-shared/test -c "$t" -o "$o" &
  fi
done
wait
for o in "${ET_OBJS[@]}"; do [ -f "$o" ] || { echo "missing $o" >&2; exit 1; }; done
$CXX $COVERAGE_FLAGS "${ET_OBJS[@]}" "$OUT/test/libprusa.a" /usr/lib/libCatch2Main.a /usr/lib/libCatch2.a \
     "${LIBS[@]}" -o "$OUT/slic3r-expr-tests"
echo "build.sh: OK"
