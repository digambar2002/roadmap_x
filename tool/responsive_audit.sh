#!/usr/bin/env bash
# Runs the responsiveness audit one screen per process (see
# test/responsive_audit_test.dart) and collects every layout problem.
#   bash tool/responsive_audit.sh            # overflow check only
#   SHOTS=true bash tool/responsive_audit.sh # also screenshots
set -u
cd "$(dirname "$0")/.."
rm -rf build/responsive_audit
mkdir -p build/responsive_audit/logs
devices="small-320 phone-360-text130 zoomed-320-text150 zoomed-320-text200 tiny-300-text130 phone-412"
routes="/today /goals /goals/:id /habits /pet /me /tasks /analytics /schedule /settings /premium /share /focus-timer /sign-in"
for d in $devices; do for r in $routes; do echo "$d $r"; done; done |
  xargs -P 4 -L 1 sh -c 'log="build/responsive_audit/logs/$(echo "$0$1" | tr "/:" "__").txt";
    flutter test test/responsive_audit_test.dart --no-pub \
      --dart-define=SEED_SAMPLE_DATA=true --dart-define=AUDIT_SHOTS=${SHOTS:-false} \
      --name "^$0 $1\$" > "$log" 2>&1
    grep -q "All tests passed" "$log" || echo "FAILED TO RUN: $0 $1"'
echo
echo "Layout problems:"
grep -ohE "(Row|Column|Flex):file:///[^ ]*/lib/[^ ]+" build/responsive_audit/details.txt 2>/dev/null |
  sed -E 's#file:///.*/lib/#lib/#' | sort | uniq -c || true
[ -s build/responsive_audit/details.txt ] || echo "  none"
