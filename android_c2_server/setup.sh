#!/bin/bash
# ============================================================
# Android C2 Server - Complete Setup
# Installs ALL dependencies: Python, Android SDK, Build Tools, Platform
# ============================================================

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo -e "${BLUE}"
echo "╔══════════════════════════════════════════════════════════════╗"
echo "║     Android C2 Server - Complete Setup                     ║"
echo "║     Installing ALL dependencies...                           ║"
echo "╚══════════════════════════════════════════════════════════════╝"
echo -e "${NC}"

# ============================================================
# STEP 1: System Dependencies
# ============================================================
echo -e "${YELLOW}[*] Step 1: Installing system packages...${NC}"
sudo apt-get update -qq

# Python + Java + build essentials
sudo apt-get install -y -qq \
    python3 python3-pip python3-venv \
    default-jdk \
    wget curl unzip zip \
    libstdc++6 \
    2>&1 | tail -5

echo -e "${GREEN}[+] System packages installed${NC}"

# ============================================================
# STEP 2: Python Dependencies
# ============================================================
echo -e "${YELLOW}[*] Step 2: Installing Python packages...${NC}"
cd "$SCRIPT_DIR/server"
pip3 install --break-system-packages -q -r requirements.txt 2>&1 | tail -3
echo -e "${GREEN}[+] Python packages installed${NC}"

# ============================================================
# STEP 3: Android SDK (Command Line Tools)
# ============================================================
echo -e "${YELLOW}[*] Step 3: Setting up Android SDK...${NC}"

SDK_DIR="$HOME/Android/Sdk"
export ANDROID_HOME="$SDK_DIR"
export ANDROID_SDK_ROOT="$SDK_DIR"

# Create SDK directory
mkdir -p "$SDK_DIR"

# Download command line tools if not present
CMDLINE_DIR="$SDK_DIR/cmdline-tools"
if [ ! -d "$CMDLINE_DIR/latest" ]; then
    echo -e "${YELLOW}[*] Downloading Android SDK command line tools...${NC}"
    mkdir -p /tmp/android-sdk-download
    cd /tmp/android-sdk-download

    # Download cmdline-tools
    wget -q --show-progress \
        "https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip" \
        -O cmdline-tools.zip 2>&1 | tail -3

    unzip -q -o cmdline-tools.zip
    mkdir -p "$CMDLINE_DIR/latest"
    mv cmdline-tools/* "$CMDLINE_DIR/latest/" 2>/dev/null || true
    rm -rf cmdline-tools cmdline-tools.zip

    echo -e "${GREEN}[+] Command line tools downloaded${NC}"
fi

# Accept licenses
yes | "$CMDLINE_DIR/latest/bin/sdkmanager" --licenses >/dev/null 2>&1 || true

# Install build-tools and platform
echo -e "${YELLOW}[*] Installing build-tools and platform...${NC}"
"$CMDLINE_DIR/latest/bin/sdkmanager" \
    --sdk_root="$SDK_DIR" \
    "build-tools;34.0.0" \
    "platforms;android-34" \
    2>&1 | grep -v "^$" | tail -10

echo -e "${GREEN}[+] Android SDK ready${NC}"

# ============================================================
# STEP 4: Verify Tools
# ============================================================
echo -e "${YELLOW}[*] Step 4: Verifying build tools...${NC}"

BT_DIR="$SDK_DIR/build-tools/34.0.0"
TOOLS=("aapt2" "aapt" "zipalign" "apksigner" "d8")
ALL_OK=true

for tool in "${TOOLS[@]}"; do
    if [ -f "$BT_DIR/$tool" ]; then
        echo -e "  ${GREEN}✓${NC} $tool"
    else
        echo -e "  ${RED}✗${NC} $tool MISSING"
        ALL_OK=false
    fi
done

if [ "$ALL_OK" = true ]; then
    echo -e "${GREEN}[+] All build tools verified${NC}"
else
    echo -e "${RED}[!] Some tools missing - build may fail${NC}"
fi

# ============================================================
# STEP 5: Add to PATH
# ============================================================
echo -e "${YELLOW}[*] Step 5: Adding to PATH...${NC}"

BASHRC="$HOME/.bashrc"
if ! grep -q "ANDROID_HOME" "$BASHRC" 2>/dev/null; then
    echo "" >> "$BASHRC"
    echo "# Android SDK" >> "$BASHRC"
    echo "export ANDROID_HOME=\$HOME/Android/Sdk" >> "$BASHRC"
    echo "export ANDROID_SDK_ROOT=\$HOME/Android/Sdk" >> "$BASHRC"
    echo "export PATH=\$PATH:\$ANDROID_HOME/build-tools/34.0.0:\$ANDROID_HOME/platform-tools" >> "$BASHRC"
    echo -e "${GREEN}[+] Added to ~/.bashrc${NC}"
else
    echo -e "${YELLOW}[*] PATH already configured${NC}"
fi

# Export for current session
export ANDROID_HOME="$SDK_DIR"
export ANDROID_SDK_ROOT="$SDK_DIR"
export PATH="$PATH:$ANDROID_HOME/build-tools/34.0.0:$ANDROID_HOME/platform-tools"

# ============================================================
# FINAL SUMMARY
# ============================================================
echo ""
echo -e "${GREEN}╔══════════════════════════════════════════════════════════════╗${NC}"
echo -e "${GREEN}║  SETUP COMPLETE!                                             ║${NC}"
echo -e "${GREEN}╚══════════════════════════════════════════════════════════════╝${NC}"
echo ""
echo -e "${BLUE}Android SDK:${NC} $SDK_DIR"
echo -e "${BLUE}Build Tools:${NC} $BT_DIR"
echo -e "${BLUE}Platform:${NC} $SDK_DIR/platforms/android-34"
echo ""
echo -e "${YELLOW}Next steps:${NC}"
echo "  1. Start server:   ./start_server.sh"
echo "  2. Build APK:      python3 build_apk.py"
echo "  3. Or run:         source ~/.bashrc && python3 build_apk.py"
echo ""
echo -e "${GREEN}Done!${NC}"
