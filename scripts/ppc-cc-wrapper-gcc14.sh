#!/bin/sh
# ppc-cc-wrapper-gcc14.sh - CC shim for building the PPC client with the GCC14
# PPC cross-toolchain in $HOME/gcc14-ppc, which has no Objective-C frontend.
# build.sh points CC here: everything goes to the plain compiler unchanged except
# SDLMain.m (the one .m file), which gets the ObjC-capable $HOME/gcc14-ppc-objc
# (built with --enable-languages=c,objc; see old-mac-build-host docs). The three
# PPC slices share the 10.3.9 SDK, so it is hardcoded. Why each file is -O0:
# BUGFIXES.md, "GCC14 -mcpu=970 -O2/-O3 register-allocation bug".

REGULAR_CC="$HOME/gcc14-ppc/bin/powerpc-apple-darwin8-gcc"
OBJC_CC="$HOME/gcc14-ppc-objc/bin/powerpc-apple-darwin8-gcc"
OBJC_GCCBASE="$HOME/gcc14-ppc-objc/lib/gcc/powerpc-apple-darwin8/14.2.0"
SDK="$HOME/SDKs/MacOSX10.3.9.sdk"
PTRDIFF_HDR="$HOME/ptrdiff-compat-full.h"

case " $* " in
  *common/cvar.c*)
    # -O0: GCC14 -mcpu=970 drops the r4 reload before Cvar_Set (NULL value, crash in strcmp).
    exec "$REGULAR_CC" "$@" -O0
    ;;
  *clientserver.c*)
    # -O0: GCC14 -mcpu=970 hoists `li r3,0` above the Con_Print(msg) call (NULL msg).
    exec "$REGULAR_CC" "$@" -O0
    ;;
  *files/pcx.c*)
    # -O0: GCC14 -mcpu=970 drops the filename reload before FS_LoadFile (NULL filename).
    exec "$REGULAR_CC" "$@" -O0
    ;;
  *filesystem.c*)
    # -O0: GCC14 -mcpu=970 clobbers a register across FS_InitFilesystem (strchr on 0x1).
    exec "$REGULAR_CC" "$@" -O0
    ;;
  *SDLMain.m*)
    # ObjC compiler, -fnext-runtime (Apple ABI), -nostdinc with explicit -isystem/-iframework
    # (the SDK shadow the C path routes around), -O0 last so it wins (-mcpu=970 reuses r27 as zero: SIGBUS in main).
    exec "$OBJC_CC" -fnext-runtime -nostdinc \
      -isystem "$OBJC_GCCBASE/include" \
      -isystem "$OBJC_GCCBASE/../../../../powerpc-apple-darwin8/include" \
      -isystem "$SDK/usr/include" \
      -iframework "$SDK/System/Library/Frameworks" \
      -include "$PTRDIFF_HDR" \
      "$@" -O0
    ;;
  *)
    exec "$REGULAR_CC" "$@"
    ;;
esac
