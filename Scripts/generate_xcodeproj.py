#!/usr/bin/env python3
import hashlib
import os
import sys

ROOT_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
PROJ_DIR = os.path.join(ROOT_DIR, "FramePress.xcodeproj")

def uid(seed: str) -> str:
    return hashlib.sha1(seed.encode("utf-8")).hexdigest()[:24].upper()

def collect_swift_files(rel_base):
    abs_base = os.path.join(ROOT_DIR, rel_base)
    results = []
    for root, _, files in os.walk(abs_base):
        for f in sorted(files):
            if f.endswith(".swift"):
                full = os.path.join(root, f)
                rel = os.path.relpath(full, ROOT_DIR)
                results.append(rel)
    return sorted(results)

core_swift = collect_swift_files("FramePress/Sources/FramePressCore")
app_swift = collect_swift_files("FramePress/Sources/FramePressApp")
all_app_swift = core_swift + app_swift
test_swift = collect_swift_files("Tests/FramePressTests")

resources = [
    ("FramePress/Resources/Assets.xcassets", "folder.assetcatalog"),
    ("FramePress/Resources/AppIcon.icns", "image.icns"),
    ("FramePress/Resources/Brand", "folder"),
    ("FramePress/Resources/FFmpeg", "folder"),
    ("LICENSES.md", "net.daringfireball.markdown"),
    ("README.md", "net.daringfireball.markdown"),
]

frameworks = [
    "AppKit",
    "AVFoundation",
    "AVKit",
    "CoreGraphics",
    "CoreImage",
    "SwiftUI",
    "UniformTypeIdentifiers",
    "UserNotifications",
    "VideoToolbox",
    "Vision",
]

# Build PBXBuildFile & PBXFileReference lines
build_files = []
file_refs = []
app_sources_refs = []
test_sources_refs = []
app_resources_refs = []
framework_refs = []
framework_file_refs = []

for path in all_app_swift:
    fref = uid(f"fileref:{path}")
    bfile = uid(f"buildfile:app:{path}")
    name = os.path.basename(path)
    file_refs.append(f'\t\t{fref} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; name = "{name}"; path = "{path}"; sourceTree = SOURCE_ROOT; }};')
    build_files.append(f'\t\t{bfile} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {fref} /* {name} */; }};')
    app_sources_refs.append(f'\t\t\t\t{bfile} /* {name} in Sources */,')

for path in test_swift:
    fref = uid(f"fileref:{path}")
    bfile = uid(f"buildfile:test:{path}")
    name = os.path.basename(path)
    file_refs.append(f'\t\t{fref} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; name = "{name}"; path = "{path}"; sourceTree = SOURCE_ROOT; }};')
    build_files.append(f'\t\t{bfile} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {fref} /* {name} */; }};')
    test_sources_refs.append(f'\t\t\t\t{bfile} /* {name} in Sources */,')

for path, ftype in resources:
    fref = uid(f"fileref:res:{path}")
    bfile = uid(f"buildfile:res:{path}")
    name = os.path.basename(path)
    file_refs.append(f'\t\t{fref} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = {ftype}; name = "{name}"; path = "{path}"; sourceTree = SOURCE_ROOT; }};')
    build_files.append(f'\t\t{bfile} /* {name} in Resources */ = {{isa = PBXBuildFile; fileRef = {fref} /* {name} */; }};')
    app_resources_refs.append(f'\t\t\t\t{bfile} /* {name} in Resources */,')

# Non-bundled metadata references
for path, ftype in [
    ("FramePress/Resources/Info.plist", "text.plist.xml"),
    ("FramePress/Resources/FramePress.entitlements", "text.plist.entitlements"),
]:
    fref = uid(f"fileref:meta:{path}")
    name = os.path.basename(path)
    file_refs.append(f'\t\t{fref} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = {ftype}; name = "{name}"; path = "{path}"; sourceTree = SOURCE_ROOT; }};')

for fw in frameworks:
    fref = uid(f"fileref:fw:{fw}")
    bfile = uid(f"buildfile:fw:{fw}")
    file_refs.append(f'\t\t{fref} /* {fw}.framework */ = {{isa = PBXFileReference; lastKnownFileType = wrapper.framework; name = "{fw}.framework"; path = "System/Library/Frameworks/{fw}.framework"; sourceTree = SDKROOT; }};')
    build_files.append(f'\t\t{bfile} /* {fw}.framework in Frameworks */ = {{isa = PBXBuildFile; fileRef = {fref} /* {fw}.framework */; }};')
    framework_refs.append(f'\t\t\t\t{bfile} /* {fw}.framework in Frameworks */,')
    framework_file_refs.append(f'\t\t\t\t{fref} /* {fw}.framework */,')

app_product_ref = uid("product:FramePress.app")
test_product_ref = uid("product:FramePressTests.xctest")
file_refs.append(f'\t\t{app_product_ref} /* FramePress.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = FramePress.app; sourceTree = BUILT_PRODUCTS_DIR; }};')
file_refs.append(f'\t\t{test_product_ref} /* FramePressTests.xctest */ = {{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = FramePressTests.xctest; sourceTree = BUILT_PRODUCTS_DIR; }};')

# IDs for project objects
proj_id = uid("project:FramePress")
main_group_id = uid("group:main")
sources_group_id = uid("group:sources")
resources_group_id = uid("group:resources")
tests_group_id = uid("group:tests")
frameworks_group_id = uid("group:frameworks")
products_group_id = uid("group:products")

app_target_id = uid("target:FramePress")
test_target_id = uid("target:FramePressTests")
test_dep_id = uid("targetdep:FramePress")
test_proxy_id = uid("containerproxy:FramePress")

app_sources_phase = uid("phase:app:sources")
app_frameworks_phase = uid("phase:app:frameworks")
app_resources_phase = uid("phase:app:resources")
test_sources_phase = uid("phase:test:sources")
test_frameworks_phase = uid("phase:test:frameworks")

proj_cfg_list = uid("cfglist:project")
proj_debug_cfg = uid("cfg:project:debug")
proj_release_cfg = uid("cfg:project:release")

app_cfg_list = uid("cfglist:app")
app_debug_cfg = uid("cfg:app:debug")
app_release_cfg = uid("cfg:app:release")

test_cfg_list = uid("cfglist:test")
test_debug_cfg = uid("cfg:test:debug")
test_release_cfg = uid("cfg:test:release")

sources_children = "\n".join(
    f'\t\t\t\t{uid(f"fileref:{p}")} /* {os.path.basename(p)} */,' for p in all_app_swift
)
resources_children = "\n".join(
    [f'\t\t\t\t{uid(f"fileref:res:{p}")} /* {os.path.basename(p)} */,' for p, _ in resources] +
    [
        f'\t\t\t\t{uid("fileref:meta:FramePress/Resources/Info.plist")} /* Info.plist */,',
        f'\t\t\t\t{uid("fileref:meta:FramePress/Resources/FramePress.entitlements")} /* FramePress.entitlements */,',
    ]
)
tests_children = "\n".join(
    f'\t\t\t\t{uid(f"fileref:{p}")} /* {os.path.basename(p)} */,' for p in test_swift
)

pbxproj = f"""// !$*UTF8*$!
{{
	archiveVersion = 1;
	classes = {{
	}};
	objectVersion = 56;
	objects = {{

/* Begin PBXBuildFile section */
{chr(10).join(build_files)}
/* End PBXBuildFile section */

/* Begin PBXContainerItemProxy section */
		{test_proxy_id} /* PBXContainerItemProxy */ = {{
			isa = PBXContainerItemProxy;
			containerPortal = {proj_id} /* Project object */;
			proxyType = 1;
			remoteGlobalIDString = {app_target_id};
			remoteInfo = FramePress;
		}};
/* End PBXContainerItemProxy section */

/* Begin PBXFileReference section */
{chr(10).join(file_refs)}
/* End PBXFileReference section */

/* Begin PBXFrameworksBuildPhase section */
		{app_frameworks_phase} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
{chr(10).join(framework_refs)}
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{test_frameworks_phase} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
		{main_group_id} = {{
			isa = PBXGroup;
			children = (
				{sources_group_id} /* Sources */,
				{resources_group_id} /* Resources */,
				{tests_group_id} /* Tests */,
				{frameworks_group_id} /* Frameworks */,
				{products_group_id} /* Products */,
			);
			sourceTree = "<group>";
		}};
		{sources_group_id} /* Sources */ = {{
			isa = PBXGroup;
			children = (
{sources_children}
			);
			name = Sources;
			sourceTree = "<group>";
		}};
		{resources_group_id} /* Resources */ = {{
			isa = PBXGroup;
			children = (
{resources_children}
			);
			name = Resources;
			sourceTree = "<group>";
		}};
		{tests_group_id} /* Tests */ = {{
			isa = PBXGroup;
			children = (
{tests_children}
			);
			name = Tests;
			sourceTree = "<group>";
		}};
		{frameworks_group_id} /* Frameworks */ = {{
			isa = PBXGroup;
			children = (
{chr(10).join(framework_file_refs)}
			);
			name = Frameworks;
			sourceTree = "<group>";
		}};
		{products_group_id} /* Products */ = {{
			isa = PBXGroup;
			children = (
				{app_product_ref} /* FramePress.app */,
				{test_product_ref} /* FramePressTests.xctest */,
			);
			name = Products;
			sourceTree = "<group>";
		}};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
		{app_target_id} /* FramePress */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {app_cfg_list} /* Build configuration list for PBXNativeTarget "FramePress" */;
			buildPhases = (
				{app_sources_phase} /* Sources */,
				{app_frameworks_phase} /* Frameworks */,
				{app_resources_phase} /* Resources */,
			);
			buildRules = (
			);
			dependencies = (
			);
			name = FramePress;
			productName = FramePress;
			productReference = {app_product_ref} /* FramePress.app */;
			productType = "com.apple.product-type.application";
		}};
		{test_target_id} /* FramePressTests */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {test_cfg_list} /* Build configuration list for PBXNativeTarget "FramePressTests" */;
			buildPhases = (
				{test_sources_phase} /* Sources */,
				{test_frameworks_phase} /* Frameworks */,
			);
			buildRules = (
			);
			dependencies = (
				{test_dep_id} /* PBXTargetDependency */,
			);
			name = FramePressTests;
			productName = FramePressTests;
			productReference = {test_product_ref} /* FramePressTests.xctest */;
			productType = "com.apple.product-type.bundle.unit-test";
		}};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
		{proj_id} /* Project object */ = {{
			isa = PBXProject;
			attributes = {{
				BuildIndependentTargetsInParallel = 1;
				LastSwiftUpdateCheck = 1600;
				LastUpgradeCheck = 1600;
			}};
			buildConfigurationList = {proj_cfg_list} /* Build configuration list for PBXProject "FramePress" */;
			compatibilityVersion = "Xcode 14.0";
			developmentRegion = en;
			hasScannedForEncodings = 0;
			knownRegions = (
				en,
				Base,
			);
			mainGroup = {main_group_id};
			productRefGroup = {products_group_id} /* Products */;
			projectDirPath = "";
			projectRoot = "";
			targets = (
				{app_target_id} /* FramePress */,
				{test_target_id} /* FramePressTests */,
			);
		}};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
		{app_resources_phase} /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
{chr(10).join(app_resources_refs)}
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
		{app_sources_phase} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
{chr(10).join(app_sources_refs)}
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{test_sources_phase} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
{chr(10).join(test_sources_refs)}
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXSourcesBuildPhase section */

/* Begin PBXTargetDependency section */
		{test_dep_id} /* PBXTargetDependency */ = {{
			isa = PBXTargetDependency;
			target = {app_target_id} /* FramePress */;
			targetProxy = {test_proxy_id} /* PBXContainerItemProxy */;
		}};
/* End PBXTargetDependency section */

/* Begin XCBuildConfiguration section */
		{proj_debug_cfg} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ARCHS = arm64;
				CLANG_ENABLE_OBJC_ARC = YES;
				MACOSX_DEPLOYMENT_TARGET = 14.0;
				ONLY_ACTIVE_ARCH = YES;
				SDKROOT = macosx;
				SWIFT_VERSION = 6.0;
			}};
			name = Debug;
		}};
		{proj_release_cfg} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ARCHS = arm64;
				CLANG_ENABLE_OBJC_ARC = YES;
				MACOSX_DEPLOYMENT_TARGET = 14.0;
				SDKROOT = macosx;
				SWIFT_COMPILATION_MODE = wholemodule;
				SWIFT_VERSION = 6.0;
			}};
			name = Release;
		}};
		{app_debug_cfg} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				CODE_SIGN_ENTITLEMENTS = FramePress/Resources/FramePress.entitlements;
				CODE_SIGN_STYLE = Automatic;
				COMBINE_HIDPI_IMAGES = YES;
				ENABLE_HARDENED_RUNTIME = YES;
				INFOPLIST_FILE = FramePress/Resources/Info.plist;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/../Frameworks",
				);
				PRODUCT_BUNDLE_IDENTIFIER = com.framepress.app;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SWIFT_VERSION = 6.0;
			}};
			name = Debug;
		}};
		{app_release_cfg} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				CODE_SIGN_ENTITLEMENTS = FramePress/Resources/FramePress.entitlements;
				CODE_SIGN_STYLE = Automatic;
				COMBINE_HIDPI_IMAGES = YES;
				ENABLE_HARDENED_RUNTIME = YES;
				INFOPLIST_FILE = FramePress/Resources/Info.plist;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/../Frameworks",
				);
				PRODUCT_BUNDLE_IDENTIFIER = com.framepress.app;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SWIFT_VERSION = 6.0;
			}};
			name = Release;
		}};
		{test_debug_cfg} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				BUNDLE_LOADER = "$(TEST_HOST)";
				PRODUCT_BUNDLE_IDENTIFIER = com.framepress.tests;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SWIFT_VERSION = 6.0;
				TEST_HOST = "$(BUILT_PRODUCTS_DIR)/FramePress.app/Contents/MacOS/FramePress";
			}};
			name = Debug;
		}};
		{test_release_cfg} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				BUNDLE_LOADER = "$(TEST_HOST)";
				PRODUCT_BUNDLE_IDENTIFIER = com.framepress.tests;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SWIFT_VERSION = 6.0;
				TEST_HOST = "$(BUILT_PRODUCTS_DIR)/FramePress.app/Contents/MacOS/FramePress";
			}};
			name = Release;
		}};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
		{proj_cfg_list} /* Build configuration list for PBXProject "FramePress" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{proj_debug_cfg} /* Debug */,
				{proj_release_cfg} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{app_cfg_list} /* Build configuration list for PBXNativeTarget "FramePress" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{app_debug_cfg} /* Debug */,
				{app_release_cfg} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{test_cfg_list} /* Build configuration list for PBXNativeTarget "FramePressTests" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{test_debug_cfg} /* Debug */,
				{test_release_cfg} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
/* End XCConfigurationList section */
	}};
	rootObject = {proj_id} /* Project object */;
}}
"""

os.makedirs(PROJ_DIR, exist_ok=True)
with open(os.path.join(PROJ_DIR, "project.pbxproj"), "w", encoding="utf-8") as f:
    f.write(pbxproj)

schemes_dir = os.path.join(PROJ_DIR, "xcshareddata", "xcschemes")
os.makedirs(schemes_dir, exist_ok=True)
scheme_xml = f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "1600"
   version = "1.7">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{app_target_id}"
               BuildableName = "FramePress.app"
               BlueprintName = "FramePress"
               ReferencedContainer = "container:FramePress.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
         <TestableReference
            skipped = "NO">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{test_target_id}"
               BuildableName = "FramePressTests.xctest"
               BlueprintName = "FramePressTests"
               ReferencedContainer = "container:FramePress.xcodeproj">
            </BuildableReference>
         </TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      launchStyle = "0"
      useCustomWorkingDirectory = "NO"
      ignoresPersistentStateOnLaunch = "NO"
      debugDocumentVersioning = "YES"
      debugServiceExtension = "internal"
      allowLocationSimulation = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{app_target_id}"
            BuildableName = "FramePress.app"
            BlueprintName = "FramePress"
            ReferencedContainer = "container:FramePress.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
"""
with open(os.path.join(schemes_dir, "FramePress.xcscheme"), "w", encoding="utf-8") as f:
    f.write(scheme_xml)

print("Generated FramePress.xcodeproj successfully.")
