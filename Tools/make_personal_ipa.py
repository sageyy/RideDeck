#!/usr/bin/env python3
"""Add your own authorized MFi identity to an unsigned IPA, entirely offline."""
from __future__ import annotations

import argparse
from contextlib import contextmanager
from copy import copy
import plistlib
import shutil
from pathlib import Path, PurePosixPath
from tempfile import NamedTemporaryFile, TemporaryFile
from zipfile import BadZipFile, ZipFile, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parents[1]
APP = "Payload/RideDeck.app/"
FILES = ("certificate.p7b", "leaf.cer", "private.x963")
MAX_FILE_SIZE = 65_536
MAX_IPA_SIZE = 128 * 1024 * 1024
ACTIONS_IPA = "RideDeck-unsigned.ipa"


@contextmanager
def open_unsigned_ipa(source: Path):
    if source.suffix.lower() != ".zip":
        with ZipFile(source) as ipa:
            yield ipa
        return

    # Read only the known artifact entry; never extract arbitrary paths.
    with ZipFile(source) as artifact:
        members = [entry for entry in artifact.infolist() if entry.filename == ACTIONS_IPA]
        if len(members) != 1 or not 0 < members[0].file_size <= MAX_IPA_SIZE:
            raise ValueError(f"在线编译归档必须包含一份有效的 {ACTIONS_IPA}")
        with artifact.open(members[0]) as entry, TemporaryFile() as candidate:
            shutil.copyfileobj(entry, candidate, length=128 * 1024)
            candidate.seek(0)
            with ZipFile(candidate) as ipa:
                yield ipa


def make_personal_ipa(source: Path, identity_dir: Path, output: Path) -> None:
    if source.resolve() == output.resolve():
        raise ValueError("不能覆盖原始 IPA")
    for filename in FILES:
        if not (identity_dir / filename).is_file():
            raise ValueError(f"本地 MFi 目录缺少 {filename}")

    with open_unsigned_ipa(source) as original:
        entries = original.namelist()
        if len(set(entries)) != len(entries):
            raise ValueError("IPA 包含重复路径")
        if any(PurePosixPath(entry).name.lower() in FILES for entry in entries):
            raise ValueError("输入 IPA 已有配件身份，请改用干净的未签名构建")
        if any(entry.startswith(APP + "_CodeSignature/") or
               entry in (APP + "embedded.mobileprovision", APP + "CodeResources") for entry in entries):
            raise ValueError("请使用签名之前的 IPA")
        if APP + "Info.plist" not in entries or APP + "RideDeck" not in entries:
            raise ValueError("输入不是本项目生成的 RideDeck IPA")
        info = plistlib.loads(original.read(APP + "Info.plist"))
        if info.get("CFBundleIdentifier") != "com.ridedeck.app":
            raise ValueError("不是官方工程生成的 RideDeck IPA")

        output.parent.mkdir(parents=True, exist_ok=True)
        with NamedTemporaryFile(dir=output.parent, suffix=".tmp", delete=False) as tmp:
            temporary = Path(tmp.name)
        try:
            with ZipFile(temporary, "w", compression=ZIP_DEFLATED) as personal:
                for entry in original.infolist():
                    with original.open(entry) as src, personal.open(copy(entry), "w") as dst:
                        shutil.copyfileobj(src, dst, length=128 * 1024)
                for filename in FILES:
                    with (identity_dir / filename).open("rb") as handle:
                        data = handle.read(MAX_FILE_SIZE + 1)
                    if not 0 < len(data) <= MAX_FILE_SIZE:
                        raise ValueError(f"{filename} 为空或超过 64 KiB")
                    personal.writestr(APP + filename, data)
            temporary.replace(output)
        finally:
            temporary.unlink(missing_ok=True)


def main() -> None:
    parser = argparse.ArgumentParser(description="仅在本机生成内置自有配件身份的个人测试 IPA，不上传任何文件。")
    parser.add_argument("ipa", type=Path, help="Actions 的 ridedeck-build.zip 或解出的 RideDeck-unsigned.ipa")
    args = parser.parse_args()
    output = ROOT / "build" / "private" / "RideDeck-personal-unsigned.ipa"
    try:
        make_personal_ipa(args.ipa, ROOT / "MFi", output)
    except (OSError, ValueError, BadZipFile, plistlib.InvalidFileException) as error:
        parser.exit(1, f"生成失败：{error}\n")
    print(f"已生成：{output}\n仅供自己测试，请自行签名安装，不要分享或上传此 IPA。")


if __name__ == "__main__":
    main()
