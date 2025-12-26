#!/bin/sh
# OpenWrt Internet Connection LED Monitor
# Uses POSIX sh for maximum compatibility with busybox

# LED paths
LED_RED="/sys/class/leds/LED0_Red"
LED_GREEN="/sys/class/leds/LED0_Green"
LED_BLUE="/sys/class/leds/LED0_Blue"

# Configuration
CHECK_INTERVAL=30
TEST_URLS="https://www.google.com https://1.1.1.1 https://www.cloudflare.com"
DEBUG=0  # Set to 1 to enable debug logging

# Color thresholds (milliseconds) - adjust these to your preference
EXCELLENT_MAX=250    # 0-250ms: Pure green
GOOD_MAX=500         # 250-500ms: Green → Yellow
MEDIUM_MAX=1000      # 500-1000ms: Yellow → Orange
# 1000ms+: Orange → Red

# Error codes (instead of magic numbers)
readonly ERR_NO_CONN=888888

# Debug logging helper
debug_log() {
    if [ "$DEBUG" -eq 1 ]; then
        echo "[DEBUG] $*" >&2
        logger "Internet LED DEBUG: $*"
    fi
}

# Find WAN interface automatically
get_wan_interface() {
    # Method 1: Check default route
    ip route | grep default | head -1 | awk '{print $5}'
}

# Validate LED paths exist and are writable
validate_leds() {
    local all_exist=0
    for led in "$LED_RED" "$LED_GREEN" "$LED_BLUE"; do
        if [ ! -d "$led" ]; then
            logger "ERROR: Internet LED: LED path $led not found"
            all_exist=1
        elif [ ! -w "$led/brightness" ]; then
            logger "ERROR: Internet LED: LED brightness file $led/brightness not writable"
            all_exist=1
        elif [ ! -w "$led/trigger" ]; then
            logger "ERROR: Internet LED: LED trigger file $led/trigger not writable"
            all_exist=1
        fi
    done
    return $all_exist
}

# Cleanup on exit
cleanup() {
    logger "Internet Connection LED Monitor stopped - resetting LEDs"
    echo none > "$LED_RED/trigger" 2>/dev/null
    echo none > "$LED_GREEN/trigger" 2>/dev/null
    echo none > "$LED_BLUE/trigger" 2>/dev/null
    echo 0 > "$LED_RED/brightness" 2>/dev/null
    echo 0 > "$LED_GREEN/brightness" 2>/dev/null
    echo 0 > "$LED_BLUE/brightness" 2>/dev/null
}
trap cleanup EXIT INT TERM

# Function to set RGB color with optional always-on mode
set_netdev_trigger() {
    local red=$1
    local green=$2
    local blue=$3
    local always_on=$4  # If "1", use solid color (no netdev trigger)

    # Get WAN interface and log if changed
    local wan_iface
    wan_iface=$(get_wan_interface)

    if [ -z "$wan_iface" ]; then
        wan_iface="eth0"  # Fallback
    fi

    # Only log if interface changed (reduce log noise)
    if [ "$wan_iface" != "$LAST_WAN_IFACE" ]; then
        logger "Internet LED: Using interface $wan_iface"
        LAST_WAN_IFACE="$wan_iface"
    fi

    # Track if any LED operation fails
    local led_failure=0

    if [ "$always_on" = "1" ]; then
        # === ALWAYS-ON MODE (solid color) ===
        # Set trigger to none first, then brightness
        
        # RED
        if [ "$red" -gt 0 ]; then
            if ! echo none > "$LED_RED/trigger" 2>/dev/null; then
                logger "ERROR: Internet LED: Failed to set RED trigger"
                led_failure=1
            fi
            if ! echo "$red" > "$LED_RED/brightness" 2>/dev/null; then
                logger "ERROR: Internet LED: Failed to set RED brightness"
                led_failure=1
            fi
        else
            echo none > "$LED_RED/trigger" 2>/dev/null
            echo 0 > "$LED_RED/brightness" 2>/dev/null
        fi

        # GREEN
        if [ "$green" -gt 0 ]; then
            if ! echo none > "$LED_GREEN/trigger" 2>/dev/null; then
                logger "ERROR: Internet LED: Failed to set GREEN trigger"
                led_failure=1
            fi
            if ! echo "$green" > "$LED_GREEN/brightness" 2>/dev/null; then
                logger "ERROR: Internet LED: Failed to set GREEN brightness"
                led_failure=1
            fi
        else
            echo none > "$LED_GREEN/trigger" 2>/dev/null
            echo 0 > "$LED_GREEN/brightness" 2>/dev/null
        fi

        # BLUE
        if [ "$blue" -gt 0 ]; then
            if ! echo none > "$LED_BLUE/trigger" 2>/dev/null; then
                logger "ERROR: Internet LED: Failed to set BLUE trigger"
                led_failure=1
            fi
            if ! echo "$blue" > "$LED_BLUE/brightness" 2>/dev/null; then
                logger "ERROR: Internet LED: Failed to set BLUE brightness"
                led_failure=1
            fi
        else
            echo none > "$LED_BLUE/trigger" 2>/dev/null
            echo 0 > "$LED_BLUE/brightness" 2>/dev/null
        fi
    else
        # === NETDEV MODE (blinking) ===
        # Strategy: Set all brightnesses FIRST, then enable triggers simultaneously
        # This prevents color flickering during blink transitions
        
        # Step 1: Disable all triggers and set brightnesses
        echo none > "$LED_RED/trigger" 2>/dev/null
        echo none > "$LED_GREEN/trigger" 2>/dev/null
        echo none > "$LED_BLUE/trigger" 2>/dev/null
        
        if [ "$red" -gt 0 ]; then
            if ! echo "$red" > "$LED_RED/brightness" 2>/dev/null; then
                logger "ERROR: Internet LED: Failed to set RED brightness"
                led_failure=1
            fi
        else
            echo 0 > "$LED_RED/brightness" 2>/dev/null
        fi
        
        if [ "$green" -gt 0 ]; then
            if ! echo "$green" > "$LED_GREEN/brightness" 2>/dev/null; then
                logger "ERROR: Internet LED: Failed to set GREEN brightness"
                led_failure=1
            fi
        else
            echo 0 > "$LED_GREEN/brightness" 2>/dev/null
        fi
        
        if [ "$blue" -gt 0 ]; then
            if ! echo "$blue" > "$LED_BLUE/brightness" 2>/dev/null; then
                logger "ERROR: Internet LED: Failed to set BLUE brightness"
                led_failure=1
            fi
        else
            echo 0 > "$LED_BLUE/brightness" 2>/dev/null
        fi
        
        # Step 2: Now enable netdev triggers for all active LEDs
        # RED
        if [ "$red" -gt 0 ]; then
            if ! echo netdev > "$LED_RED/trigger" 2>/dev/null; then
                logger "ERROR: Internet LED: Failed to set RED trigger"
                led_failure=1
            fi
            echo "$wan_iface" > "$LED_RED/device_name" 2>/dev/null
            echo 1 > "$LED_RED/link" 2>/dev/null
            echo 1 > "$LED_RED/tx" 2>/dev/null
            echo 1 > "$LED_RED/rx" 2>/dev/null
        fi
        
        # GREEN
        if [ "$green" -gt 0 ]; then
            if ! echo netdev > "$LED_GREEN/trigger" 2>/dev/null; then
                logger "ERROR: Internet LED: Failed to set GREEN trigger"
                led_failure=1
            fi
            echo "$wan_iface" > "$LED_GREEN/device_name" 2>/dev/null
            echo 1 > "$LED_GREEN/link" 2>/dev/null
            echo 1 > "$LED_GREEN/tx" 2>/dev/null
            echo 1 > "$LED_GREEN/rx" 2>/dev/null
        fi
        
        # BLUE
        if [ "$blue" -gt 0 ]; then
            if ! echo netdev > "$LED_BLUE/trigger" 2>/dev/null; then
                logger "ERROR: Internet LED: Failed to set BLUE trigger"
                led_failure=1
            fi
            echo "$wan_iface" > "$LED_BLUE/device_name" 2>/dev/null
            echo 1 > "$LED_BLUE/link" 2>/dev/null
            echo 1 > "$LED_BLUE/tx" 2>/dev/null
            echo 1 > "$LED_BLUE/rx" 2>/dev/null
        fi
    fi

    # Return failure status
    return $led_failure
}

# Function to measure internet connection latency
get_internet_latency() {
    debug_log "Testing internet connectivity..."

    # Try multiple test URLs in case one is blocked
    local url_count=0
    for test_url in $TEST_URLS; do
        url_count=$((url_count + 1))
        debug_log "Testing URL #$url_count: $test_url"
        
        # Use curl's built-in timing (more reliable than date +%s%N)
        debug_log "Attempting curl to $test_url..."
        local curl_output
        curl_output=$(curl -s -o /dev/null -w "%{http_code}:%{time_total}" --max-time 5 "$test_url" 2>/dev/null)
        
        if [ -n "$curl_output" ]; then
            local http_code="${curl_output%%:*}"
            local time_seconds="${curl_output##*:}"
            
            debug_log "Curl returned HTTP code: $http_code, time: ${time_seconds}s"
            
            if echo "$http_code" | grep -qE "^(2[0-9]{2}|3[0-9]{2})$"; then
                # Convert seconds to milliseconds (multiply by 1000)
                # Handle decimal: 0.123 -> 123ms
                local latency
                if echo "$time_seconds" | grep -q '\.'; then
                    # Has decimal point - convert properly
                    local int_part="${time_seconds%%.*}"
                    local dec_part="${time_seconds##*.}"
                    # Pad decimal to 3 digits and truncate
                    dec_part="${dec_part}000"
                    dec_part="${dec_part:0:3}"
                    latency=$((int_part * 1000 + dec_part))
                else
                    # No decimal, just multiply
                    latency=$((time_seconds * 1000))
                fi
                
                # Ensure minimum latency of 1ms
                if [ "$latency" -eq 0 ]; then
                    latency=1
                fi
                
                debug_log "Curl latency calculated: ${latency}ms"
                
                # Validate latency is reasonable (1-30000ms)
                if [ "$latency" -ge 1 ] && [ "$latency" -lt 30000 ]; then
                    debug_log "SUCCESS: Valid latency ${latency}ms via curl to $test_url"
                    echo "$latency"
                    return
                else
                debug_log "WARNING: Latency ${latency}ms out of range, discarding"
            fi
        fi
        fi

        # Curl failed, try wget (note: only second-level precision, less accurate)
        debug_log "Curl failed, attempting wget to $test_url..."
        local wget_start wget_end
        wget_start=$(date +%s)
        if wget -q -O /dev/null --timeout=5 "$test_url" 2>/dev/null; then
            wget_end=$(date +%s)
            local latency=$(( (wget_end - wget_start) * 1000 ))
            
            # Ensure minimum latency of 1ms
            if [ "$latency" -eq 0 ]; then
                latency=1
            fi
            
            debug_log "Wget latency calculated: ${latency}ms (second-level precision only)"
            
            if [ "$latency" -ge 1 ] && [ "$latency" -lt 30000 ]; then
                debug_log "SUCCESS: Valid latency ${latency}ms via wget to $test_url"
                echo "$latency"
                return
            else
                debug_log "WARNING: Latency ${latency}ms out of range, discarding"
            fi
        else
            debug_log "Wget also failed for $test_url"
        fi
    done

    # All connection methods failed
    debug_log "ERROR: All test URLs failed, no internet connection"
    echo "$ERR_NO_CONN"
}

# Function to get color based on latency (dynamic gradient)
get_color_for_latency() {
    local latency=$1
    local red=0
    local green=0
    local blue=0

    if [ "$latency" -eq "$ERR_NO_CONN" ]; then
        # No internet connection - Black (very dim RGB, solid always on)
        # Black = Very dim all colors for visibility: RGB(15, 15, 15)
        echo "15 15 15 1"  # Last "1" means always-on mode
        return
    fi

    # Dynamic color gradient based on configured thresholds:
    # 0-EXCELLENT_MAX: Green (0, 250, 0)
    # EXCELLENT_MAX-GOOD_MAX: Green → Yellow (add red)
    # GOOD_MAX-MEDIUM_MAX: Yellow → Orange (reduce green)
    # MEDIUM_MAX+: Orange → Red (reduce green to minimum)
    
    if [ "$latency" -le "$EXCELLENT_MAX" ]; then
        # Pure green for excellent latency
        red=0
        green=250
        blue=0
    elif [ "$latency" -le "$GOOD_MAX" ]; then
        # Green to Yellow: increase red from 0 to 250
        # Formula: red = (latency - EXCELLENT_MAX) * 250 / (GOOD_MAX - EXCELLENT_MAX)
        local range=$((GOOD_MAX - EXCELLENT_MAX))
        red=$(( (latency - EXCELLENT_MAX) * 250 / range ))
        green=250
        blue=0
    elif [ "$latency" -le "$MEDIUM_MAX" ]; then
        # Yellow to Orange: decrease green from 250 to 100
        # Formula: green = 250 - ((latency - GOOD_MAX) * 150 / (MEDIUM_MAX - GOOD_MAX))
        local range=$((MEDIUM_MAX - GOOD_MAX))
        red=250
        green=$(( 250 - ((latency - GOOD_MAX) * 150 / range) ))
        blue=0
    else
        # Orange to Red: decrease green from 100 to 20
        # Formula: green = 100 - ((latency - MEDIUM_MAX) * 80 / 500)
        # Cap at 500ms beyond MEDIUM_MAX for calculation
        local excess=$((latency - MEDIUM_MAX))
        if [ "$excess" -gt 500 ]; then
            excess=500
        fi
        red=250
        green=$(( 100 - (excess * 80 / 500) ))
        if [ "$green" -lt 20 ]; then
            green=20  # Minimum green for visibility
        fi
        blue=0
    fi

    echo "$red $green $blue 0"  # Last "0" means netdev blinking mode
}

# Main loop
logger "Internet Connection LED Monitor started"
debug_log "Starting Internet Connection LED Monitor (DEBUG MODE ENABLED)"
debug_log "Configuration: CHECK_INTERVAL=${CHECK_INTERVAL}s"
debug_log "Test URLs: $TEST_URLS"

# Validate LED paths before starting
debug_log "Validating LED paths..."
if ! validate_leds; then
    logger "ERROR: Internet LED: Some LED paths missing, exiting"
    exit 1
fi
debug_log "LED paths validated successfully"

# Track last WAN interface to reduce log noise
LAST_WAN_IFACE=""

# Track last color to avoid unnecessary updates (reduces flicker)
LAST_RED=0
LAST_GREEN=0
LAST_BLUE=0
LAST_ALWAYS_ON=0

# Backoff tracking for failed connections (start with CHECK_INTERVAL)
CURRENT_BACKOFF="$CHECK_INTERVAL"

while true; do
    debug_log "=== Starting latency check cycle ==="
    
    # Get internet connection latency
    latency=$(get_internet_latency)
    debug_log "Latency result: $latency"
    
    # If no connection, show black (always on)
    if [ "$latency" -eq "$ERR_NO_CONN" ]; then
        debug_log "No internet connection detected, showing BLACK (dim solid)"
    fi
    
    # Implement exponential backoff for connection failures
    if [ "$latency" -eq "$ERR_NO_CONN" ]; then
        # Connection failed, increase backoff
        if [ "$CURRENT_BACKOFF" -lt 60 ]; then
            CURRENT_BACKOFF=$((CURRENT_BACKOFF + 10))
            debug_log "Connection failed, increasing backoff to ${CURRENT_BACKOFF}s"
        fi
    else
        # Connection successful, reset backoff
        if [ "$CURRENT_BACKOFF" -ne "$CHECK_INTERVAL" ]; then
            debug_log "Connection successful, resetting backoff to ${CHECK_INTERVAL}s"
            CURRENT_BACKOFF="$CHECK_INTERVAL"
        fi
    fi

    # Get RGB color for latency
    color=$(get_color_for_latency "$latency")
    read -r red green blue always_on <<EOF
$color
EOF
    debug_log "Color mapping: RGB($red,$green,$blue), always_on=$always_on"

    # Check if color actually changed - skip update if same (prevents flicker)
    if [ "$red" = "$LAST_RED" ] && [ "$green" = "$LAST_GREEN" ] && [ "$blue" = "$LAST_BLUE" ] && [ "$always_on" = "$LAST_ALWAYS_ON" ]; then
        debug_log "Color unchanged, skipping LED update (prevents flicker)"
    else
        debug_log "Color changed from RGB($LAST_RED,$LAST_GREEN,$LAST_BLUE) to RGB($red,$green,$blue)"
        
        # Log status
        if [ "$latency" -eq "$ERR_NO_CONN" ]; then
            logger "Internet LED: No connection (Black solid RGB(15,15,15)) - backoff ${CURRENT_BACKOFF}s"
        else
            logger "Internet LED: Latency ${latency}ms -> RGB($red,$green,$blue)"
        fi

        # Set LED with netdev trigger or always-on
        debug_log "Setting LED colors..."
        if ! set_netdev_trigger "$red" "$green" "$blue" "$always_on"; then
            # LED operation failed - show solid red error state
            logger "ERROR: Internet LED: LED operations failed, switching to error mode"
            debug_log "LED failure detected, showing RED (solid)"
            # Try to show red error state (trigger first, then brightness)
            echo none > "$LED_RED/trigger" 2>/dev/null
            echo 250 > "$LED_RED/brightness" 2>/dev/null
            echo none > "$LED_GREEN/trigger" 2>/dev/null
            echo 0 > "$LED_GREEN/brightness" 2>/dev/null
            echo none > "$LED_BLUE/trigger" 2>/dev/null
            echo 0 > "$LED_BLUE/brightness" 2>/dev/null
        fi
        
        # Remember current color for next iteration
        LAST_RED=$red
        LAST_GREEN=$green
        LAST_BLUE=$blue
        LAST_ALWAYS_ON=$always_on
    fi

    # Use backoff interval for failed connections, normal interval otherwise
    if [ "$latency" -eq "$ERR_NO_CONN" ]; then
        debug_log "Sleeping for ${CURRENT_BACKOFF}s (backoff mode)"
        sleep "$CURRENT_BACKOFF"
    else
        debug_log "Sleeping for ${CHECK_INTERVAL}s (normal mode)"
        sleep "$CHECK_INTERVAL"
    fi
done