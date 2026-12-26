#!/usr/bin/env python3
"""Prepare or restore the repository for HarmonyOS (OHOS) Flutter 3.44.9 builds.

Why this exists:
- Windows / Android builds on `main` use official Flutter 3.50+ with
  `material_ui` and `flutter_inappwebview: ^6.2.0-beta.3` (needed for Windows
  WebView2's `onLaunchingExternalUriScheme` custom-scheme callback).
- HarmonyOS NEXT / 7 builds use OpenHarmony `flutter_ohos` (3.44.9)
  with `package:flutter/material.dart`, `openharmony-sig/flutter_inappwebview`
  (`br_v6.1.5_ohos`), plus federated `path_provider_ohos` and `url_launcher_ohos`.

Usage:
  python3 scripts/prepare_ohos_build.py --apply
  python3 scripts/prepare_ohos_build.py --restore
"""

from __future__ import annotations

import argparse
import json
import re
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BACKUP_DIR = ROOT / ".dart_tool" / "ohos_backup"
MANIFEST_PATH = BACKUP_DIR / "manifest.json"
PUBSPEC_PATH = ROOT / "pubspec.yaml"
WEBVIEW_PATH = ROOT / "lib" / "ui" / "features" / "auth" / "qq_login_webview_page.dart"

OHOS_WEBVIEW_BLOCK = """  flutter_inappwebview:
    git:
      url: https://gitcode.com/openharmony-sig/flutter_inappwebview.git
      path: flutter_inappwebview
      ref: br_v6.1.5_ohos"""

OHOS_FEDERATED_ADDITIONS = """  path_provider: ^2.1.5
  path_provider_ohos: ^2.2.1
  url_launcher: ^6.3.1
  url_launcher_ohos: ^6.3.0"""

EXTERNAL_SCHEME_RE = re.compile(
    r"\n\s*onLaunchingExternalUriScheme:\s*\(ctrl,\s*req\)\s*async\s*\{.*?\n\s*\},\n",
    re.DOTALL,
)


def _backup_file(path: Path, backed_up: list[str]) -> Path:
    rel = path.relative_to(ROOT).as_posix()
    dest = BACKUP_DIR / rel
    if not dest.exists():
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(path, dest)
    if rel not in backed_up:
        backed_up.append(rel)
    return dest


def apply_ohos() -> None:
    BACKUP_DIR.mkdir(parents=True, exist_ok=True)
    backed_up: list[str] = []
    if MANIFEST_PATH.exists():
        backed_up = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))

    # 1. Patch pubspec.yaml (remove Flutter 3.50-only material_ui, add OHOS plugins)
    pub_backup = _backup_file(PUBSPEC_PATH, backed_up)
    pub_text = pub_backup.read_text(encoding="utf-8")
    pub_text = re.sub(r"  material_ui:\s*\^[^\r\n]+\r?\n", "", pub_text, count=1)
    pub_text = re.sub(
        r"  flutter_inappwebview:\s*\^[^\r\n]+",
        OHOS_WEBVIEW_BLOCK,
        pub_text,
        count=1,
    )
    pub_text = re.sub(
        r"  path_provider:\s*\^[^\r\n]+\r?\n  url_launcher:\s*\^[^\r\n]+",
        OHOS_FEDERATED_ADDITIONS,
        pub_text,
        count=1,
    )
    PUBSPEC_PATH.write_text(pub_text, encoding="utf-8")

    # 2. Switch material_ui imports to flutter/material.dart for Flutter 3.44.9
    material_count = 0
    for dart_file in sorted((ROOT / "lib").rglob("*.dart")):
        text = dart_file.read_text(encoding="utf-8")
        if "package:material_ui/material_ui.dart" in text:
            src_backup = _backup_file(dart_file, backed_up)
            patched = src_backup.read_text(encoding="utf-8").replace(
                "package:material_ui/material_ui.dart",
                "package:flutter/material.dart",
            )
            dart_file.write_text(patched, encoding="utf-8")
            material_count += 1

    # 3. Remove 6.2.0-beta Windows-only callback from qq_login_webview_page.dart
    _backup_file(WEBVIEW_PATH, backed_up)
    wv_text = WEBVIEW_PATH.read_text(encoding="utf-8")
    patched_wv, count = EXTERNAL_SCHEME_RE.subn("\n", wv_text, count=1)
    if count == 0 and "onLaunchingExternalUriScheme" in wv_text:
        raise RuntimeError(
            "Failed to patch out onLaunchingExternalUriScheme cleanly; check qq_login_webview_page.dart"
        )
    WEBVIEW_PATH.write_text(patched_wv, encoding="utf-8")

    MANIFEST_PATH.write_text(json.dumps(backed_up, indent=2), encoding="utf-8")
    print(
        f"[prepare_ohos_build] Applied OHOS config "
        f"(material imports={material_count}, webview patch={count})."
    )


def restore_ohos() -> None:
    if MANIFEST_PATH.exists():
        backed_up: list[str] = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
        for rel in backed_up:
            src = BACKUP_DIR / rel
            dst = ROOT / rel
            if src.exists():
                shutil.copy2(src, dst)
        shutil.rmtree(BACKUP_DIR, ignore_errors=True)
    print("[prepare_ohos_build] Restored main Windows/Android config.")


def main() -> int:
    parser = argparse.ArgumentParser()
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--apply", action="store_true")
    group.add_argument("--restore", action="store_true")
    args = parser.parse_args()
    if args.apply:
        apply_ohos()
    else:
        restore_ohos()
    return 0


if __name__ == "__main__":
    sys.exit(main())
