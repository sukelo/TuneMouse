#!/usr/bin/env bash
# 단위 테스트 실행. 실제 이벤트는 post하지 않는다(출력은 테스트가 클로저로 가로챈다).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

DEVELOPER="$(xcode-select -p)"
if [[ "$DEVELOPER" == *CommandLineTools* ]]; then
    # CommandLineTools만 있으면 swift-testing을 못 찾는다("no such module 'Testing'") — 경로를 직접 알려준다.
    # 또 CLT에는 _Testing_Foundation의 swiftmodule이 없어, 테스트가 Foundation을 함께 import하면 실패한다
    # — cross-import 오버레이를 끈다.
    FRAMEWORKS="$DEVELOPER/Library/Developer/Frameworks"
    LIBS="$DEVELOPER/Library/Developer/usr/lib"
    exec swift test \
        -Xswiftc -Xfrontend -Xswiftc -disable-cross-import-overlays \
        -Xswiftc -F -Xswiftc "$FRAMEWORKS" \
        -Xlinker -F -Xlinker "$FRAMEWORKS" \
        -Xlinker -rpath -Xlinker "$FRAMEWORKS" \
        -Xlinker -rpath -Xlinker "$LIBS" \
        "$@"
fi
exec swift test "$@"
