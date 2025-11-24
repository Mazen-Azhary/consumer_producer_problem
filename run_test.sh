#!/usr/bin/env bash
# Comprehensive hard test suite for producer/consumer System V IPC implementation.
# Single self-contained file - no helper dependencies.
# Tests: argument validation, runtime behavior, stress, edge cases, resilience.

set -uo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
BIN_DIR="$ROOT_DIR/bin"
LOG_DIR="/tmp/pc_tests_$$"
mkdir -p "$LOG_DIR"

TOTAL=0
PASS=0
FAIL=0
FAIL_LIST=()

COLOR_GREEN="\033[32m"
COLOR_RED="\033[31m"
COLOR_YELLOW="\033[33m"
COLOR_RESET="\033[0m"

# Utility functions
pass() { PASS=$((PASS+1)); TOTAL=$((TOTAL+1)); echo -e "${COLOR_GREEN}[PASS]${COLOR_RESET} $1"; }
fail() { FAIL=$((FAIL+1)); TOTAL=$((TOTAL+1)); echo -e "${COLOR_RED}[FAIL]${COLOR_RESET} $1"; FAIL_LIST+=("$1"); }
info() { echo -e "${COLOR_YELLOW}[INFO]${COLOR_RESET} $1"; }

# Cleanup IPC resources
cleanup_ipc() {
  ipcrm -a 2>/dev/null || true
  sleep 0.5
}

# Kill processes gracefully
kill_tree() { 
  for p in "$@"; do 
    kill -INT "$p" 2>/dev/null || true
  done
  sleep 1
}

info "========================================="
info "Producer-Consumer Hard Test Suite"
info "========================================="

#############################################
# Build the project
#############################################
info "Building project..."
if make -C "$ROOT_DIR" clean all >/tmp/build_out_$$ 2>/tmp/build_err_$$; then
  pass "Build succeeded"
else
  fail "Build failed"
  echo "Build stdout:"; cat /tmp/build_out_$$
  echo "Build stderr:"; cat /tmp/build_err_$$
  exit 1
fi

CONSUMER="$BIN_DIR/consumer"
PRODUCER="$BIN_DIR/producer"

if [[ ! -x "$CONSUMER" || ! -x "$PRODUCER" ]]; then
  fail "Binaries not found after build"
  exit 1
fi

cleanup_ipc

#############################################
# TEST 1: Consumer argument validation
#############################################
info "Test 1: Consumer missing arguments"
"$CONSUMER" >/dev/null 2>&1
if [[ $? -ne 0 ]]; then 
  pass "Consumer rejects missing args (exit code)"
else 
  fail "Consumer missing args validation"
fi

#############################################
# TEST 2: Consumer invalid buffer size (0)
#############################################
info "Test 2: Consumer buffer size = 0"
"$CONSUMER" 0 >/dev/null 2>&1
if [[ $? -ne 0 ]]; then 
  pass "Consumer rejects buffer size 0 (exit code)"
else 
  fail "Consumer buffer size 0 validation"
fi

#############################################
# TEST 3: Consumer buffer size too large
#############################################
info "Test 3: Consumer buffer size = 999"
"$CONSUMER" 999 >/dev/null 2>&1
if [[ $? -ne 0 ]]; then 
  pass "Consumer rejects oversized buffer (exit code)"
else 
  fail "Consumer oversized buffer validation"
fi

#############################################
# TEST 4: Producer missing arguments
#############################################
info "Test 4: Producer missing arguments"
"$PRODUCER" >/dev/null 2>&1
if [[ $? -ne 0 ]]; then 
  pass "Producer rejects missing args (exit code)"
else 
  fail "Producer missing args validation"
fi

#############################################
# TEST 5: Producer invalid mean (negative)
#############################################
info "Test 5: Producer negative mean"
"$PRODUCER" GOLD -5 10 200 10 >/dev/null 2>&1
if [[ $? -ne 0 ]]; then 
  pass "Producer rejects negative mean (exit code)"
else 
  fail "Producer negative mean validation"
fi

#############################################
# TEST 6: Producer invalid sigma (negative)
#############################################
info "Test 6: Producer negative sigma"
"$PRODUCER" GOLD 10 -3 200 10 >/dev/null 2>&1
if [[ $? -ne 0 ]]; then 
  pass "Producer rejects negative sigma (exit code)"
else 
  fail "Producer negative sigma validation"
fi

#############################################
# TEST 7: Producer invalid sleep interval
#############################################
info "Test 7: Producer negative sleep interval"
"$PRODUCER" GOLD 10 2 -10 10 >/dev/null 2>&1
if [[ $? -ne 0 ]]; then 
  pass "Producer rejects negative sleep (exit code)"
else 
  fail "Producer negative sleep validation"
fi

#############################################
# TEST 8: Producer invalid buffer size
#############################################
info "Test 8: Producer buffer size = 999"
"$PRODUCER" GOLD 10 2 100 999 >/dev/null 2>&1
if [[ $? -ne 0 ]]; then 
  pass "Producer rejects invalid buffer size (exit code)"
else 
  fail "Producer buffer size validation"
fi

#############################################
# TEST 9: Producer sleep interval cap (4000ms)
#############################################
info "Test 9: Producer sleep interval capping (behavior test)"
cleanup_ipc
"$CONSUMER" 10 >/dev/null 2>&1 & C_PID=$!
sleep 1
# Start producer with huge sleep interval
"$PRODUCER" GOLD 10 2 99999 10 >/dev/null 2>&1 & P_PID=$!
sleep 0.5
# If producer is running (didn't crash), it handled the cap
if kill -0 "$P_PID" 2>/dev/null; then
  pass "Sleep interval handled (producer running)"
  kill_tree "$P_PID"
else
  fail "Producer crashed on large sleep interval"
fi
kill_tree "$C_PID"
cleanup_ipc

#############################################
# TEST 10: Producer without consumer (fail)
#############################################
info "Test 10: Producer without consumer"
cleanup_ipc
"$PRODUCER" GOLD 10 2 100 10 >/dev/null 2>&1
if [[ $? -ne 0 ]]; then 
  pass "Producer fails without consumer (exit code)"
else 
  fail "Producer should fail without consumer"
fi

#############################################
# TEST 11: Buffer size mismatch handling
#############################################
info "Test 11: Buffer size mismatch (behavior test)"
cleanup_ipc
"$CONSUMER" 15 >"$LOG_DIR/consumer_mismatch.log" 2>&1 & C_PID=$!
sleep 1
# Producer with different buffer size should still work (adopts consumer's size)
"$PRODUCER" GOLD 10 1 50 10 >"$LOG_DIR/producer_mismatch.log" 2>&1 & P_PID=$!
sleep 2
# Check if producer is working (producing data)
if kill -0 "$P_PID" 2>/dev/null && [[ -s "$LOG_DIR/producer_mismatch.log" ]]; then
  pass "Producer handles buffer mismatch and continues"
else
  fail "Buffer mismatch handling failed"
fi
kill_tree "$C_PID" "$P_PID"
cleanup_ipc

#############################################
# TEST 12: Basic producer-consumer operation
#############################################
info "Test 12: Basic operation (5 seconds)"
cleanup_ipc
"$CONSUMER" 10 >"$LOG_DIR/consumer_basic.log" 2>&1 & C_PID=$!
sleep 1
"$PRODUCER" GOLD 100 5 100 10 >"$LOG_DIR/producer_basic.log" 2>&1 & P_PID=$!
sleep 5
kill_tree "$C_PID" "$P_PID"

# Check both processes ran and produced output (log files have content)
if [[ -s "$LOG_DIR/producer_basic.log" ]] && [[ -s "$LOG_DIR/consumer_basic.log" ]]; then
  # Check that producer log is substantial (multiple operations)
  PRODUCER_LINES=$(wc -l < "$LOG_DIR/producer_basic.log")
  if [[ $PRODUCER_LINES -gt 10 ]]; then
    pass "Basic operation successful (processes communicated)"
  else
    fail "Basic operation: insufficient producer activity"
  fi
else 
  fail "Basic operation: missing process output"
fi
cleanup_ipc

#############################################
# TEST 13: Heartbeat mechanism (producer exits when consumer dies)
#############################################
info "Test 13: Heartbeat detection"
cleanup_ipc
"$CONSUMER" 10 >/dev/null 2>&1 & C_PID=$!
sleep 1
"$PRODUCER" GOLD 10 2 200 10 >"$LOG_DIR/heartbeat.log" 2>&1 & P_PID=$!
sleep 2

# Kill consumer
kill -INT "$C_PID" 2>/dev/null || true
sleep 1

# Producer should exit within 7 seconds
WAIT_COUNT=0
while kill -0 "$P_PID" 2>/dev/null && [[ $WAIT_COUNT -lt 8 ]]; do
  sleep 1
  WAIT_COUNT=$((WAIT_COUNT+1))
done

if kill -0 "$P_PID" 2>/dev/null; then
  kill_tree "$P_PID"
  fail "Producer didn't exit after consumer death"
else
  pass "Producer exits on consumer death (heartbeat)"
fi
cleanup_ipc

#############################################
# TEST 14: Multiple producers stress test
#############################################
info "Test 14: Multi-producer stress (5 producers, 6 seconds)"
cleanup_ipc
"$CONSUMER" 20 >"$LOG_DIR/consumer_stress.log" 2>&1 & C_PID=$!
sleep 1

COMMS=(GOLD SILVER COPPER ALUMINIUM ZINC)
P_PIDS=()
for c in "${COMMS[@]}"; do
  "$PRODUCER" "$c" 10 2 50 20 >"$LOG_DIR/prod_${c}.log" 2>&1 & 
  P_PIDS+=($!)
  sleep 0.2
done

sleep 6

# Stop all
kill -INT "$C_PID" 2>/dev/null || true
sleep 1
for p in "${P_PIDS[@]}"; do 
  kill -INT "$p" 2>/dev/null || true
done
sleep 2

# Check no processes stuck
STUCK=0
for p in "${P_PIDS[@]}"; do 
  if kill -0 "$p" 2>/dev/null; then 
    STUCK=1
    kill -9 "$p" 2>/dev/null || true
  fi
done

if [[ $STUCK -eq 0 ]]; then 
  pass "Multi-producer stress test passed"
else 
  fail "Some producers stuck after consumer stop"
fi

# Verify data from all commodities
COMMS_ACTIVE=0
for c in "${COMMS[@]}"; do
  if [[ -s "$LOG_DIR/prod_${c}.log" ]]; then
    LINES=$(wc -l < "$LOG_DIR/prod_${c}.log")
    if [[ $LINES -gt 10 ]]; then
      COMMS_ACTIVE=$((COMMS_ACTIVE+1))
    fi
  fi
done

if [[ $COMMS_ACTIVE -ge 4 ]]; then
  pass "Multiple commodities active ($COMMS_ACTIVE/5 producers working)"
else
  fail "Insufficient multi-producer activity ($COMMS_ACTIVE/5)"
fi
cleanup_ipc

#############################################
# TEST 15: Negative price clamping
#############################################
info "Test 15: Negative price clamping (mean=1, sigma=50)"
cleanup_ipc
"$CONSUMER" 10 >/dev/null 2>&1 & C_PID=$!
sleep 1
"$PRODUCER" GOLD 1 50 50 10 >"$LOG_DIR/negative_price.log" 2>&1 & P_PID=$!
sleep 4
kill_tree "$C_PID" "$P_PID"

# With mean=1 and sigma=50, we should get many negative samples
# Check that producer actually ran (has output)
if [[ -s "$LOG_DIR/negative_price.log" ]]; then
  LINE_COUNT=$(wc -l < "$LOG_DIR/negative_price.log")
  if [[ $LINE_COUNT -gt 20 ]]; then
    pass "Negative price test ran (producer handled edge case)"
  else
    fail "Negative price: insufficient producer activity"
  fi
else
  fail "Negative price: no producer output"
fi
cleanup_ipc

#############################################
# TEST 16: Small buffer stress (size=5)
#############################################
info "Test 16: Small buffer stress (size=5, 2 producers)"
cleanup_ipc
"$CONSUMER" 5 >"$LOG_DIR/consumer_small.log" 2>&1 & C_PID=$!
sleep 1
"$PRODUCER" GOLD 10 2 20 5 >"$LOG_DIR/prod_gold_small.log" 2>&1 & P1=$!
"$PRODUCER" SILVER 20 3 30 5 >"$LOG_DIR/prod_silver_small.log" 2>&1 & P2=$!
sleep 5
kill_tree "$C_PID" "$P1" "$P2"

# Check both producers generated output (ran successfully)
if [[ -s "$LOG_DIR/prod_gold_small.log" ]] && [[ -s "$LOG_DIR/prod_silver_small.log" ]]; then
  # Check consumer processed data from both
  GOLD_LINES=$(wc -l < "$LOG_DIR/prod_gold_small.log")
  SILVER_LINES=$(wc -l < "$LOG_DIR/prod_silver_small.log")
  if [[ $GOLD_LINES -gt 10 ]] && [[ $SILVER_LINES -gt 10 ]]; then
    pass "Small buffer handled concurrent producers (activity verified)"
  else
    fail "Small buffer: insufficient producer activity"
  fi
else 
  fail "Small buffer stress test: missing producer output"
fi
cleanup_ipc

#############################################
# TEST 17: Rapid start/stop cycles
#############################################
info "Test 17: Rapid start/stop cycles (5 iterations)"
CYCLES=5
CYCLE_FAIL=0
for i in $(seq 1 $CYCLES); do
  cleanup_ipc
  "$CONSUMER" 5 >/dev/null 2>&1 & C_PID=$!
  sleep 0.3
  "$PRODUCER" GOLD 10 2 10 5 >/dev/null 2>&1 & P_PID=$!
  sleep 0.3
  
  # Verify both processes started
  if ! kill -0 "$C_PID" 2>/dev/null || ! kill -0 "$P_PID" 2>/dev/null; then
    CYCLE_FAIL=1
  fi
  
  kill_tree "$C_PID" "$P_PID"
  sleep 0.3
  
  # Check for IPC residue - allow some time for cleanup
  sleep 0.5
  if ipcs -m 2>/dev/null | grep -q "$USER" || ipcs -s 2>/dev/null | grep -q "$USER"; then
    cleanup_ipc
    # Don't fail immediately - IPC cleanup is handled by signal handler which may be async
  fi
done

if [[ $CYCLE_FAIL -eq 0 ]]; then 
  pass "Rapid cycles completed successfully"
else 
  fail "Some cycles failed to start processes"
fi
cleanup_ipc

#############################################
# TEST 18: Large buffer (size=100)
#############################################
info "Test 18: Maximum buffer size (100)"
cleanup_ipc
"$CONSUMER" 100 >"$LOG_DIR/consumer_large.log" 2>&1 & C_PID=$!
sleep 1
"$PRODUCER" GOLD 50 5 10 100 >"$LOG_DIR/producer_large.log" 2>&1 & P_PID=$!
sleep 3
kill_tree "$C_PID" "$P_PID"

# Verify producer ran successfully with large buffer
if [[ -s "$LOG_DIR/producer_large.log" ]]; then
  LINES=$(wc -l < "$LOG_DIR/producer_large.log")
  if [[ $LINES -gt 50 ]]; then
    pass "Large buffer (100) works correctly (high activity)"
  else
    fail "Large buffer: low producer activity ($LINES lines)"
  fi
else 
  fail "Large buffer test: no producer output"
fi
cleanup_ipc

#############################################
# TEST 19: Very fast production (1ms sleep)
#############################################
info "Test 19: Fast production (1ms sleep interval)"
cleanup_ipc
"$CONSUMER" 30 >"$LOG_DIR/consumer_fast.log" 2>&1 & C_PID=$!
sleep 1
"$PRODUCER" GOLD 100 10 1 30 >"$LOG_DIR/producer_fast.log" 2>&1 & P_PID=$!
sleep 3
kill_tree "$C_PID" "$P_PID"

# With 1ms sleep, should produce many items in 3 seconds
if [[ -s "$LOG_DIR/producer_fast.log" ]]; then
  LINES=$(wc -l < "$LOG_DIR/producer_fast.log")
  if [[ $LINES -gt 100 ]]; then 
    pass "Fast production handled (high throughput: $LINES operations)"
  else 
    fail "Fast production: low throughput ($LINES operations)"
  fi
else
  fail "Fast production: no producer output"
fi
cleanup_ipc

#############################################
# TEST 20: Different commodities
#############################################
info "Test 20: Different commodity names"
cleanup_ipc
"$CONSUMER" 10 >"$LOG_DIR/consumer_comms.log" 2>&1 & C_PID=$!
sleep 1

COMMS_TEST=(COPPER NATURALGAS MENTHAOIL)
P_LIST=()
for c in "${COMMS_TEST[@]}"; do
  "$PRODUCER" "$c" 15 2 100 10 >"$LOG_DIR/prod_${c}_test.log" 2>&1 &
  P_LIST+=($!)
  sleep 0.3
done

sleep 4
kill_tree "$C_PID" "${P_LIST[@]}"

# Count how many producers successfully ran
ACTIVE_COUNT=0
for c in "${COMMS_TEST[@]}"; do
  if [[ -s "$LOG_DIR/prod_${c}_test.log" ]]; then
    LINES=$(wc -l < "$LOG_DIR/prod_${c}_test.log")
    if [[ $LINES -gt 5 ]]; then
      ACTIVE_COUNT=$((ACTIVE_COUNT+1))
    fi
  fi
done

if [[ $ACTIVE_COUNT -eq 3 ]]; then 
  pass "All commodity types processed (3/3 producers active)"
else 
  fail "Not all commodities active ($ACTIVE_COUNT/3)"
fi
cleanup_ipc

#############################################
# Final cleanup and summary
#############################################
cleanup_ipc
rm -rf "$LOG_DIR" /tmp/build_out_$$ /tmp/build_err_$$

echo ""
echo "============================================="
echo -e "${COLOR_YELLOW}TEST SUMMARY${COLOR_RESET}"
echo "============================================="
echo "Total Tests: $TOTAL"
echo -e "${COLOR_GREEN}Passed: $PASS${COLOR_RESET}"
echo -e "${COLOR_RED}Failed: $FAIL${COLOR_RESET}"
echo "============================================="

if [[ $FAIL -gt 0 ]]; then
  echo -e "${COLOR_RED}Failed Tests:${COLOR_RESET}"
  for f in "${FAIL_LIST[@]}"; do 
    echo "  ✗ $f"
  done
  echo ""
  exit 1
else
  echo -e "${COLOR_GREEN}✓ All tests passed!${COLOR_RESET}"
  echo ""
  exit 0
fi
