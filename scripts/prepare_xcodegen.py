#!/usr/bin/env python3
"""
Generates a build-time XcodeGen spec (build-spec.yml) from repository sources,
injecting optional CI Secrets (APP_BUNDLE_ID, APP_GROUP_ID) and toggling the
WidgetKit extension target cleanly without mutating tracked source files.
"""
import argparse
import os
import pathlib
import sys


ENTITLEMENTS_TEMPLATE = """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
\t<key>com.apple.security.application-groups</key>
\t<array>
\t\t<string>{app_group_id}</string>
\t</array>
</dict>
</plist>
"""


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--variant", choices=["with-widget", "no-widget"], required=True)
    parser.add_argument("--bundle-id", default="com.personal.memocard")
    parser.add_argument("--app-group-id", default="")
    parser.add_argument("--version", default="1.0.0")
    parser.add_argument("--build", default="1")
    parser.add_argument("--output", default="build-spec.yml")
    args = parser.parse_args()

    bundle_id = (args.bundle_id or "").strip() or "com.personal.memocard"
    app_group_id = (args.app_group_id or "").strip()
    include_widget = args.variant == "with-widget"

    entitlements_path = ""
    if include_widget and app_group_id:
        build_dir = pathlib.Path("build")
        build_dir.mkdir(parents=True, exist_ok=True)
        ent_file = build_dir / "MemoCardAppGroup.entitlements"
        ent_file.write_text(
            ENTITLEMENTS_TEMPLATE.format(app_group_id=app_group_id),
            encoding="utf-8",
        )
        entitlements_path = str(ent_file)

    effective_group_setting = app_group_id if include_widget else ""
    entitlements_line = (
        f'        CODE_SIGN_ENTITLEMENTS: "{entitlements_path}"\n'
        if entitlements_path
        else ""
    )

    widget_dep_block = (
        "      - target: MemoCardWidget\n        embed: true\n"
        if include_widget
        else ""
    )

    widget_target_block = ""
    if include_widget:
        widget_target_block = f"""
  MemoCardWidget:
    type: app-extension
    platform: iOS
    sources:
      - path: Sources/Widget
      - path: Sources/Shared
    settings:
      base:
        INFOPLIST_FILE: Resources/Info/Widget-Info.plist
        GENERATE_INFOPLIST_FILE: NO
        PRODUCT_BUNDLE_IDENTIFIER: "{bundle_id}.widget"
        PRODUCT_NAME: MemoCardWidget
        SKIP_INSTALL: YES
        APPLICATION_EXTENSION_API_ONLY: YES
{entitlements_line}    dependencies:
      - package: MemoCardCore
      - sdk: WidgetKit.framework
      - sdk: SwiftUI.framework
      - sdk: AppIntents.framework
"""

    spec = f"""name: MemoCard
options:
  deploymentTarget:
    iOS: "18.0"
  createIntermediateGroups: true

packages:
  MemoCardCore:
    path: Packages/MemoCardCore

settings:
  base:
    SWIFT_VERSION: "5.0"
    SWIFT_STRICT_CONCURRENCY: minimal
    TARGETED_DEVICE_FAMILY: "1,2"
    MARKETING_VERSION: "{args.version}"
    CURRENT_PROJECT_VERSION: "{args.build}"
    DEBUG_INFORMATION_FORMAT: dwarf-with-dsym
    ENABLE_USER_SCRIPT_SANDBOXING: NO
    APP_GROUP_ID: "{effective_group_setting}"

targets:
  MemoCard:
    type: application
    platform: iOS
    sources:
      - path: Sources/App
      - path: Sources/Shared
      - path: Resources/Assets.xcassets
      - path: Resources/WebRenderer
        buildPhase: resources
        type: folder
    settings:
      base:
        INFOPLIST_FILE: Resources/Info/App-Info.plist
        GENERATE_INFOPLIST_FILE: NO
        PRODUCT_BUNDLE_IDENTIFIER: "{bundle_id}"
        PRODUCT_NAME: MemoCard
        ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon
        ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME: AccentColor
        SKIP_INSTALL: NO
        SUPPORTS_MACCATALYST: NO
{entitlements_line}    dependencies:
      - package: MemoCardCore
{widget_dep_block}{widget_target_block}
"""

    pathlib.Path(args.output).write_text(spec, encoding="utf-8")
    print(
        f"Generated {args.output} (variant={args.variant}, "
        f"entitlements={'enabled' if entitlements_path else 'none'}, "
        f"version={args.version}, build={args.build})"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
