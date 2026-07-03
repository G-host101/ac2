#!/bin/bash
# ============================================================
# Android C2 Server - APK Builder (Raw Android Tools)
# Builds APK without Gradle using aapt2, javac, d8, zipalign, apksigner
# ============================================================

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ANDROID_DIR="$SCRIPT_DIR/android"
BUILD_DIR="$ANDROID_DIR/build"
APK_OUT="$SCRIPT_DIR/app-debug.apk"

echo -e "${BLUE}"
echo "╔══════════════════════════════════════════════════════════════╗"
echo "║  Android C2 Server - APK Builder                             ║"
echo "║  Using Raw Android SDK Tools (No Gradle)                   ║"
echo "╚══════════════════════════════════════════════════════════════╝"
echo -e "${NC}"

# Find Android SDK
if [ -z "$ANDROID_HOME" ]; then
    for path in "$HOME/Android/Sdk" "/usr/lib/android-sdk" "/opt/android-sdk" "/opt/Android/Sdk"; do
        if [ -d "$path" ]; then
            export ANDROID_HOME="$path"
            break
        fi
    done
fi

if [ -z "$ANDROID_HOME" ]; then
    echo -e "${YELLOW}[*] Android SDK not found. Installing...${NC}"
    sudo apt-get update -qq
    sudo apt-get install -y -qq android-sdk
    if [ -d "/usr/lib/android-sdk" ]; then
        export ANDROID_HOME="/usr/lib/android-sdk"
    fi
fi

if [ -z "$ANDROID_HOME" ] || [ ! -d "$ANDROID_HOME" ]; then
    echo -e "${RED}[!] Android SDK not found!${NC}"
    echo "    Please install Android SDK or set ANDROID_HOME"
    exit 1
fi

echo -e "${GREEN}[+] Android SDK: $ANDROID_HOME${NC}"

# Find build tools version
BUILD_TOOLS=""
for ver in "36.0.0" "35.0.0" "34.0.0" "33.0.2" "33.0.0" "32.0.0" "31.0.0" "30.0.3"; do
    if [ -d "$ANDROID_HOME/build-tools/$ver" ]; then
        BUILD_TOOLS="$ver"
        break
    fi
done

if [ -z "$BUILD_TOOLS" ]; then
    echo -e "${YELLOW}[*] Build tools not found. Installing...${NC}"
    # Try to find sdkmanager
    SDKMANAGER=""
    for path in "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" "$ANDROID_HOME/cmdline-tools/bin/sdkmanager" "$ANDROID_HOME/tools/bin/sdkmanager"; do
        if [ -f "$path" ]; then
            SDKMANAGER="$path"
            break
        fi
    done

    if [ -n "$SDKMANAGER" ]; then
        yes | "$SDKMANAGER" --licenses >/dev/null 2>&1 || true
        "$SDKMANAGER" "build-tools;34.0.0" "platforms;android-34" >/dev/null 2>&1 || true
        BUILD_TOOLS="34.0.0"
    else
        echo -e "${RED}[!] sdkmanager not found. Please install Android build-tools${NC}"
        exit 1
    fi
fi

echo -e "${GREEN}[+] Build Tools: $BUILD_TOOLS${NC}"

# Set tool paths
AAPT2="$ANDROID_HOME/build-tools/$BUILD_TOOLS/aapt2"
ZIPALIGN="$ANDROID_HOME/build-tools/$BUILD_TOOLS/zipalign"
APKSIGNER="$ANDROID_HOME/build-tools/$BUILD_TOOLS/apksigner"
D8="$ANDROID_HOME/build-tools/$BUILD_TOOLS/d8"
DX="$ANDROID_HOME/build-tools/$BUILD_TOOLS/dx"
PLATFORM="$ANDROID_HOME/platforms/android-34/android.jar"

# Fallback to android-33 if 34 not found
if [ ! -f "$PLATFORM" ]; then
    PLATFORM="$ANDROID_HOME/platforms/android-33/android.jar"
fi
if [ ! -f "$PLATFORM" ]; then
    PLATFORM="$ANDROID_HOME/platforms/android-32/android.jar"
fi
if [ ! -f "$PLATFORM" ]; then
    PLATFORM="$ANDROID_HOME/platforms/android-31/android.jar"
fi

echo -e "${GREEN}[+] Platform: $(basename $(dirname $PLATFORM))${NC}"

# Check tools exist
for tool in "$AAPT2" "$ZIPALIGN" "$APKSIGNER"; do
    if [ ! -f "$tool" ]; then
        echo -e "${RED}[!] Missing tool: $tool${NC}"
        exit 1
    fi
done

# Clean and create build directory
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"
mkdir -p "$BUILD_DIR/gen"
mkdir -p "$BUILD_DIR/classes"
mkdir -p "$BUILD_DIR/dex"
mkdir -p "$BUILD_DIR/apk"

echo -e "${YELLOW}[*] Step 1: Compiling resources with aapt2...${NC}"

# Compile resources
if [ -d "$ANDROID_DIR/app/src/main/res" ]; then
    "$AAPT2" compile --dir "$ANDROID_DIR/app/src/main/res" -o "$BUILD_DIR/res/" 2>/dev/null || true
fi

echo -e "${YELLOW}[*] Step 2: Linking resources...${NC}"

# Link resources and generate R.java
"$AAPT2" link \
    -I "$PLATFORM" \
    --manifest "$ANDROID_DIR/app/src/main/AndroidManifest.xml" \
    --min-sdk-version 24 \
    --target-sdk-version 34 \
    --version-code 1 \
    --version-name "1.0" \
    --java "$BUILD_DIR/gen" \
    -o "$BUILD_DIR/unsigned.apk" \
    2>/dev/null || {
    echo -e "${YELLOW}[*] aapt2 link failed, trying aapt...${NC}"
    AAPT="$ANDROID_HOME/build-tools/$BUILD_TOOLS/aapt"
    "$AAPT" package -f -m \
        -J "$BUILD_DIR/gen" \
        -M "$ANDROID_DIR/app/src/main/AndroidManifest.xml" \
        -I "$PLATFORM" \
        -o "$BUILD_DIR/unsigned.apk" 2>/dev/null || true
}

echo -e "${YELLOW}[*] Step 3: Compiling Java sources...${NC}"

# Find all Java files
JAVA_FILES=$(find "$ANDROID_DIR/app/src/main/java" -name "*.java" 2>/dev/null)
if [ -z "$JAVA_FILES" ]; then
    echo -e "${RED}[!] No Java files found!${NC}"
    exit 1
fi

# Compile Java
javac -source 1.8 -target 1.8 \
    -bootclasspath "$PLATFORM" \
    -d "$BUILD_DIR/classes" \
    $JAVA_FILES 2>&1

if [ $? -ne 0 ]; then
    echo -e "${RED}[!] Java compilation failed${NC}"
    exit 1
fi

echo -e "${GREEN}[+] Java compiled successfully${NC}"

echo -e "${YELLOW}[*] Step 4: Converting to DEX...${NC}"

# Convert to DEX using d8 or dx
if [ -f "$D8" ]; then
    "$D8" --output "$BUILD_DIR/dex/" "$BUILD_DIR/classes/" 2>&1 || {
        echo -e "${YELLOW}[*] d8 failed, trying dx...${NC}"
        "$DX" --dex --output="$BUILD_DIR/dex/classes.dex" "$BUILD_DIR/classes/" 2>&1
    }
else
    "$DX" --dex --output="$BUILD_DIR/dex/classes.dex" "$BUILD_DIR/classes/" 2>&1
fi

if [ ! -f "$BUILD_DIR/dex/classes.dex" ]; then
    echo -e "${RED}[!] DEX creation failed${NC}"
    exit 1
fi

echo -e "${GREEN}[+] DEX created${NC}"

echo -e "${YELLOW}[*] Step 5: Packaging APK...${NC}"

# Create APK with aapt
AAPT="$ANDROID_HOME/build-tools/$BUILD_TOOLS/aapt"
if [ -f "$AAPT" ]; then
    "$AAPT" package -f \
        -M "$ANDROID_DIR/app/src/main/AndroidManifest.xml" \
        -I "$PLATFORM" \
        -F "$BUILD_DIR/unsigned.apk" \
        "$BUILD_DIR/dex/" 2>/dev/null || true
fi

# Add classes.dex to APK
if [ -f "$BUILD_DIR/unsigned.apk" ]; then
    cd "$BUILD_DIR/dex"
    zip -u "$BUILD_DIR/unsigned.apk" classes.dex 2>/dev/null || true
    cd "$SCRIPT_DIR"
fi

echo -e "${YELLOW}[*] Step 6: Aligning APK...${NC}"

# Align APK
"$ZIPALIGN" -f -p 4 "$BUILD_DIR/unsigned.apk" "$BUILD_DIR/aligned.apk" 2>/dev/null || {
    cp "$BUILD_DIR/unsigned.apk" "$BUILD_DIR/aligned.apk"
}

echo -e "${YELLOW}[*] Step 7: Generating signing key...${NC}"

# Generate debug keystore if not exists
KEYSTORE="$BUILD_DIR/debug.keystore"
if [ ! -f "$KEYSTORE" ]; then
    keytool -genkeypair \
        -keystore "$KEYSTORE" \
        -alias androiddebugkey \
        -keyalg RSA \
        -keysize 2048 \
        -validity 10000 \
        -dname "CN=Android Debug,O=Android,C=US" \
        -storepass android \
        -keypass android 2>&1
fi

echo -e "${YELLOW}[*] Step 8: Signing APK...${NC}"

# Sign APK
"$APKSIGNER" sign \
    --ks "$KEYSTORE" \
    --ks-key-alias androiddebugkey \
    --ks-pass pass:android \
    --key-pass pass:android \
    --out "$APK_OUT" \
    "$BUILD_DIR/aligned.apk" 2>&1

if [ $? -eq 0 ] && [ -f "$APK_OUT" ]; then
    SIZE=$(ls -lh "$APK_OUT" | awk '{print $5}')
    echo ""
    echo -e "${GREEN}╔══════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${GREEN}║  APK BUILT SUCCESSFULLY!                                     ║${NC}"
    echo -e "${GREEN}╚══════════════════════════════════════════════════════════════╝${NC}"
    echo ""
    echo -e "${BLUE}  File:${NC} $APK_OUT"
    echo -e "${BLUE}  Size:${NC} $SIZE"
    echo -e "${BLUE}  Signed:${NC} Yes (debug key)"
    echo -e "${BLUE}  Aligned:${NC} Yes"
    echo ""
    echo -e "${YELLOW}  Next steps:${NC}"
    echo "    1. Copy APK to phone SD card"
    echo "    2. Install (enable Unknown Sources)"
    echo "    3. Grant ALL permissions"
    echo ""
else
    echo -e "${RED}[!] APK signing failed${NC}"
    exit 1
fi
