#!/bin/bash
# COMPILER_INDEX_STORE_ENABLE: only an editor reads the index, which costs a clean Debug build an eighth of its CPU time.

python3 scripts/assets/compile_illustrations.py --check || exit $?

xcodebuild \
  -project alt-tab-macos.xcodeproj \
  -scheme Debug \
  COMPILER_INDEX_STORE_ENABLE=NO \
  -configuration Debug \
  -derivedDataPath DerivedData
