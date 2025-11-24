#!/bin/bash


set -e  # Exit on error

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUFFER_SIZE=${1:-40}  # Default 40, or use first argument

# Producer configurations: "COMMODITY MEAN SIGMA SLEEP_MS"
PRODUCERS=(
    "GOLD 1820.0 10.0 200"
    "SILVER 24.0 1.0 250"
    "COPPER 100.0 3.0 220"
    "CRUDEOIL 80.0 5.0 300"
    "NATURALGAS 7.1 0.5 200"
    # Uncomment to add more:
    "ALUMINIUM 50.0 2.0 180"
    "NICKEL 25.0 1.5 240"
    "LEAD 30.0 1.8 260"
    "ZINC 35.0 2.2 210"
    "MENTHAOIL 120.0 8.0 280"
    "COTTON 90.0 5.0 230"
)

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

print_header() {
    echo ""
    echo -e "${CYAN}╔════════════════════════════════════════════════════════╗${NC}"
    echo -e "${CYAN}║${NC}  $1                                               ║${CYAN}║${NC}"
    echo -e "${CYAN}╚════════════════════════════════════════════════════════╝${NC}"
    echo ""
}

print_success() {
    echo -e "${GREEN}✓${NC} $1"
}

print_error() {
    echo -e "${RED}✗${NC} $1"
}

print_info() {
    echo -e "${BLUE}→${NC} $1"
}

detect_terminal() {
    if command -v gnome-terminal &> /dev/null; then
        echo "gnome-terminal"
    elif command -v xterm &> /dev/null; then
        echo "xterm"
    elif command -v konsole &> /dev/null; then
        echo "konsole"
    elif command -v xfce4-terminal &> /dev/null; then
        echo "xfce4-terminal"
    elif command -v mate-terminal &> /dev/null; then
        echo "mate-terminal"
    elif command -v terminator &> /dev/null; then
        echo "terminator"
    elif command -v kitty &> /dev/null; then
        echo "kitty"
    elif command -v alacritty &> /dev/null; then
        echo "alacritty"
    else
        echo "none"
    fi
}

launch_terminal() {
    local title="$1"
    local cmd="$2"
    local terminal="$3"
    
    case "$terminal" in
        gnome-terminal)
            gnome-terminal --title="$title" --hide-menubar -- bash -c "$cmd; echo ''; echo 'Process ended. Press Enter to close...'; read" 2>/dev/null &
            ;;
        xterm)
            xterm -T "$title" -hold -e bash -c "$cmd" &
            ;;
        konsole)
            konsole --new-tab -p tabtitle="$title" -e bash -c "$cmd; echo ''; echo 'Process ended. Press Enter to close...'; read" &
            ;;
        xfce4-terminal)
            xfce4-terminal --title="$title" --hold -e "bash -c '$cmd'" &
            ;;
        mate-terminal)
            mate-terminal --title="$title" -e "bash -c '$cmd; echo; echo Process ended. Press Enter to close...; read'" &
            ;;
        terminator)
            terminator -T "$title" -e "bash -c '$cmd; echo; echo Process ended. Press Enter to close...; read'" &
            ;;
        kitty)
            kitty --title="$title" -e bash -c "$cmd; echo ''; echo 'Process ended. Press Enter to close...'; read" &
            ;;
        alacritty)
            alacritty -t "$title" -e bash -c "$cmd; echo ''; echo 'Process ended. Press Enter to close...'; read" &
            ;;
        *)
            print_error "Unknown terminal: $terminal"
            return 1
            ;;
    esac
}

print_header " Producer-Consumer System Launcher"

# Check if executables exist
if [ ! -f "$SCRIPT_DIR/bin/consumer" ] || [ ! -f "$SCRIPT_DIR/bin/producer" ]; then
    print_error "Executables not found!"
    echo ""
    echo "Please build the project first:"
    echo "  cd $SCRIPT_DIR"
    echo "  make"
    echo ""
    exit 1
fi

# Detect terminal
TERMINAL=$(detect_terminal)

if [ "$TERMINAL" = "none" ]; then
    print_error "No supported terminal emulator found!"
    echo ""
    echo "Please install one of:"
    echo "  • Ubuntu/Debian: sudo apt install gnome-terminal"
    echo "  • Fedora:        sudo dnf install gnome-terminal"
    echo "  • Arch:          sudo pacman -S xterm"
    echo "  • Universal:     sudo apt install xterm"
    echo ""
    exit 1
fi

print_success "Terminal detected: $TERMINAL"
print_success "Buffer size: $BUFFER_SIZE"
print_success "Producers: ${#PRODUCERS[@]}"

echo ""
print_info "Cleaning old IPC resources..."
ipcrm -a 2>/dev/null || true
sleep 0.5
print_success "IPC cleaned"

echo ""
print_info "Launching Consumer..."

CONSUMER_CMD="cd '$SCRIPT_DIR' && ./bin/consumer $BUFFER_SIZE"
launch_terminal "Consumer (Buffer=$BUFFER_SIZE)" "$CONSUMER_CMD" "$TERMINAL"

if [ $? -eq 0 ]; then
    print_success "Consumer terminal opened"
else
    print_error "Failed to launch consumer"
    exit 1
fi

# Wait for consumer to initialize
print_info "Waiting for consumer to initialize (3 seconds)"
sleep 3

echo ""
print_info "Launching Producers..."

PRODUCER_COUNT=0
for config in "${PRODUCERS[@]}"; do
    # Parse configuration
    read -r COMMODITY MEAN SIGMA SLEEP <<< "$config"
    
    PRODUCER_COUNT=$((PRODUCER_COUNT + 1))
    
    print_info "Starting $COMMODITY (mean=$MEAN, σ=$SIGMA, sleep=${SLEEP}ms)"
    
    PRODUCER_CMD="cd '$SCRIPT_DIR' && ./bin/producer $COMMODITY $MEAN $SIGMA $SLEEP $BUFFER_SIZE"
    launch_terminal "Producer: $COMMODITY" "$PRODUCER_CMD" "$TERMINAL"
    
    if [ $? -eq 0 ]; then
        print_success "$COMMODITY terminal opened"
    else
        print_error "Failed to launch $COMMODITY"
    fi
    
    # Small delay between launches
    sleep 0.3
done

echo ""
print_header " System Launched Successfully!"

echo -e "${GREEN}Terminals Opened:${NC}"
echo "  • Consumer: 1 terminal"
echo "  • Producers: $PRODUCER_COUNT terminals"
echo "  • Total: $((PRODUCER_COUNT + 1)) terminals"
echo ""

echo -e "${YELLOW}How to Stop:${NC}"
echo "  1. Go to Consumer terminal"
echo "  2. Press Ctrl+C"
echo "  3. All producers will auto-exit within 5 seconds"
echo ""
echo "  OR run: pkill -f 'bin/consumer|bin/producer'"
echo ""

echo -e "${CYAN}Useful Commands:${NC}"
echo "  • Check IPC status:     ipcs -m && ipcs -s"
echo "  • Clean IPC manually:   ipcrm -a"
echo "  • View processes:       ps aux | grep -E 'consumer|producer'"
echo ""

echo -e "${BLUE}Monitor Mode:${NC}"
echo "Press Enter to exit this script (terminals will keep running)"
echo "Or press Ctrl+C to stop everything"
echo ""

# Trap Ctrl+C to cleanup
trap 'echo ""; echo "Stopping all processes..."; pkill -INT -f "bin/consumer"; pkill -INT -f "bin/producer"; sleep 2; echo "Cleanup complete"; exit 0' INT

read -p "Press Enter to exit launcher (terminals stay open)..."

echo ""
print_success "Launcher exited. Terminals are still running."
echo ""