# syntax=docker/dockerfile:1.7
# PrusaSlicer commit image. Upstream's full build needs ~60 deps (wxWidgets, OCCT, CGAL, OpenVDB, ...)
# built by deps/ for hours, so mayhem/build.sh compiles only the GUI-free libraries the harnesses
# reach (slic3r-base/-domain subsets, slic3r-gcode-reader, libpgcode, slic3r-biz-parser, admesh,
# localesutils, semver) directly.
# Their few dependencies come from apt or, where apt lacks them, from the same pinned upstream
# releases deps/ uses (tl-expected, cpptrace, libassert), built once under /opt/toolchains/deps.
FROM ghcr.io/savantenvs/base:20261023

ARG COMMIT
ARG REPO_URL
ARG SOURCE_DATE_EPOCH
ARG SANITIZER_FLAGS
ARG COVERAGE_FLAGS=
ARG MAYHEM_JOBS=

USER root
RUN [ -n "$SOURCE_DATE_EPOCH" ] && repro-sources-list.sh || true ; \
    apt-get update && apt-get install -yq --no-install-recommends \
        cmake unzip libboost-dev libboost-filesystem-dev libspdlog-dev libfmt-dev \
        libtbb-dev libeigen3-dev catch2 \
 && rm -rf /var/lib/apt/lists/*

# Same versions + sha256 as upstream's deps/+expected, deps/+cpptrace, deps/+LibAssert, deps/+NanoSVG.
ARG EXPECTED_VER=1.1.0
ARG EXPECTED_SHA256=4b2a347cf5450e99f7624247f7d78f86f3adb5e6acd33ce307094e9507615b78
ARG CPPTRACE_VER=1.0.4
ARG CPPTRACE_SHA256=3fca735735cd74d646833f86112223f8aceb965055c8f96686a41d85948b50ba
ARG LIBASSERT_VER=2.2.1
ARG LIBASSERT_SHA256=a4728a2cc6d2672ba29443bbb871c2529a8a812f2d504c92a0b9b9cff1779117
# deps/+NanoSVG: the fltk fork at a pinned commit (header-only).
ARG NANOSVG_REV=abcd277ea45e9098bed752cf9c6875b533c0892f
ARG NANOSVG_SHA256=e859938fbaee4b351bd8a8b3d3c7a75b40c36885ce00b73faa1ce0b98aa0ad34
RUN set -eux; \
    fetch() { curl -fsSL -o /tmp/dep.zip "$1" && echo "$2  /tmp/dep.zip" | sha256sum -c - \
      && mkdir -p "$3/src" && unzip -q /tmp/dep.zip -d /tmp/depx && cp -a /tmp/depx/*/. "$3/src/" \
      && rm -rf /tmp/depx /tmp/dep.zip; }; \
    E=/opt/toolchains/deps/tl-expected-${EXPECTED_VER}; \
    fetch https://github.com/TartanLlama/expected/archive/refs/tags/v${EXPECTED_VER}.zip ${EXPECTED_SHA256} $E; \
    mkdir -p $E/include && cp -a $E/src/include/. $E/include/; \
    T=/opt/toolchains/deps/cpptrace-${CPPTRACE_VER}; \
    fetch https://github.com/jeremy-rifkin/cpptrace/archive/refs/tags/v${CPPTRACE_VER}.zip ${CPPTRACE_SHA256} $T; \
    cmake -S $T/src -B /tmp/b-cpptrace -DCMAKE_BUILD_TYPE=RelWithDebInfo -DBUILD_SHARED_LIBS=OFF \
      -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DCMAKE_C_FLAGS="-g -gdwarf-3" -DCMAKE_CXX_FLAGS="-g -gdwarf-3" \
      -DCPPTRACE_GET_SYMBOLS_WITH_LIBDL=ON -DCPPTRACE_UNWIND_WITH_UNWIND=ON -DCPPTRACE_DEMANGLE_WITH_CXXABI=ON \
      -DCMAKE_INSTALL_PREFIX=$T; \
    cmake --build /tmp/b-cpptrace -j"$(nproc)" && cmake --install /tmp/b-cpptrace; \
    A=/opt/toolchains/deps/libassert-${LIBASSERT_VER}; \
    fetch https://github.com/jeremy-rifkin/libassert/archive/refs/tags/v${LIBASSERT_VER}.zip ${LIBASSERT_SHA256} $A; \
    cmake -S $A/src -B /tmp/b-libassert -DCMAKE_BUILD_TYPE=RelWithDebInfo -DBUILD_SHARED_LIBS=OFF \
      -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DCMAKE_C_FLAGS="-g -gdwarf-3" -DCMAKE_CXX_FLAGS="-g -gdwarf-3" \
      -DLIBASSERT_USE_EXTERNAL_CPPTRACE=ON -DCMAKE_PREFIX_PATH=$T -DCMAKE_INSTALL_PREFIX=$A; \
    cmake --build /tmp/b-libassert -j"$(nproc)" && cmake --install /tmp/b-libassert; \
    N=/opt/toolchains/deps/nanosvg-abcd277; \
    fetch https://github.com/fltk/nanosvg/archive/${NANOSVG_REV}.zip ${NANOSVG_SHA256} $N; \
    mkdir -p $N/include/nanosvg && cp $N/src/src/nanosvg.h $N/src/src/nanosvgrast.h $N/include/nanosvg/; \
    rm -rf /tmp/b-*; find /opt/toolchains/deps -name '*.so*' -delete; chmod -R a+rX,go-w /opt/toolchains/deps

USER mayhem
WORKDIR /mayhem
COPY --chown=2000:2000 . /mayhem

RUN if [ -x /opt/mayhem/ccache/prefill ]; then /opt/mayhem/ccache/prefill bash mayhem/build.sh; \
    else bash mayhem/build.sh; fi
RUN if [ -f mayhem/test.sh ]; then bash mayhem/test.sh; else echo "no mayhem/test.sh"; fi

LABEL org.opencontainers.image.source="${REPO_URL}" \
      org.opencontainers.image.revision="${COMMIT}" \
      rlenv.tier="commit" \
      rlenv.source_date_epoch="${SOURCE_DATE_EPOCH}" \
      rlenv.user="mayhem"

USER mayhem
WORKDIR /mayhem
