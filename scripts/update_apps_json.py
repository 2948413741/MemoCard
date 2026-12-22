#!/usr/bin/env python3
"""
Updates AltStore v2 compatible apps.json after building dual unsigned IPAs
for Feather / KSign one-tap installation and updates.
"""
import argparse
import datetime
import json
import os
import pathlib
import sys


def upsert_version(app_entry: dict, new_version: dict) -> None:
    versions = app_entry.setdefault("versions", [])
    versions = [v for v in versions if v.get("version") != new_version["version"]]
    versions.insert(0, new_version)
    app_entry["versions"] = versions[:15]


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--repo", required=True, help="owner/repo")
    parser.add_argument("--tag", required=True, help="e.g. v1.0.0")
    parser.add_argument("--version", required=True, help="e.g. 1.0.0")
    parser.add_argument("--notes", default="更新构建版本")
    parser.add_argument("--no-widget-ipa", required=True)
    parser.add_argument("--with-widget-ipa", required=True)
    parser.add_argument("--bundle-id", default="com.personal.memocard")
    parser.add_argument("--apps-json", default="apps.json")
    args = parser.parse_args()

    bundle_id = (args.bundle_id or "").strip() or "com.personal.memocard"
    today = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d")
    icon_url = f"https://raw.githubusercontent.com/{args.repo}/main/Resources/icon.png"

    no_widget_name = pathlib.Path(args.no_widget_ipa).name
    with_widget_name = pathlib.Path(args.with_widget_ipa).name
    no_widget_size = os.path.getsize(args.no_widget_ipa)
    with_widget_size = os.path.getsize(args.with_widget_ipa)

    apps_path = pathlib.Path(args.apps_json)
    if apps_path.exists():
        data = json.loads(apps_path.read_text(encoding="utf-8"))
    else:
        data = {
            "name": "墨卡 MemoCard 自用软件源",
            "identifier": "com.personal.memocard.source",
            "subtitle": "无 Mac 云端编译未签名 IPA 软件源（适配 Feather / KSign）",
            "iconURL": icon_url,
            "apps": [],
        }

    data["iconURL"] = icon_url

    variants = [
        {
            "key": "no-widget",
            "name": "墨卡 MemoCard（单 Target 保底版）",
            "bundleIdentifier": bundle_id,
            "subtitle": "适配单显式描述文件 · 无小部件扩展 · 100% 稳装",
            "localizedDescription": (
                "iPadOS 复习卡片与 Apple Pencil 手写便签工具：支持 Markdown/LaTeX 离线渲染、"
                "多图与文档扫描、四级掌握度自动归档、自定义 OpenAI 兼容 AI OCR 与要点提炼、本地全量备份。"
                "本版本为纯单 Target，保证单显式 .mobileprovision 证书顺利签名安装。"
            ),
            "filename": no_widget_name,
            "size": no_widget_size,
        },
        {
            "key": "with-widget",
            "name": "墨卡 MemoCard（含桌面小部件版）",
            "bundleIdentifier": f"{bundle_id}.full",
            "subtitle": "含原生 WidgetKit 桌面复习小部件（需支持扩展的证书）",
            "localizedDescription": (
                "完整包含原生 WidgetKit 桌面复习小部件（支持中/大/超大尺寸、学科筛选、换一张与已掌握归档交互按钮）。"
                "注意：签名扩展需要通配符证书或为 .widget 配套独立描述文件。"
            ),
            "filename": with_widget_name,
            "size": with_widget_size,
        },
    ]

    existing_apps = {a.get("name"): a for a in data.get("apps", [])}
    updated_apps = []

    for v in variants:
        entry = existing_apps.get(v["name"], {})
        entry.update(
            {
                "name": v["name"],
                "bundleIdentifier": v["bundleIdentifier"],
                "developerName": args.repo.split("/")[0],
                "subtitle": v["subtitle"],
                "localizedDescription": v["localizedDescription"],
                "iconURL": icon_url,
                "tintColor": "#4F46E5",
            }
        )
        upsert_version(
            entry,
            {
                "version": args.version,
                "date": today,
                "localizedDescription": args.notes,
                "downloadURL": f"https://github.com/{args.repo}/releases/download/{args.tag}/{v['filename']}",
                "size": v["size"],
                "minOSVersion": "18.0",
            },
        )
        updated_apps.append(entry)

    data["apps"] = updated_apps
    apps_path.write_text(
        json.dumps(data, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    print(f"Updated {apps_path} for {args.tag} ({no_widget_size}B / {with_widget_size}B)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
