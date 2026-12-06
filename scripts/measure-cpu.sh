#!/usr/bin/env bash
# Cursor Halo CPU 측정 스크립트 (M0 측정 방식 기준).
# build/CursorHalo.app 을 실행하고 정지 10초 + 120Hz 합성 마우스 이동 10초 3회의
# 앱 프로세스 CPU 시간(ps -o cputime=) 증가량을 측정해 표로 출력한다.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

APP_PATH="$REPO_ROOT/build/CursorHalo.app"
FORCE_BUILD=0
REUSE_RUNNING=0
IDLE_SECONDS=10
MOVE_SECONDS=10
RUNS=3
HZ=120
WARMUP_SECONDS=2

usage() {
  cat <<'EOF'
사용법: ./scripts/measure-cpu.sh [옵션]

옵션:
  --app PATH         측정할 .app 번들 경로 (기본: build/CursorHalo.app)
  --build            측정 전에 ./scripts/make-app.sh 를 강제로 다시 실행
  --reuse-running    이미 실행 중인 CursorHalo 프로세스를 그대로 측정 (종료하지 않음)
  --idle-seconds N   정지 구간 시간(초) (기본: 10)
  --move-seconds N   이동 구간 1회 시간(초) (기본: 10)
  --runs N           이동 구간 반복 횟수 (기본: 3)
  --hz N             합성 마우스 이동 주파수(Hz) (기본: 120)
  -h, --help         도움말 출력
EOF
}

require_arg() {
  if [ "$#" -lt 2 ] || [ -z "$2" ]; then
    echo "오류: $1 옵션에는 값이 필요합니다." >&2
    usage >&2
    exit 2
  fi
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --app)
      require_arg "$@"
      APP_PATH="$2"
      shift 2
      ;;
    --build)
      FORCE_BUILD=1
      shift
      ;;
    --reuse-running)
      REUSE_RUNNING=1
      shift
      ;;
    --idle-seconds)
      require_arg "$@"
      IDLE_SECONDS="$2"
      shift 2
      ;;
    --move-seconds)
      require_arg "$@"
      MOVE_SECONDS="$2"
      shift 2
      ;;
    --runs)
      require_arg "$@"
      RUNS="$2"
      shift 2
      ;;
    --hz)
      require_arg "$@"
      HZ="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "알 수 없는 옵션: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

for n in "$IDLE_SECONDS" "$MOVE_SECONDS" "$RUNS" "$HZ"; do
  if ! [[ "$n" =~ ^[1-9][0-9]*$ ]]; then
    echo "오류: 시간·횟수·주파수는 1 이상의 정수여야 합니다: $n" >&2
    exit 2
  fi
done

if ! command -v clang >/dev/null 2>&1; then
  echo "오류: clang을 찾을 수 없습니다. Xcode Command Line Tools를 설치하세요." >&2
  exit 1
fi

if [ "$REUSE_RUNNING" -eq 0 ]; then
  if [ "$FORCE_BUILD" -eq 1 ] || [ ! -d "$APP_PATH" ]; then
    echo "[준비] 릴리스 앱 빌드: ./scripts/make-app.sh" >&2
    "$REPO_ROOT/scripts/make-app.sh" >&2
  fi
  if [ ! -d "$APP_PATH" ]; then
    echo "오류: 앱 번들을 찾을 수 없습니다: $APP_PATH" >&2
    exit 1
  fi
fi

APP_EXEC_SUFFIX="CursorHalo.app/Contents/MacOS/CursorHalo"
APP_EXEC_EXACT=""
if [ "$REUSE_RUNNING" -eq 0 ]; then
  APP_ABS="$(cd "$APP_PATH" && pwd)"
  APP_EXEC_EXACT="$APP_ABS/Contents/MacOS/CursorHalo"
fi

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/cursor-halo-cpu.XXXXXX")"
MOVER_SRC="$TMP_DIR/mouse_mover.c"
MOVER_BIN="$TMP_DIR/mouse_mover"
LAUNCHED_PID=""
ORIG_X=""
ORIG_Y=""

cleanup() {
  local exit_code=$?
  if [ -n "$ORIG_X" ] && [ -n "$ORIG_Y" ] && [ -x "$MOVER_BIN" ]; then
    "$MOVER_BIN" move "$ORIG_X" "$ORIG_Y" >/dev/null 2>&1 || true
  fi
  if [ -n "$LAUNCHED_PID" ] && kill -0 "$LAUNCHED_PID" 2>/dev/null; then
    kill "$LAUNCHED_PID" 2>/dev/null || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
      kill -0 "$LAUNCHED_PID" 2>/dev/null || break
      sleep 0.1
    done
    if kill -0 "$LAUNCHED_PID" 2>/dev/null; then
      kill -9 "$LAUNCHED_PID" 2>/dev/null || true
    fi
  fi
  rm -rf "$TMP_DIR"
  exit "$exit_code"
}
trap cleanup EXIT INT TERM

cat > "$MOVER_SRC" <<'EOF'
#include <ApplicationServices/ApplicationServices.h>
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <mach/mach_time.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static double monotonic_seconds(void) {
    static mach_timebase_info_data_t tb = {0, 0};
    if (tb.denom == 0) {
        mach_timebase_info(&tb);
    }
    uint64_t ticks = mach_absolute_time();
    return ((double)ticks * (double)tb.numer / (double)tb.denom) / 1e9;
}

static void post_move(double x, double y) {
    CGEventRef ev = CGEventCreateMouseEvent(
        NULL, kCGEventMouseMoved, CGPointMake(x, y), kCGMouseButtonLeft
    );
    if (ev != NULL) {
        CGEventPost(kCGHIDEventTap, ev);
        CFRelease(ev);
    }
}

static CGPoint current_cursor_location(void) {
    CGEventRef ev = CGEventCreate(NULL);
    CGPoint pt = CGPointZero;
    if (ev != NULL) {
        pt = CGEventGetLocation(ev);
        CFRelease(ev);
    }
    return pt;
}

static void print_accessibility_guidance(void) {
    fprintf(
        stderr,
        "안내: 합성 마우스 이벤트(CGEventPost) 전송에는 이 스크립트를 실행하는 터미널 앱의 "
        "손쉬운 사용(Accessibility) 권한이 필요합니다.\n"
        "      (Cursor Halo 앱 자체에는 권한이 필요하지 않습니다.)\n"
        "      시스템 설정 > 개인정보 보호 및 보안 > 손쉬운 사용에서 터미널 앱을 허용한 뒤 다시 실행하세요.\n"
    );
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: mouse_mover <check|now|pos|move X Y|circle SEC HZ>\n");
        return 2;
    }

    if (strcmp(argv[1], "check") == 0) {
        CGRect bounds = CGDisplayBounds(CGMainDisplayID());
        if (bounds.size.width <= 0.0 || bounds.size.height <= 0.0) {
            fprintf(stderr, "오류: 활성 디스플레이(WindowServer)가 없어 합성 마우스 이동을 실행할 수 없습니다.\n");
            return 1;
        }
        if (!AXIsProcessTrusted()) {
            fprintf(stderr, "오류: 현재 프로세스에 손쉬운 사용(Accessibility) 권한이 없어 CGEventPost가 무시됩니다.\n");
            print_accessibility_guidance();
            return 1;
        }

        CGPoint before = current_cursor_location();
        double dx = (before.x + 12.0 < bounds.origin.x + bounds.size.width - 10.0) ? 12.0 : -12.0;
        double dy = (before.y + 12.0 < bounds.origin.y + bounds.size.height - 10.0) ? 12.0 : -12.0;
        double target_x = before.x + dx;
        double target_y = before.y + dy;
        if (target_x < bounds.origin.x + 10.0 || target_x > bounds.origin.x + bounds.size.width - 10.0) {
            target_x = bounds.origin.x + bounds.size.width * 0.5;
        }
        if (target_y < bounds.origin.y + 10.0 || target_y > bounds.origin.y + bounds.size.height - 10.0) {
            target_y = bounds.origin.y + bounds.size.height * 0.5;
        }

        post_move(target_x, target_y);
        usleep(50000);
        CGPoint after = current_cursor_location();
        post_move(before.x, before.y);

        double moved = hypot(after.x - before.x, after.y - before.y);
        if (moved < 2.0) {
            fprintf(
                stderr,
                "오류: 합성 마우스 이동 사전 점검 실패 (CGEventPost 후 커서 이동 %.2fpt — 이벤트가 무시됨).\n",
                moved
            );
            print_accessibility_guidance();
            return 1;
        }
        return 0;
    }

    if (strcmp(argv[1], "now") == 0) {
        printf("%.6f\n", monotonic_seconds());
        return 0;
    }

    if (strcmp(argv[1], "pos") == 0) {
        CGPoint pt = current_cursor_location();
        printf("%.2f %.2f\n", pt.x, pt.y);
        return 0;
    }

    if (strcmp(argv[1], "move") == 0 && argc == 4) {
        post_move(atof(argv[2]), atof(argv[3]));
        return 0;
    }

    if (strcmp(argv[1], "circle") == 0 && argc == 4) {
        double duration = atof(argv[2]);
        double hz = atof(argv[3]);
        if (duration <= 0.0 || hz <= 0.0) {
            return 2;
        }

        CGRect bounds = CGDisplayBounds(CGMainDisplayID());
        if (bounds.size.width <= 0.0 || bounds.size.height <= 0.0) {
            fprintf(stderr, "오류: 활성 디스플레이(WindowServer)가 없어 합성 마우스 이동을 실행할 수 없습니다.\n");
            return 1;
        }
        double cx = bounds.origin.x + bounds.size.width * 0.5;
        double cy = bounds.origin.y + bounds.size.height * 0.5;
        double min_dim = bounds.size.width < bounds.size.height ? bounds.size.width : bounds.size.height;
        double radius = min_dim * 0.15;
        if (radius > 120.0) radius = 120.0;
        if (radius < 20.0) radius = 20.0;

        mach_timebase_info_data_t tb;
        mach_timebase_info(&tb);
        double ns_per_tick = (double)tb.numer / (double)tb.denom;
        double ticks_per_sec = 1e9 / ns_per_tick;

        long total_events = (long)llround(duration * hz);
        // 1초(hz회)에 1바퀴를 도는 궤적이므로 1/4바퀴 간격으로 여러 지점을 수집해
        // 표본 시점이 궤적 주기와 맞물려(aliasing) 같은 좌표만 읽는 문제를 막는다.
        long sample_stride = (long)llround(hz / 4.0);
        if (sample_stride < 1) sample_stride = 1;

        int has_sample = 0;
        double min_x = 0.0, max_x = 0.0;
        double min_y = 0.0, max_y = 0.0;

        uint64_t start = mach_absolute_time();
        double period_ticks = ticks_per_sec / hz;

        for (long i = 0; i < total_events; i++) {
            double theta = (2.0 * M_PI * (double)i) / hz;
            double x = cx + radius * cos(theta);
            double y = cy + radius * sin(theta);
            post_move(x, y);

            uint64_t next_tick = start + (uint64_t)llround((double)(i + 1) * period_ticks);
            mach_wait_until(next_tick);

            if (i % sample_stride == 0) {
                CGPoint cur = current_cursor_location();
                if (!has_sample) {
                    min_x = max_x = cur.x;
                    min_y = max_y = cur.y;
                    has_sample = 1;
                } else {
                    if (cur.x < min_x) min_x = cur.x;
                    if (cur.x > max_x) max_x = cur.x;
                    if (cur.y < min_y) min_y = cur.y;
                    if (cur.y > max_y) max_y = cur.y;
                }
            }
        }

        uint64_t end = mach_absolute_time();
        CGPoint final_pt = current_cursor_location();
        if (!has_sample) {
            min_x = max_x = final_pt.x;
            min_y = max_y = final_pt.y;
        } else {
            if (final_pt.x < min_x) min_x = final_pt.x;
            if (final_pt.x > max_x) max_x = final_pt.x;
            if (final_pt.y < min_y) min_y = final_pt.y;
            if (final_pt.y > max_y) max_y = final_pt.y;
        }

        double spread = hypot(max_x - min_x, max_y - min_y);
        if (spread < 5.0) {
            fprintf(
                stderr,
                "오류: 합성 마우스 이동 구간에서 실제 커서 이동이 감지되지 않았습니다 (이동 범위 %.2fpt).\n",
                spread
            );
            print_accessibility_guidance();
            return 1;
        }

        double elapsed = ((double)(end - start) * ns_per_tick) / 1e9;
        printf("%ld %.4f\n", total_events, elapsed);
        return 0;
    }

    fprintf(stderr, "invalid arguments\n");
    return 2;
}
EOF

clang -O2 -Wall -Wextra -framework ApplicationServices -framework CoreGraphics -framework CoreFoundation -lm "$MOVER_SRC" -o "$MOVER_BIN"

# Pre-flight: verify active display, Accessibility permission, and actual CGEventPost delivery
"$MOVER_BIN" check

# Convert ps cputime (M:SS.cc, MM:SS.cc, H:MM:SS.cc, or D-HH:MM:SS.cc) to seconds.
read_cputime_sec() {
  local pid="$1"
  local raw
  raw="$(ps -o cputime= -p "$pid" 2>/dev/null | tr -d '[:space:]')"
  if [ -z "$raw" ]; then
    echo "오류: PID $pid 의 CPU 시간을 읽을 수 없습니다(프로세스가 종료되었을 수 있습니다)." >&2
    return 1
  fi
  awk -v t="$raw" 'BEGIN {
    days = 0
    if (index(t, "-") > 0) {
      split(t, d, "-")
      days = d[1] + 0
      t = d[2]
    }
    n = split(t, p, ":")
    if (n == 3) {
      sec = days * 86400 + p[1] * 3600 + p[2] * 60 + p[3]
    } else if (n == 2) {
      sec = days * 86400 + p[1] * 60 + p[2]
    } else {
      sec = t + 0
    }
    printf "%.6f\n", sec
  }'
}

find_app_pid_exact() {
  ps -axo pid=,comm= | NEEDLE="$1" awk '
    BEGIN { s = ENVIRON["NEEDLE"] }
    !found && length(s) > 0 {
      pid = $1
      sub(/^[[:space:]]*[0-9]+[[:space:]]+/, "")
      if ($0 == s) {
        print pid
        found = 1
      }
    }
  '
}

find_app_pid_suffix() {
  ps -axo pid=,comm= | NEEDLE="$1" awk '
    BEGIN { s = ENVIRON["NEEDLE"]; slen = length(s) }
    !found && slen > 0 {
      pid = $1
      sub(/^[[:space:]]*[0-9]+[[:space:]]+/, "")
      if (length($0) >= slen && substr($0, length($0) - slen + 1) == s) {
        print pid
        found = 1
      }
    }
  '
}

if [ "$REUSE_RUNNING" -eq 1 ]; then
  PID="$(find_app_pid_suffix "$APP_EXEC_SUFFIX")"
  if [ -z "$PID" ]; then
    echo "오류: 실행 중인 CursorHalo.app 프로세스를 찾지 못했습니다." >&2
    exit 1
  fi
else
  EXISTING_PID="$(find_app_pid_suffix "$APP_EXEC_SUFFIX")"
  if [ -n "$EXISTING_PID" ]; then
    echo "오류: 이미 CursorHalo.app(PID $EXISTING_PID)이 실행 중입니다." >&2
    echo "기존 앱을 종료한 뒤 다시 실행하거나 --reuse-running 옵션을 사용하세요." >&2
    exit 1
  fi
  echo "[준비] 앱 실행: open $APP_PATH" >&2
  open "$APP_PATH"
  PID=""
  for _ in $(seq 1 50); do
    PID="$(find_app_pid_exact "$APP_EXEC_EXACT")"
    if [ -n "$PID" ]; then
      break
    fi
    sleep 0.1
  done
  if [ -z "$PID" ]; then
    echo "오류: 앱 실행 후 PID를 찾지 못했습니다: $APP_PATH" >&2
    exit 1
  fi
  LAUNCHED_PID="$PID"
fi

# Save initial cursor location to restore on exit
ORIG_POS="$("$MOVER_BIN" pos)"
read -r ORIG_X ORIG_Y <<< "$ORIG_POS"

echo "[준비] 안정화 대기 (${WARMUP_SECONDS}초)..." >&2
sleep "$WARMUP_SECONDS"

# Idle measurement
echo "[측정] 정지 (${IDLE_SECONDS}초) — 마우스를 움직이지 마세요..." >&2
IDLE_W0="$("$MOVER_BIN" now)"
IDLE_C0="$(read_cputime_sec "$PID")"
sleep "$IDLE_SECONDS"
IDLE_C1="$(read_cputime_sec "$PID")"
IDLE_W1="$("$MOVER_BIN" now)"

IDLE_WALL="$(awk -v a="$IDLE_W0" -v b="$IDLE_W1" 'BEGIN { printf "%.2f", b - a }')"
IDLE_CPU_DELTA="$(awk -v a="$IDLE_C0" -v b="$IDLE_C1" 'BEGIN { printf "%.2f", b - a }')"
IDLE_CPU_PCT="$(awk -v c0="$IDLE_C0" -v c1="$IDLE_C1" -v w0="$IDLE_W0" -v w1="$IDLE_W1" 'BEGIN { w = w1 - w0; printf "%.1f", (w > 0 ? (c1 - c0) / w * 100.0 : 0.0) }')"

# Synthetic mouse movement runs
declare -a MOVE_EVENTS_ARR=()
declare -a MOVE_WALL_ARR=()
declare -a MOVE_CPU_DELTA_ARR=()
declare -a MOVE_CPU_PCT_ARR=()

for i in $(seq 1 "$RUNS"); do
  echo "[측정] ${HZ}Hz 합성 마우스 이동 #${i}/${RUNS} (${MOVE_SECONDS}초)..." >&2
  M_C0="$(read_cputime_sec "$PID")"
  MOVE_OUT="$("$MOVER_BIN" circle "$MOVE_SECONDS" "$HZ")"
  read -r EVENTS ELAPSED <<< "$MOVE_OUT"
  M_C1="$(read_cputime_sec "$PID")"

  CPU_DELTA="$(awk -v a="$M_C0" -v b="$M_C1" 'BEGIN { printf "%.2f", b - a }')"
  CPU_PCT="$(awk -v c0="$M_C0" -v c1="$M_C1" -v w="$ELAPSED" 'BEGIN { printf "%.1f", (w > 0 ? (c1 - c0) / w * 100.0 : 0.0) }')"
  WALL_FMT="$(awk -v w="$ELAPSED" 'BEGIN { printf "%.2f", w }')"

  MOVE_EVENTS_ARR+=("$EVENTS")
  MOVE_WALL_ARR+=("$WALL_FMT")
  MOVE_CPU_DELTA_ARR+=("$CPU_DELTA")
  MOVE_CPU_PCT_ARR+=("$CPU_PCT")

  if [ "$i" -lt "$RUNS" ]; then
    sleep 1
  fi
done

SUMMARY_LINE="$(printf '%s\n' "${MOVE_CPU_DELTA_ARR[@]}" | awk '
  NR == 1 { min = $1; max = $1 }
  { sum += $1; if ($1 < min) min = $1; if ($1 > max) max = $1 }
  END { printf "%.2f %.2f %.2f", sum / NR, min, max }
')"
read -r AVG_CPU_DELTA MIN_CPU_DELTA MAX_CPU_DELTA <<< "$SUMMARY_LINE"

PCT_SUMMARY="$(printf '%s\n' "${MOVE_CPU_PCT_ARR[@]}" | awk '
  NR == 1 { min = $1; max = $1 }
  { sum += $1; if ($1 < min) min = $1; if ($1 > max) max = $1 }
  END { printf "%.1f %.1f %.1f", sum / NR, min, max }
')"
read -r AVG_CPU_PCT MIN_CPU_PCT MAX_CPU_PCT <<< "$PCT_SUMMARY"

AVG_WALL="$(printf '%s\n' "${MOVE_WALL_ARR[@]}" | awk '{ sum += $1 } END { printf "%.2f", sum / NR }')"

MACOS_VER="$(sw_vers -productVersion)"
CPU_BRAND="$(sysctl -n machdep.cpu.brand_string 2>/dev/null || uname -m)"
DATE_STR="$(date '+%Y-%m-%d %H:%M:%S')"

echo ""
echo "Cursor Halo CPU 측정 결과 ($DATE_STR)"
echo "- 환경: macOS $MACOS_VER / $CPU_BRAND"
if [ "$REUSE_RUNNING" -eq 1 ]; then
  echo "- 대상: 실행 중 프로세스 (PID $PID)"
else
  echo "- 대상: $APP_PATH (PID $PID)"
fi
echo "- 조건: 정지 ${IDLE_SECONDS}초 1회, ${HZ}Hz 합성 마우스 이동 ${MOVE_SECONDS}초 ${RUNS}회"
echo ""
echo "| 구간 | 기간 (초) | 이벤트 수 | CPU 시간 (초) | 평균 CPU (%) |"
echo "| --- | ---: | ---: | ---: | ---: |"
echo "| 정지 (Idle) | ${IDLE_WALL} | 0 | ${IDLE_CPU_DELTA} | ${IDLE_CPU_PCT}% |"
for idx in $(seq 0 $((RUNS - 1))); do
  run_no=$((idx + 1))
  echo "| ${HZ}Hz 이동 #${run_no} | ${MOVE_WALL_ARR[$idx]} | ${MOVE_EVENTS_ARR[$idx]} | ${MOVE_CPU_DELTA_ARR[$idx]} | ${MOVE_CPU_PCT_ARR[$idx]}% |"
done
echo "| **${HZ}Hz 이동 평균 (최소~최대)** | ${AVG_WALL} | $((MOVE_SECONDS * HZ)) | **${AVG_CPU_DELTA} (${MIN_CPU_DELTA}~${MAX_CPU_DELTA})** | **${AVG_CPU_PCT}% (${MIN_CPU_PCT}~${MAX_CPU_PCT}%)** |"
echo ""
echo "참고: 앱 프로세스 CPU 시간(ps -o cputime=) 기준이며 WindowServer 부하는 포함하지 않습니다."
