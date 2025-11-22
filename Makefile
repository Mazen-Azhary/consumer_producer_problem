# Compiler & flags (override via environment if desired)
CXX       ?= g++
STD       ?= -std=c++11
WARN      ?= -Wall -Wextra -Wpedantic
OPT       ?= -O2
DEBUG     ?= 0     # make DEBUG=1 for debug build
SAN       ?= 0     # make SAN=1 to enable sanitizers (address+undefined)

# Common flags
CXXFLAGS  := $(STD) $(WARN)
LDFLAGS   := -pthread

ifeq ($(DEBUG),1)
  CXXFLAGS += -g -O0 -DDEBUG
else
  CXXFLAGS += $(OPT)
endif

ifeq ($(SAN),1)
  CXXFLAGS += -fsanitize=address,undefined -fno-omit-frame-pointer
  LDFLAGS  += -fsanitize=address,undefined -fno-omit-frame-pointer
endif

# Directories
BIN_DIR   := bin
OBJ_DIR   := obj

# Executables
PRODUCER   := $(BIN_DIR)/producer
CONSUMER   := $(BIN_DIR)/consumer

# Sources & objects (inspector removed)
SRCS      := producer.cpp consumer.cpp
OBJS      := $(SRCS:%.cpp=$(OBJ_DIR)/%.o)

# Default buffer size for run helpers (can be overridden: make run-consumer BFR=50)
BFR       ?= 40

# Example single producer args (commodity mean sigma sleep(ms) bufferSize)
PRODUCER_COMMODITY ?= GOLD
PRODUCER_MEAN      ?= 1820.0
PRODUCER_SIGMA     ?= 10.0
PRODUCER_SLEEP_MS  ?= 200
PRODUCER_BUFFER    ?= $(BFR)

# Multi‑producer session configuration
PRODUCER_LIST      ?= GOLD SILVER COPPER
RUNTIME_SECONDS    ?= 5   # Duration for run-session before graceful stop

# Internal PID tracking files
CONSUMER_PID_FILE  := .consumer.pid
PRODUCER_PIDS_FILE := .producers.pids

# Build both
all: $(PRODUCER) $(CONSUMER)
	@echo "Build complete -> binaries in $(BIN_DIR)/"

$(BIN_DIR) $(OBJ_DIR):
	@mkdir -p $@

# Object build pattern
$(OBJ_DIR)/%.o: %.cpp | $(OBJ_DIR)
	@echo "[CXX] $<"
	$(CXX) $(CXXFLAGS) -c $< -o $@

# Link executables
$(PRODUCER): $(OBJ_DIR)/producer.o | $(BIN_DIR)
	@echo "[LD ] $@"
	$(CXX) $(CXXFLAGS) $< -o $@ $(LDFLAGS)
	@echo "Producer ready"

$(CONSUMER): $(OBJ_DIR)/consumer.o | $(BIN_DIR)
	@echo "[LD ] $@"
	$(CXX) $(CXXFLAGS) $< -o $@ $(LDFLAGS)
	@echo "Consumer ready"

# (Inspector target removed)

# Run helpers
run-consumer: $(CONSUMER) clean-ipc
	@echo "========================================="
	@echo "Starting CONSUMER (buffer size=$(BFR))"
	@echo "========================================="
	@echo "Press Ctrl+C to stop and cleanup"
	@echo ""
	$(CONSUMER) $(BFR)

run-producer: $(PRODUCER)
	@echo "========================================="
	@echo "Starting PRODUCER"
	@echo "  Commodity: $(PRODUCER_COMMODITY)"
	@echo "  Mean:      $(PRODUCER_MEAN)"
	@echo "  Sigma:     $(PRODUCER_SIGMA)"
	@echo "  Interval:  $(PRODUCER_SLEEP_MS)ms"
	@echo "  Buffer:    $(PRODUCER_BUFFER)"
	@echo "========================================="
	@echo "Make sure CONSUMER is running first!"
	@echo ""
	$(PRODUCER) $(PRODUCER_COMMODITY) $(PRODUCER_MEAN) $(PRODUCER_SIGMA) $(PRODUCER_SLEEP_MS) $(PRODUCER_BUFFER)

# Stop any running processes
stop:
	@echo "Stopping all producer/consumer processes..."
	@if [ -f $(PRODUCER_PIDS_FILE) ]; then \
	  for pid in $$(cat $(PRODUCER_PIDS_FILE)); do \
	    kill -INT $$pid 2>/dev/null && echo "  Stopped producer (PID $$pid)" || true; \
	  done; \
	  rm -f $(PRODUCER_PIDS_FILE); \
	fi
	@if [ -f $(CONSUMER_PID_FILE) ]; then \
	  kill -INT $$(cat $(CONSUMER_PID_FILE)) 2>/dev/null && echo "  Stopped consumer (PID $$(cat $(CONSUMER_PID_FILE)))" || true; \
	  rm -f $(CONSUMER_PID_FILE); \
	fi
	@pkill -INT -f "bin/producer" 2>/dev/null || true
	@pkill -INT -f "bin/consumer" 2>/dev/null || true
	@sleep 1
	@echo "All processes stopped"

# (inspect target removed)

run-all: all
	@echo "Launching consumer then producer..."
	$(CONSUMER) $(BFR) & \
	cons_pid=$$!; \
	sleep 1; \
	$(PRODUCER) $(PRODUCER_COMMODITY) $(PRODUCER_MEAN) $(PRODUCER_SIGMA) $(PRODUCER_SLEEP_MS) $(PRODUCER_BUFFER); \
	wait $$cons_pid || true

# Start a timed session with multiple producers, then graceful cleanup
run-session: all
	@echo "== Session start (buffer=$(BFR), runtime=$(RUNTIME_SECONDS)s) =="
	@rm -f $(CONSUMER_PID_FILE) $(PRODUCER_PIDS_FILE)
	$(CONSUMER) $(BFR) & echo $$! > $(CONSUMER_PID_FILE)
	@sleep 1
	@echo "Starting producers: $(PRODUCER_LIST)"
	@for c in $(PRODUCER_LIST); do \
	  echo "  -> $$c"; \
	  $(PRODUCER) $$c $(PRODUCER_MEAN) $(PRODUCER_SIGMA) $(PRODUCER_SLEEP_MS) $(BFR) & echo $$! >> $(PRODUCER_PIDS_FILE); \
	done
	@echo "Running for $(RUNTIME_SECONDS) seconds..."
	@sleep $(RUNTIME_SECONDS)
	$(MAKE) stop-session
	@echo "== Session complete =="

# Gracefully stop running session processes (if any) and show buffer/IPC status
stop-session:
	@echo "Stopping session (sending SIGINT)..."
	@if [ -f $(PRODUCER_PIDS_FILE) ]; then \
	  while read p; do [ -n "$$p" ] && kill -INT $$p 2>/dev/null || true; done < $(PRODUCER_PIDS_FILE); \
	fi
	@if [ -f $(CONSUMER_PID_FILE) ]; then kill -INT `cat $(CONSUMER_PID_FILE)` 2>/dev/null || true; fi
	@sleep 1
	@echo "Remaining processes:"; ps -o pid,cmd -p `cat $(CONSUMER_PID_FILE) 2>/dev/null` 2>/dev/null || echo "  (consumer exited)"
	@echo "Producers still alive:"; (while read p; do ps -o pid,cmd -p $$p 2>/dev/null; done < $(PRODUCER_PIDS_FILE)) || echo "  (none)"
	@echo "Buffer & IPC (raw):"; ipcs -m | grep $(USER) || echo "  (no shared memory)"; ipcs -s | grep $(USER) || echo "  (no semaphores)"

# Full stop + IPC cleanup (alias)
stop-clean: stop-session clean-ipc
	@echo "Stopped and cleaned all IPC resources"

# IPC utilities
status:
	@echo "Current IPC Resources:";
	@echo "Shared Memory Segments:"; ipcs -m || true; echo ""; \
	 echo "Semaphore Sets:"; ipcs -s || true

clean-ipc:
	@echo "Cleaning IPC resources..."
	@ipcs -m | grep $(USER) || echo "(no shared memory owned by $(USER))"
	@ipcs -s | grep $(USER) || echo "(no semaphores owned by $(USER))"
	@ipcrm -a 2>/dev/null || echo "(no IPC resources to remove)"
	@echo "IPC cleanup complete"

# Cleaning
clean:
	@echo "Removing executables & objects..."
	@rm -rf $(BIN_DIR) $(OBJ_DIR)
	@echo "Clean build artifacts removed"

clean-all: clean clean-ipc
	@echo "Full cleanup done"

# Convenience alias: remove build + session PID files
dist-clean: clean-all
	@rm -f $(CONSUMER_PID_FILE) $(PRODUCER_PIDS_FILE)
	@echo "Dist clean (artifacts + IPC + PID files) done"
