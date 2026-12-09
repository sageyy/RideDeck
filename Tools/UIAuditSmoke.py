"""Source-level guardrails; these do not measure the rendered UIKit or SwiftUI layout."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]


def read(path):
    return (ROOT / path).read_text(encoding="utf-8-sig")


class UIAuditSmoke(unittest.TestCase):
    def test_material_api_is_local_and_guarded(self):
        allowed = {
            "RideDeck/Theme/GlassCard.swift": r"else if #available\(iOS 26(?:\.0)?, \*\) \{\s*card\.glassEffect\(",
            "RideDeck/Theme/GlassSurface.swift": r"if #available\(iOS 26(?:\.0)?, \*\) \{\s*let glass = UIGlassEffect\(",
        }
        direct = re.compile(r"\.glassEffect\s*\(|\bUIGlass(?:Effect|ContainerEffect)\s*\(|\bGlassEffectContainer\s*[({]")
        observed = set()
        for path in (ROOT / "RideDeck").rglob("*.swift"):
            name = path.relative_to(ROOT).as_posix()
            src = read(name)
            if direct.search(src):
                self.assertIn(name, allowed)
                self.assertRegex(src, allowed[name])
                self.assertEqual(len(direct.findall(src)), 1, name)
                observed.add(name)
            if "UIVisualEffectView" in src:
                self.assertEqual(name, "RideDeck/Theme/GlassSurface.swift")
        self.assertEqual(set(allowed), observed)

    def test_tab_scrollers_use_actual_dock_coverage(self):
        for name in ("HomeViewController", "RecordsViewController", "RideDetailViewController", "TelemetryLayoutViewController"):
            path = f"RideDeck/ViewControllers/{name}.swift"
            with self.subTest(path=path):
                src = read(path)
                self.assertIn("scrollView.rd_reserveDock(in: self)", src)
                self.assertIn("scrollView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)", src)
        host = read("RideDeck/ViewControllers/SettingsViewController.swift")
        self.assertIn("settingsPage.view.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)", host)
        for name in ("SettingsUI", "BMSCardOrderViewController"):
            self.assertIn("tableView.rd_reserveDock(in: self, spacing: GlassDesign.scrollTail)",
                          read(f"RideDeck/Services/CarPlayCore/{name}.swift"))
        self.assertIn("GlassTabHostingController(rootView:", read("RideDeck/ViewControllers/AboutViewController.swift"))
        helper = read("RideDeck/Views/UIKitHelpers.swift")
        self.assertIn("adjustedContentInset.bottom - contentInset.bottom", helper)
        self.assertIn("verticalScrollIndicatorInsets.bottom = target", helper)
        tab = read("RideDeck/ViewControllers/MainTabBarController.swift")
        self.assertIn("viewport.isDescendant(of: view)", tab)
        self.assertIn("dock.convert(dock.bounds, to: viewport).minY", tab)
        self.assertRegex(tab, r"if #available\(iOS 18\.0, \*\) \{ setTabBarHidden")

    def test_key_controls_use_shared_style(self):
        expected = {
            "ViewControllers/HomeViewController.swift": ["RDAdaptiveGrid()", "switchButton.rd_style(.secondary", "castButton.rd_style(.primary", "castPreview.rd_applyCardStyle"],
            "ViewControllers/RecordsViewController.swift": ["RDAdaptiveGrid()", "manageButton.rd_style", "UIView.rd_card(role: .row)"],
            "ViewControllers/RideDetailViewController.swift": ["mapButtons.rd_applyCardStyle", "timelineButton.rd_style", "navigateButton.rd_style"],
            "Services/CarPlayCore/SettingsUI.swift": ["GlassListStyle.style", "SettingsValueStack", "indicator.rd_applyCardStyle"],
            "ViewControllers/MineViewController.swift": ["profileCard = UIView.rd_card()", "appNameLabel.rd_useFont"],
            "ViewControllers/RideHUDViewController.swift": ["closeButton.rd_style(.focusIcon", "mapModeButton.rd_style(.focusSecondary", "toastSurface = UIView.rd_card", "dockViewport.frameLayoutGuide"],
            "Views/LeanCalibrationView.swift": ["role: .focusCard", "isSelected ? .focusSelection : .focusInset", "actionButton.rd_style(.primary", "scroll.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor)"],
            "Views/RideTabDock.swift": ["rd_applyCardStyle", "caption.rd_useFont", "caption.numberOfLines = 2"],
        }
        for path, fragments in expected.items():
            source = read("RideDeck/" + path)
            for fragment in fragments:
                self.assertIn(fragment, source, path)

    def test_deployment_and_workflow(self):
        workflow = read(".github/workflows/ios-build.yml")
        self.assertRegex(workflow, r"DEVELOPER_DIR: /Applications/Xcode_26\.[0-9]+\.app/Contents/Developer")
        self.assertIn("'ui/**'", workflow)
        self.assertIn("info.get('MinimumOSVersion') != '16.0'", workflow)
        self.assertIn("startswith('iphoneos26.')", workflow)
        settings = re.findall(r'IPHONEOS_DEPLOYMENT_TARGET = "([^"]+)"', read("RideDeck.xcodeproj/project.pbxproj"))
        self.assertGreater(len(settings), 0)
        self.assertEqual(set(settings), {"16.0"})


if __name__ == "__main__":
    unittest.main()
