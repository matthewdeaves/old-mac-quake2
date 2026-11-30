# shellcheck shell=bash disable=SC2034
# SOURCED, NOT RUN. The pinned third-party inputs of the arm64 slice, one place
# for scripts/build-arm64.sh (builds them) and scripts/arm64-lease.sh (pre-fetches
# them, so a leased VM with no internet can still build). Bumping a version needs
# its sha256 too; the SDL2 hash equals matthewdeaves/SDL tag retro/arm64-base
# (upstream release-2.32.4).

SDL2_VER="${Q2_ARM64_SDL2_VER:-2.32.4}"
SDL2_SHA256="${Q2_ARM64_SDL2_SHA256:-f15b478253e1ff6dac62257ded225ff4e7d0c5230204ac3450f1144ee806f934}"
# The signed upstream tarball; libsdl.org serves the same file.
SDL2_URL="https://github.com/libsdl-org/SDL/releases/download/release-$SDL2_VER/SDL2-$SDL2_VER.tar.gz"

SDL12_URL="https://github.com/libsdl-org/sdl12-compat.git"
SDL12_TAG="${Q2_ARM64_SDL12_TAG:-release-1.2.76}"
# sha256 of GitHub's archive of that tag (the offline copy).
SDL12_SHA256="${Q2_ARM64_SDL12_SHA256:-e889ac9c7e8a6bdfc31972bf1f1254b84882cb52931608bada62e8febbf0270b}"
SDL12_ARCHIVE_URL="https://github.com/libsdl-org/sdl12-compat/archive/refs/tags/$SDL12_TAG.tar.gz"

# cmake, only used when the build Mac has none (a leased VM has Xcode but no cmake).
CMAKE_VER="${Q2_ARM64_CMAKE_VER:-3.31.6}"
CMAKE_SHA256="${Q2_ARM64_CMAKE_SHA256:-330b9514f5112e5ed4fb08b8b05803b776fd9b539a6ae12927d14dcc0ee2ba8d}"
CMAKE_URL="https://github.com/Kitware/CMake/releases/download/v$CMAKE_VER/cmake-$CMAKE_VER-macos-universal.tar.gz"
