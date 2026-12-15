"""يعدّل ملفات المنصات بعد `flutter create` (الاسم، الصلاحيات، MainActivity)."""
import os
import re
import shutil
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP_NAME = "Print-X"


def patch_android():
    manifest = os.path.join(ROOT, "android/app/src/main/AndroidManifest.xml")
    if not os.path.exists(manifest):
        return
    s = open(manifest, encoding="utf-8").read()
    s = re.sub(r'android:label="[^"]*"', f'android:label="{APP_NAME}"', s, count=1)
    perms = [
        "android.permission.INTERNET",
        "android.permission.ACCESS_NETWORK_STATE",
        "android.permission.ACCESS_WIFI_STATE",
        "android.permission.CHANGE_WIFI_MULTICAST_STATE",
        "android.permission.REQUEST_INSTALL_PACKAGES",
    ]
    block = "".join(
        f'    <uses-permission android:name="{p}"/>\n' for p in perms if p not in s
    )
    s = s.replace("<application", block + "    <application", 1) if block else s
    if "usesCleartextTraffic" not in s:
        s = s.replace("<application", '<application\n        android:usesCleartextTraffic="true"', 1)
    if "android.media.action.IMAGE_CAPTURE" not in s:
        q = (
            "        <intent>\n"
            '            <action android:name="android.media.action.IMAGE_CAPTURE"/>\n'
            "        </intent>\n"
        )
        if "<queries>" in s:
            s = s.replace("<queries>\n", "<queries>\n" + q, 1)
        else:
            s = s.replace("</manifest>", f"    <queries>\n{q}    </queries>\n</manifest>")
    # استقبال الملفات من الواتساب وغيره (مشاركة ← Print-X).
    if "android.intent.action.SEND" not in s:
        share = (
            "            <intent-filter>\n"
            '                <action android:name="android.intent.action.SEND"/>\n'
            '                <category android:name="android.intent.category.DEFAULT"/>\n'
            '                <data android:mimeType="image/*"/>\n'
            '                <data android:mimeType="application/pdf"/>\n'
            "            </intent-filter>\n"
            "            <intent-filter>\n"
            '                <action android:name="android.intent.action.SEND_MULTIPLE"/>\n'
            '                <category android:name="android.intent.category.DEFAULT"/>\n'
            '                <data android:mimeType="image/*"/>\n'
            '                <data android:mimeType="application/pdf"/>\n'
            "            </intent-filter>\n"
        )
        s = s.replace("        </activity>", share + "        </activity>", 1)
    s = s.replace('android:launchMode="singleTop"', 'android:launchMode="singleTask"')
    # فتح الروابط (رابط المطوّر) على أندرويد 11+.
    if "android.intent.action.VIEW" not in s:
        q = (
            "        <intent>\n"
            '            <action android:name="android.intent.action.VIEW"/>\n'
            '            <data android:scheme="https"/>\n'
            "        </intent>\n"
        )
        s = s.replace("<queries>\n", "<queries>\n" + q, 1)
    open(manifest, "w", encoding="utf-8").write(s)

    # بعض المكتبات (استقبال المشاركة) تحتاج compileSdk 37.
    for name in ("build.gradle.kts", "build.gradle"):
        g = os.path.join(ROOT, "android/app", name)
        if os.path.exists(g):
            t = open(g, encoding="utf-8").read()
            t = re.sub(r"compileSdk\s*=\s*flutter\.compileSdkVersion", "compileSdk = 37", t)
            t = re.sub(r"compileSdkVersion\s+flutter\.compileSdkVersion", "compileSdkVersion 37", t)
            # أجهزة الموبايل الحقيقية بس (ARM): يصغّر حجم الـ APK.
            if name.endswith(".kts") and "abiFilters" not in t:
                t = t.replace("    defaultConfig {", "    defaultConfig {\n        ndk { abiFilters += listOf(\"armeabi-v7a\", \"arm64-v8a\") }", 1)
            # مفتاح توقيع ثابت حتى التحديثات تنزل فوگ النسخة القديمة.
            keystore = os.path.join(ROOT, "tool/signing/printx.jks")
            if name.endswith(".kts") and os.path.exists(keystore) and 'create("printx")' not in t:
                signing = (
                    "    signingConfigs {\n"
                    '        create("printx") {\n'
                    '            storeFile = file("../../tool/signing/printx.jks")\n'
                    '            storePassword = System.getenv("PRINTX_KEY_PASSWORD")\n'
                    '            keyAlias = "printx"\n'
                    '            keyPassword = System.getenv("PRINTX_KEY_PASSWORD")\n'
                    "        }\n"
                    "    }\n\n"
                )
                t = t.replace("    buildTypes {", signing + "    buildTypes {", 1)
                t = t.replace('signingConfig = signingConfigs.getByName("debug")',
                              'signingConfig = signingConfigs.getByName("printx")')
                if 'getByName("printx")' not in t:
                    raise SystemExit("signing patch failed: release signingConfig not found")
            open(g, "w", encoding="utf-8").write(t)

    # مكتبات قديمة (مثل onnxruntime) تبني على compileSdk 33: نرفعها كلها لـ 37.
    root_gradle = os.path.join(ROOT, "android/build.gradle.kts")
    if os.path.exists(root_gradle):
        t = open(root_gradle, encoding="utf-8").read()
        if "printx-compileSdk" not in t:
            block = (
                "// printx-compileSdk\n"
                "subprojects {\n"
                "    afterEvaluate {\n"
                "        val ext = extensions.findByName(\"android\")\n"
                "        if (ext is com.android.build.gradle.LibraryExtension) {\n"
                "            ext.compileSdk = 37\n"
                "        }\n"
                "    }\n"
                "}\n\n"
            )
            open(root_gradle, "w", encoding="utf-8").write(block + t)

    kt_dir = os.path.join(ROOT, "android/app/src/main/kotlin/com/printx/print_x")
    os.makedirs(kt_dir, exist_ok=True)
    shutil.copy(os.path.join(ROOT, "tool/MainActivity.kt"), os.path.join(kt_dir, "MainActivity.kt"))
    print("android patched")


def patch_windows():
    main_cpp = os.path.join(ROOT, "windows/runner/main.cpp")
    if not os.path.exists(main_cpp):
        return
    s = open(main_cpp, encoding="utf-8").read()
    s = re.sub(r'window\.Create\(L"[^"]*"', f'window.Create(L"{APP_NAME}"', s)
    s = s.replace("Win32Window::Size size(1280, 720);", "Win32Window::Size size(1180, 820);")
    open(main_cpp, "w", encoding="utf-8").write(s)
    rc = os.path.join(ROOT, "windows/runner/Runner.rc")
    if os.path.exists(rc):
        r = open(rc, encoding="utf-8", errors="ignore").read()
        r = re.sub(r'VALUE "FileDescription", "[^"]*"', f'VALUE "FileDescription", "{APP_NAME}"', r)
        r = re.sub(r'VALUE "ProductName", "[^"]*"', f'VALUE "ProductName", "{APP_NAME}"', r)
        open(rc, "w", encoding="utf-8").write(r)
    print("windows patched")


def patch_web():
    index = os.path.join(ROOT, "web/index.html")
    if not os.path.exists(index):
        return
    s = open(index, encoding="utf-8").read()
    s = re.sub(r"<title>[^<]*</title>", f"<title>{APP_NAME}</title>", s)
    s = s.replace('<html>', '<html lang="ar" dir="rtl">', 1)
    s = re.sub(r'content="print_x"', f'content="{APP_NAME}"', s)
    s = re.sub(r'<meta name="description" content="[^"]*">',
               '<meta name="description" content="Print-X: طباعة الصور وملفات PDF والمستمسكات">', s)
    open(index, "w", encoding="utf-8").write(s)
    manifest = os.path.join(ROOT, "web/manifest.json")
    if os.path.exists(manifest):
        import json
        m = json.load(open(manifest, encoding="utf-8"))
        m["name"] = APP_NAME
        m["short_name"] = APP_NAME
        m["description"] = "طباعة الصور وملفات PDF والمستمسكات"
        m["background_color"] = "#070A14"
        m["theme_color"] = "#00F0FF"
        json.dump(m, open(manifest, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
    print("web patched")


if __name__ == "__main__":
    patch_android()
    patch_windows()
    patch_web()
    sys.exit(0)
