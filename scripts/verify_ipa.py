#!/usr/bin/env python3
"""
Verifies compiled IPA Info.plist integrity so XcodeGen or xcodebuild can never
silently drop display name, multi-window scene manifest, usage descriptions, or WidgetKit NSExtension.
"""
import argparse
import plistlib
import sys
import zipfile


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--ipa", required=True)
    parser.add_argument("--expect-widget", action="store_true")
    args = parser.parse_args()

    with zipfile.ZipFile(args.ipa, "r") as zf:
        app_plist = plistlib.loads(zf.read("Payload/MemoCard.app/Info.plist"))
        assert app_plist.get("CFBundleDisplayName") == "墨卡", f"Bad CFBundleDisplayName: {app_plist.get('CFBundleDisplayName')}"
        assert "UIApplicationSceneManifest" in app_plist, "Missing UIApplicationSceneManifest"
        assert "UILaunchScreen" in app_plist, "Missing UILaunchScreen"
        assert "NSCameraUsageDescription" in app_plist, "Missing NSCameraUsageDescription"
        assert "NSPhotoLibraryUsageDescription" in app_plist, "Missing NSPhotoLibraryUsageDescription"
        assert "CFBundleURLTypes" in app_plist, "Missing CFBundleURLTypes"
        assert "Payload/MemoCard.app/WebRenderer/renderer.html" in zf.namelist(), "Missing WebRenderer/renderer.html"

        widget_plist_path = "Payload/MemoCard.app/PlugIns/MemoCardWidget.appex/Info.plist"
        if args.expect_widget:
            assert widget_plist_path in zf.namelist(), "Missing MemoCardWidget.appex"
            w_plist = plistlib.loads(zf.read(widget_plist_path))
            ns_ext = w_plist.get("NSExtension", {})
            assert ns_ext.get("NSExtensionPointIdentifier") == "com.apple.widgetkit-extension", f"Bad NSExtension: {ns_ext}"
        else:
            assert widget_plist_path not in zf.namelist(), "No-widget IPA unexpectedly contains MemoCardWidget.appex"

    print(f"IPA_VERIFY_OK: {args.ipa} (expect_widget={args.expect_widget})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
