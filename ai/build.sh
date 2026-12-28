#!/bin/bash

python3 scripts/assets/compile_illustrations.py --check || exit $?

python3 scripts/build_slots.py build -- xcodebuild \
  -project alt-tab-macos.xcodeproj \
  -scheme Debug \
  -configuration Debug \
  -derivedDataPath DerivedData
