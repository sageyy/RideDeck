#!/usr/bin/env python3
"""Generate a dependency-free Xcode project for RideDeck.

The script is intentionally runner-friendly: it uses only the Python standard
library, resolves every path relative to SRCROOT with forward slashes, and
emits deterministic IDs/content so repeated runs on Windows and macOS produce
the same project files.
"""
from __future__ import annotations

import hashlib
import json
import pathlib
import sys
from collections import defaultdict
from typing import Dict, List, Optional, Tuple

ROOT = pathlib.Path(__file__).resolve().parents[1]
SOURCE_ROOT = ROOT / "RideDeck"
PROJECT_DIR = ROOT / "RideDeck.xcodeproj"
PBXPROJ_PATH = PROJECT_DIR / "project.pbxproj"
SCHEME_DIR = PROJECT_DIR / "xcshareddata" / "xcschemes"
SCHEME_PATH = SCHEME_DIR / "RideDeck.xcscheme"

TARGET_NAME = "RideDeck"
BUNDLE_ID = "com.ridedeck.app"
BRIDGING_REL = "RideDeck/Services/CarPlayCore/TDSCarKit-Bridging-Header.h"
PLIST_REL = "RideDeck/Info.plist"
ENTITLEMENTS_REL = "RideDeck/RideDeck.entitlements"

SOURCE_TYPES = {
    ".swift": "sourcecode.swift",
    ".m": "sourcecode.c.objc",
    ".c": "sourcecode.c.c",
    ".h": "sourcecode.c.h",
}
COMPILE_SUFFIXES = {".swift", ".m", ".c"}
RESOURCE_TYPES = {
    ".xcstrings": "text.json.xcstrings",
    ".json": "text.json",
    ".html": "text.html",
    ".plist": "text.plist.xml",
    ".entitlements": "text.plist.entitlements",
}


def fail(message: str) -> None:
    raise SystemExit(f"generate_project.py: {message}")


def uid(key: str) -> str:
    """Stable 24-character uppercase hex ID for all PBX objects."""
    return hashlib.sha1(key.encode("utf-8")).hexdigest()[:24].upper()


def quote(value: object) -> str:
    return json.dumps(str(value), ensure_ascii=False)


def relative(path: pathlib.Path) -> str:
    return path.relative_to(ROOT).as_posix()


def parent_dir(rel_path: str) -> str:
    parent = str(pathlib.PurePosixPath(rel_path).parent)
    return "" if parent == "." else parent


def write_text(path: pathlib.Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="\n") as handle:
        handle.write(text)


def main() -> None:
    if not SOURCE_ROOT.is_dir():
        fail(f"missing source directory: {SOURCE_ROOT}")

    for required in (PLIST_REL, ENTITLEMENTS_REL, BRIDGING_REL):
        if not (ROOT / required).is_file():
            fail(f"missing required file: {required}")

    objects: Dict[str, str] = {}
    id_keys: Dict[str, str] = {}

    def add(key: str, body: str) -> str:
        identifier = uid(key)
        previous = id_keys.get(identifier)
        if previous is not None and previous != key:
            fail(f"ID collision between {previous!r} and {key!r}")
        if identifier in objects and objects[identifier] != body:
            fail(f"conflicting object body for {key!r}")
        id_keys[identifier] = key
        objects[identifier] = body
        return identifier

    # Virtual groups keep the Xcode navigator tidy; every file reference still
    # carries its full SRCROOT-relative POSIX path.
    group_names: Dict[str, Optional[str]] = {}
    group_children: Dict[str, List[Tuple[str, str]]] = defaultdict(list)

    def link(parent_id: str, child_id: str, order: str) -> None:
        group_children[parent_id].append((order, child_id))

    root_group = add("group:__root__", "")
    group_names[root_group] = None
    group_ids: dict[str, str] = {"": root_group}

    def ensure_group(dir_path: str) -> str:
        normalized = dir_path.replace("\\", "/").strip("/")
        if normalized in group_ids:
            return group_ids[normalized]
        parent = str(pathlib.PurePosixPath(normalized).parent)
        if parent == ".":
            parent = ""
        parent_id = ensure_group(parent)
        name = pathlib.PurePosixPath(normalized).name
        identifier = add(f"group:dir:{normalized}", "")
        group_ids[normalized] = identifier
        group_names[identifier] = name
        link(parent_id, identifier, f"0-group:{normalized}")
        return identifier

    file_refs: Dict[str, Tuple[str, str]] = {}

    def add_file_ref(rel_path: str, file_type: str) -> str:
        known = file_refs.get(rel_path)
        if known is not None:
            if known[1] != file_type:
                fail(f"conflicting file types for {rel_path}: {known[1]} / {file_type}")
            return known[0]
        identifier = add(
            f"file:{rel_path}",
            f'isa = PBXFileReference; lastKnownFileType = {quote(file_type)}; '
            f'path = {quote(rel_path)}; sourceTree = "<group>";',
        )
        file_refs[rel_path] = (identifier, file_type)
        link(ensure_group(parent_dir(rel_path)), identifier, f"1-file:{rel_path}")
        return identifier

    def add_build(phase: str, rel_path: str, file_ref: str) -> str:
        return add(
            f"build:{phase}:{rel_path}",
            f"isa = PBXBuildFile; fileRef = {file_ref};",
        )

    # --- scan inputs -------------------------------------------------------
    all_files = sorted(
        path for path in SOURCE_ROOT.rglob("*")
        if path.is_file() and path.suffix.lower() in SOURCE_TYPES
    )
    model_dirs = sorted(
        path for path in SOURCE_ROOT.rglob("*.xcdatamodeld") if path.is_dir()
    )
    asset_dirs = sorted(
        path for path in SOURCE_ROOT.rglob("*.xcassets") if path.is_dir()
    )

    resources_root = SOURCE_ROOT / "Resources"
    resource_files: List[pathlib.Path] = []
    if resources_root.is_dir():
        for path in sorted(resources_root.rglob("*")):
            if not path.is_file() or path.name == ".DS_Store":
                continue
            parts = path.relative_to(SOURCE_ROOT).parts
            if any(part.endswith(".xcassets") or part.endswith(".xcdatamodeld") for part in parts):
                continue
            if path.suffix.lower() in SOURCE_TYPES:
                continue
            resource_files.append(path)

    resource_files.extend(ROOT / name for name in (
        "THIRD_PARTY_NOTICES.txt", "LICENSES/KoveMirror-MIT.txt", "LICENSES/MOTO-HUB-AGPL-3.0.txt",
    ))

    source_entries: List[Tuple[str, str]] = []
    resource_entries: List[Tuple[str, str]] = []

    # Swift/C/Objective-C go to Compile Sources; .h files stay as references.
    for path in all_files:
        rel_path = relative(path)
        ref = add_file_ref(rel_path, SOURCE_TYPES[path.suffix.lower()])
        if path.suffix.lower() in COMPILE_SUFFIXES:
            source_entries.append((rel_path, add_build("sources", rel_path, ref)))

    for path in model_dirs:
        rel_path = relative(path)
        ref = add_file_ref(rel_path, "wrapper.xcdatamodeld")
        source_entries.append((rel_path, add_build("sources", rel_path, ref)))

    for path in asset_dirs:
        rel_path = relative(path)
        ref = add_file_ref(rel_path, "folder.assetcatalog")
        resource_entries.append((rel_path, add_build("resources", rel_path, ref)))

    for path in resource_files:
        rel_path = relative(path)
        file_type = RESOURCE_TYPES.get(path.suffix.lower(), "file")
        ref = add_file_ref(rel_path, file_type)
        resource_entries.append((rel_path, add_build("resources", rel_path, ref)))

    # These are build inputs, never bundle resources.
    add_file_ref(PLIST_REL, "text.plist.xml")
    add_file_ref(ENTITLEMENTS_REL, "text.plist.entitlements")
    add_file_ref(BRIDGING_REL, "sourcecode.c.h")

    for identifier, name in group_names.items():
        children = [child_id for _, child_id in sorted(group_children.get(identifier, []))]
        children_value = ", ".join(children)
        if name is None:
            body = f'isa = PBXGroup; children = ({children_value}); sourceTree = "<group>";'
        else:
            body = (
                f'isa = PBXGroup; children = ({children_value}); '
                f'name = {quote(name)}; sourceTree = "<group>";'
            )
        objects[identifier] = body

    source_build_ids = [build_id for _, build_id in sorted(source_entries)]
    resource_build_ids = [build_id for _, build_id in sorted(resource_entries)]

    product_ref = add(
        "file:__product__",
        'isa = PBXFileReference; explicitFileType = wrapper.application; '
        'includeInIndex = 0; path = RideDeck.app; sourceTree = BUILT_PRODUCTS_DIR;',
    )
    products_group = add(
        "group:__products__",
        f'isa = PBXGroup; children = ({product_ref}); name = Products; sourceTree = "<group>";',
    )
    link(root_group, products_group, "2-products")
    # Re-emit the root group after the Products group was linked.
    root_children = [child_id for _, child_id in sorted(group_children[root_group])]
    objects[root_group] = (
        f'isa = PBXGroup; children = ({", ".join(root_children)}); sourceTree = "<group>";'
    )

    sources_phase = add(
        "phase:sources",
        f'isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; '
        f'files = ({", ".join(source_build_ids)}); runOnlyForDeploymentPostprocessing = 0;',
    )
    frameworks_phase = add(
        "phase:frameworks",
        'isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; '
        'files = (); runOnlyForDeploymentPostprocessing = 0;',
    )
    resources_phase = add(
        "phase:resources",
        f'isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; '
        f'files = ({", ".join(resource_build_ids)}); runOnlyForDeploymentPostprocessing = 0;',
    )

    def settings_value(settings: Dict[str, str]) -> str:
        return " ".join(f"{key} = {quote(value)};" for key, value in sorted(settings.items()))

    project_common = {
        "ALWAYS_SEARCH_USER_PATHS": "NO",
        "CLANG_ENABLE_MODULES": "YES",
        "CLANG_ENABLE_OBJC_ARC": "YES",
        "ENABLE_STRICT_OBJC_MSGSEND": "YES",
        "IPHONEOS_DEPLOYMENT_TARGET": "16.0",
        "SDKROOT": "iphoneos",
        "SUPPORTED_PLATFORMS": "iphoneos",
    }
    target_common = {
        "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
        "CLANG_ENABLE_MODULES": "YES",
        "CLANG_ENABLE_OBJC_ARC": "YES",
        "CODE_SIGN_ENTITLEMENTS": ENTITLEMENTS_REL,
        "CODE_SIGN_STYLE": "Automatic",
        "CURRENT_PROJECT_VERSION": "3",  # Fallback for local Xcode builds; Actions overrides it.
        "ENABLE_USER_SCRIPT_SANDBOXING": "YES",
        "GENERATE_INFOPLIST_FILE": "NO",
        "HEADER_SEARCH_PATHS": "$(SRCROOT)/RideDeck/Services/CarPlayCore/Crypto/include",
        "INFOPLIST_FILE": PLIST_REL,
        "IPHONEOS_DEPLOYMENT_TARGET": "16.0",
        "LD_RUNPATH_SEARCH_PATHS": "$(inherited) @executable_path/Frameworks",
        "OTHER_LDFLAGS": "$(inherited)",
        "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE_ID,
        "PRODUCT_NAME": TARGET_NAME,
        "SDKROOT": "iphoneos",
        "SUPPORTED_PLATFORMS": "iphoneos",
        "SWIFT_OBJC_BRIDGING_HEADER": BRIDGING_REL,
        "SWIFT_VERSION": "5.0",
        "TARGETED_DEVICE_FAMILY": "1,2",
    }

    def build_config(scope: str, name: str, settings: Dict[str, str]) -> str:
        return add(
            f"config:{scope}:{name}",
            f"isa = XCBuildConfiguration; name = {name}; "
            f"buildSettings = {{{settings_value(settings)}}};",
        )

    project_configs = []
    target_configs = []
    for configuration in ("Debug", "Release"):
        project_settings = dict(project_common)
        target_settings = dict(target_common)
        if configuration == "Debug":
            project_settings.update({
                "DEBUG_INFORMATION_FORMAT": "dwarf",
                "ENABLE_TESTABILITY": "YES",
                "GCC_OPTIMIZATION_LEVEL": "0",
                "ONLY_ACTIVE_ARCH": "YES",
                "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG",
                "SWIFT_OPTIMIZATION_LEVEL": "-Onone",
            })
            target_settings.update({
                "DEBUG_INFORMATION_FORMAT": "dwarf",
                "ENABLE_TESTABILITY": "YES",
                "ONLY_ACTIVE_ARCH": "YES",
                "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG",
                "SWIFT_OPTIMIZATION_LEVEL": "-Onone",
            })
        else:
            project_settings.update({
                "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym",
                "ENABLE_NS_ASSERTIONS": "NO",
                "SWIFT_OPTIMIZATION_LEVEL": "-O",
            })
            target_settings.update({
                "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym",
                "ENABLE_NS_ASSERTIONS": "NO",
                "SWIFT_OPTIMIZATION_LEVEL": "-O",
            })
        project_configs.append(build_config("project", configuration, project_settings))
        target_configs.append(build_config("target", configuration, target_settings))

    project_config_list = add(
        "configlist:project",
        f'isa = XCConfigurationList; buildConfigurations = ({", ".join(project_configs)}); '
        'defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;',
    )
    target_config_list = add(
        "configlist:target",
        f'isa = XCConfigurationList; buildConfigurations = ({", ".join(target_configs)}); '
        'defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;',
    )

    target = add(
        "target:RideDeck",
        f'isa = PBXNativeTarget; buildConfigurationList = {target_config_list}; '
        f'buildPhases = ({sources_phase}, {frameworks_phase}, {resources_phase}); '
        f'buildRules = (); dependencies = (); name = {quote(TARGET_NAME)}; '
        f'productName = {TARGET_NAME}; productReference = {product_ref}; '
        f'productType = {quote("com.apple.product-type.application")};',
    )
    project = add(
        "project:RideDeck",
        'isa = PBXProject; attributes = { LastUpgradeCheck = 1600; '
        f'TargetAttributes = {{ {target} = {{ CreatedOnToolsVersion = 16.2; }}; }}; }}; '
        f'buildConfigurationList = {project_config_list}; '
        f'compatibilityVersion = {quote("Xcode 14.0")}; '
        f'developmentRegion = {quote("zh-Hans")}; hasScannedForEncodings = 0; '
        f'knownRegions = ({quote("zh-Hans")}, {quote("en")}, {quote("Base")}); '
        f'mainGroup = {root_group}; productRefGroup = {products_group}; '
        f'projectDirPath = ""; projectRoot = ""; targets = ({target},);',
    )

    pbxproj = (
        "// !$*UTF8*$!\n"
        "{\n"
        "\tarchiveVersion = 1;\n"
        "\tclasses = {\n"
        "\t};\n"
        "\tobjectVersion = 56;\n"
        "\tobjects = {\n"
        + "\n".join(f"\t\t{identifier} = {{ {body} }};" for identifier, body in sorted(objects.items()))
        + f"\n\t}};\n\trootObject = {project};\n}}\n"
    )
    write_text(PBXPROJ_PATH, pbxproj)

    buildable_reference = (
        '<BuildableReference BuildableIdentifier="primary" '
        f'BlueprintIdentifier="{target}" BuildableName="RideDeck.app" '
        'BlueprintName="RideDeck" ReferencedContainer="container:RideDeck.xcodeproj"/>'
    )
    scheme = f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1600" version="1.3">
   <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">
            {buildable_reference}
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES">
      <Testables>
      </Testables>
   </TestAction>
   <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES">
      <BuildableProductRunnable runnableDebuggingMode="0">
         {buildable_reference}
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES">
      <BuildableProductRunnable runnableDebuggingMode="0">
         {buildable_reference}
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction buildConfiguration="Debug"/>
   <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
'''
    write_text(SCHEME_PATH, scheme)

    for generated in (PBXPROJ_PATH, SCHEME_PATH):
        if not generated.is_file():
            fail(f"expected output was not created: {generated}")

    print(f"Generated: {PBXPROJ_PATH.relative_to(ROOT).as_posix()}")
    print(f"Generated: {SCHEME_PATH.relative_to(ROOT).as_posix()}")
    print(
        f"Sources: {len(source_build_ids)} (Swift/C/ObjC/xcdatamodeld), "
        f"Resources: {len(resource_build_ids)}, "
        f"File references: {len(file_refs)}"
    )


if __name__ == "__main__":
    main()
