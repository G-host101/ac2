#!/usr/bin/env python3
"""
Android C2 Server - APK Builder
Builds APK using Android SDK command-line tools
Auto-downloads missing tools, platform, and AndroidX libraries
"""

import os
import sys
import subprocess
import shutil
import urllib.request
import zipfile
import glob

def run_cmd(cmd, cwd=None, check=False):
    """Run shell command"""
    result = subprocess.run(cmd, shell=True, capture_output=True, text=True, cwd=cwd)
    if check and result.returncode != 0:
        print(f"[!] Command failed: {cmd}")
        print(result.stderr[-500:] if result.stderr else "")
    return result

def download_file(url, dest):
    """Download file with progress"""
    if os.path.isfile(dest):
        return True
    print(f"[*] Downloading {os.path.basename(dest)}...")
    try:
        urllib.request.urlretrieve(url, dest)
        return True
    except Exception as e:
        print(f"[!] Download failed: {e}")
        return False

def setup_android_sdk():
    """Ensure Android SDK is installed with all tools"""
    sdk_dir = os.path.expanduser("~/Android/Sdk")
    os.makedirs(sdk_dir, exist_ok=True)

    cmdline_dir = os.path.join(sdk_dir, "cmdline-tools", "latest")
    if not os.path.isdir(cmdline_dir):
        print("[*] Downloading Android SDK command line tools...")
        tmp_dir = "/tmp/android-sdk-setup"
        os.makedirs(tmp_dir, exist_ok=True)

        zip_path = os.path.join(tmp_dir, "cmdline-tools.zip")
        if not download_file(
            "https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip",
            zip_path
        ):
            return None

        with zipfile.ZipFile(zip_path, 'r') as z:
            z.extractall(tmp_dir)

        os.makedirs(cmdline_dir, exist_ok=True)
        extracted = os.path.join(tmp_dir, "cmdline-tools")
        for item in os.listdir(extracted):
            shutil.move(os.path.join(extracted, item), cmdline_dir)

        os.remove(zip_path)
        print("[+] Command line tools installed")

    sdkmanager = os.path.join(cmdline_dir, "bin", "sdkmanager")
    if os.path.isfile(sdkmanager):
        bt_dir = os.path.join(sdk_dir, "build-tools", "34.0.0")
        platform_dir = os.path.join(sdk_dir, "platforms", "android-34")

        if not os.path.isdir(bt_dir) or not os.path.isdir(platform_dir):
            print("[*] Installing build-tools and platform via sdkmanager...")
            run_cmd(f'yes | "{sdkmanager}" --licenses', check=False)
            run_cmd(f'"{sdkmanager}" --sdk_root="{sdk_dir}" "build-tools;34.0.0" "platforms;android-34"', check=False)

    return sdk_dir

def download_androidx_libs(build_dir):
    """Download required AndroidX libraries"""
    libs_dir = os.path.join(build_dir, "libs")
    os.makedirs(libs_dir, exist_ok=True)

    print("[*] Downloading AndroidX libraries...")

    # List of JARs to download directly
    jars = [
        ("https://repo1.maven.org/maven2/androidx/annotation/annotation/1.7.0/annotation-1.7.0.jar", "annotation-1.7.0.jar"),
        ("https://repo1.maven.org/maven2/androidx/collection/collection/1.3.0/collection-1.3.0.jar", "collection-1.3.0.jar"),
        ("https://repo1.maven.org/maven2/androidx/lifecycle/lifecycle-common/2.7.0/lifecycle-common-2.7.0.jar", "lifecycle-common-2.7.0.jar"),
        ("https://repo1.maven.org/maven2/org/jetbrains/kotlin/kotlin-stdlib/1.9.22/kotlin-stdlib-1.9.22.jar", "kotlin-stdlib-1.9.22.jar"),
        ("https://repo1.maven.org/maven2/androidx/core/core/1.12.0/core-1.12.0.aar", "core-1.12.0.aar"),
        ("https://repo1.maven.org/maven2/androidx/appcompat/appcompat/1.6.1/appcompat-1.6.1.aar", "appcompat-1.6.1.aar"),
    ]

    for url, filename in jars:
        dest = os.path.join(libs_dir, filename)
        download_file(url, dest)

    # Extract classes.jar from AAR files
    for aar_name in ["core-1.12.0.aar", "appcompat-1.6.1.aar"]:
        aar_path = os.path.join(libs_dir, aar_name)
        jar_name = aar_name.replace(".aar", ".jar")
        jar_path = os.path.join(libs_dir, jar_name)

        if not os.path.isfile(jar_path) and os.path.isfile(aar_path):
            with zipfile.ZipFile(aar_path, 'r') as z:
                if 'classes.jar' in z.namelist():
                    z.extract('classes.jar', libs_dir)
                    os.rename(os.path.join(libs_dir, 'classes.jar'), jar_path)
                    print(f"[+] Extracted {jar_name}")

    # Build classpath
    jar_files = []
    for f in os.listdir(libs_dir):
        if f.endswith('.jar'):
            jar_files.append(os.path.join(libs_dir, f))

    return ':'.join(jar_files) if jar_files else None

def find_tools(sdk_dir):
    """Find all required build tools"""
    bt_dir = os.path.join(sdk_dir, "build-tools", "34.0.0")

    tools = {}
    for name in ["aapt2", "aapt", "zipalign", "apksigner", "d8", "dx"]:
        path = os.path.join(bt_dir, name)
        if os.path.isfile(path):
            tools[name] = path

    # Fallback to PATH
    for name in ["aapt2", "aapt", "zipalign", "apksigner", "d8", "dx"]:
        if name not in tools:
            result = run_cmd(f"which {name}")
            if result.stdout.strip():
                tools[name] = result.stdout.strip()

    return tools

def find_platform(sdk_dir):
    """Find android.jar"""
    for api in ["android-34", "android-33", "android-32", "android-31"]:
        jar = os.path.join(sdk_dir, "platforms", api, "android.jar")
        if os.path.isfile(jar):
            return jar
    return None

def main():
    print("=" * 60)
    print("  Android C2 Server - APK Builder")
    print("=" * 60)
    print()

    script_dir = os.path.dirname(os.path.abspath(__file__))
    android_dir = os.path.join(script_dir, "android")
    build_dir = os.path.join(android_dir, "build")
    apk_out = os.path.join(script_dir, "app-debug.apk")

    # Get server URL
    print("Enter your C2 server URL:")
    print("  Examples:")
    print("    Same WiFi:       http://192.168.0.183:8080")
    print("    Cloudflare:      https://your-tunnel.trycloudflare.com")
    print("    localhost.run:   https://abc123.lhr.life")
    print()

    server_url = input("Server URL: ").strip().rstrip('/')
    if not server_url:
        print("[!] No URL provided")
        return

    print(f"\n[*] Using server URL: {server_url}")

    # Update MainActivity.java
    main_activity = os.path.join(android_dir, 'app/src/main/java/com/uni/c2/MainActivity.java')
    if os.path.isfile(main_activity):
        with open(main_activity, 'r') as f:
            lines = f.read().split('\n')

        for i, line in enumerate(lines):
            if 'private static final String SERVER_URL' in line:
                indent = len(line) - len(line.lstrip())
                lines[i] = ' ' * indent + f'private static final String SERVER_URL = "{server_url}";'
                print(f"[*] Updated MainActivity.java")
                break

        with open(main_activity, 'w') as f:
            f.write('\n'.join(lines))

    # Setup Android SDK
    print("\n[*] Checking Android SDK...")
    sdk_dir = setup_android_sdk()
    if not sdk_dir:
        print("[!] Failed to setup Android SDK")
        return

    print(f"[*] SDK: {sdk_dir}")

    tools = find_tools(sdk_dir)
    print(f"[*] Found {len(tools)} tools: {', '.join(tools.keys())}")

    platform_jar = find_platform(sdk_dir)
    if not platform_jar:
        print("[!] Platform not found")
        return
    print(f"[*] Platform: {platform_jar}")

    for critical in ["aapt2", "zipalign", "apksigner"]:
        if critical not in tools:
            print(f"[!] Missing critical tool: {critical}")
            return

    # Download AndroidX libs
    androidx_cp = download_androidx_libs(build_dir)

    # Build full classpath
    if androidx_cp:
        full_cp = f"{platform_jar}:{androidx_cp}"
        print("[*] Classpath includes AndroidX libraries")
    else:
        full_cp = platform_jar

    # Clean build dir
    if os.path.isdir(build_dir):
        shutil.rmtree(build_dir)
    os.makedirs(build_dir)
    os.makedirs(os.path.join(build_dir, 'gen'))
    os.makedirs(os.path.join(build_dir, 'classes'))
    os.makedirs(os.path.join(build_dir, 'dex'))

    # Step 1: Compile resources
    print("\n[*] Step 1: Compiling resources...")
    res_dir = os.path.join(android_dir, 'app/src/main/res')
    res_out = os.path.join(build_dir, 'res')
    os.makedirs(res_out, exist_ok=True)

    if os.path.isdir(res_dir):
        run_cmd(f'"{tools["aapt2"]}" compile --dir "{res_dir}" -o "{res_out}"')

    # Step 2: Link resources
    print("[*] Step 2: Linking resources...")
    manifest = os.path.join(android_dir, 'app/src/main/AndroidManifest.xml')
    gen_dir = os.path.join(build_dir, 'gen')
    unsigned_apk = os.path.join(build_dir, 'unsigned.apk')

    result = run_cmd(
        f'"{tools["aapt2"]}" link -I "{platform_jar}" --manifest "{manifest}" '
        f'--min-sdk-version 24 --target-sdk-version 34 '
        f'--version-code 1 --version-name "1.0" '
        f'--java "{gen_dir}" -o "{unsigned_apk}"'
    )

    if not os.path.isfile(unsigned_apk):
        print("[!] Resource linking failed")
        print(result.stderr[-500:] if result.stderr else "")
        return

    # Step 3: Compile Java
    print("[*] Step 3: Compiling Java...")
    java_src = os.path.join(android_dir, 'app/src/main/java')
    java_files = []
    for root, dirs, files in os.walk(java_src):
        for f in files:
            if f.endswith('.java'):
                java_files.append(os.path.join(root, f))

    if not java_files:
        print("[!] No Java files found!")
        return

    cmd = ['javac', '-source', '1.8', '-target', '1.8',
           '-cp', full_cp,
           '-d', os.path.join(build_dir, 'classes')] + java_files

    result = subprocess.run(cmd, capture_output=True, text=True)
    if result.returncode != 0:
        print("[!] Java compilation failed:")
        print(result.stderr[-1000:] if len(result.stderr) > 1000 else result.stderr)
        return

    print("[+] Java compiled successfully")

    # Step 4: Create DEX
    print("[*] Step 4: Creating DEX...")
    classes_dir = os.path.join(build_dir, 'classes')
    dex_dir = os.path.join(build_dir, 'dex')

    if 'd8' in tools:
        run_cmd(f'"{tools["d8"]}" --output "{dex_dir}" "{classes_dir}"')
    elif 'dx' in tools:
        run_cmd(f'"{tools["dx"]}" --dex --output "{os.path.join(dex_dir, "classes.dex")}" "{classes_dir}"')

    dex_file = os.path.join(dex_dir, 'classes.dex')
    if not os.path.isfile(dex_file):
        print("[!] DEX creation failed")
        return

    print("[+] DEX created")

    # Step 5: Package APK
    print("[*] Step 5: Packaging APK...")
    run_cmd(f'zip -u -j "{unsigned_apk}" "{dex_file}"', cwd=dex_dir)

    # Step 6: Align
    print("[*] Step 6: Aligning APK...")
    aligned_apk = os.path.join(build_dir, 'aligned.apk')
    run_cmd(f'"{tools["zipalign"]}" -f -p 4 "{unsigned_apk}" "{aligned_apk}"')

    if not os.path.isfile(aligned_apk):
        shutil.copy2(unsigned_apk, aligned_apk)

    # Step 7: Generate keystore
    print("[*] Step 7: Generating signing key...")
    keystore = os.path.join(build_dir, 'debug.keystore')
    if not os.path.isfile(keystore):
        run_cmd(
            f'keytool -genkeypair -keystore "{keystore}" -alias androiddebugkey '
            f'-keyalg RSA -keysize 2048 -validity 10000 '
            f'-dname "CN=Android Debug,O=Android,C=US" '
            f'-storepass android -keypass android'
        )

    # Step 8: Sign
    print("[*] Step 8: Signing APK...")
    result = run_cmd(
        f'"{tools["apksigner"]}" sign --ks "{keystore}" '
        f'--ks-key-alias androiddebugkey '
        f'--ks-pass pass:android --key-pass pass:android '
        f'--out "{apk_out}" "{aligned_apk}"'
    )

    if os.path.isfile(apk_out):
        size = os.path.getsize(apk_out) / 1024
        print()
        print("=" * 60)
        print("  APK BUILT SUCCESSFULLY!")
        print("=" * 60)
        print(f"  File:  {apk_out}")
        print(f"  Size:  {size:.1f} KB")
        print(f"  URL:   {server_url}")
        print("=" * 60)
        print()
        print("  Next steps:")
        print("    1. Copy to phone SD card")
        print("    2. Install (enable Unknown Sources)")
        print("    3. Grant ALL permissions")
        print()
    else:
        print("[!] Signing failed")
        print(result.stderr if result else "")

if __name__ == '__main__':
    try:
        main()
    except KeyboardInterrupt:
        print("\n[!] Cancelled")
        sys.exit(1)
    except Exception as e:
        print(f"\n[!] Error: {e}")
        import traceback
        traceback.print_exc()
