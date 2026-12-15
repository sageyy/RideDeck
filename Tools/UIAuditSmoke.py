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
            "RideDeck/Theme/GlassCard.swift": (r"else if #available\(iOS 26(?:\.0)?, \*\) \{\s*card\.glassEffect\(", 1),
            "RideDeck/Theme/GlassSurface.swift": (r"if #available\(iOS 26(?:\.0)?, \*\) \{\s*let glass = UIGlassEffect\(", 1),
            "RideDeck/Views/RideDockSelection.swift": (
                r"@available\(iOS 26\.0, \*\)\s*private struct DockLiquidSelection: View \{[\s\S]*?GlassEffectContainer\(", 4
            ),
        }
        direct = re.compile(r"\.glassEffect(?:ID|Transition)?\s*\(|\bUIGlass(?:Effect|ContainerEffect)\s*\(|\bGlassEffectContainer\s*[({]")
        observed = set()
        for path in (ROOT / "RideDeck").rglob("*.swift"):
            name = path.relative_to(ROOT).as_posix()
            src = read(name)
            if direct.search(src):
                self.assertIn(name, allowed)
                guard, count = allowed[name]
                self.assertRegex(src, guard)
                self.assertEqual(len(direct.findall(src)), count, name)
                observed.add(name)
            if "UIVisualEffectView" in src:
                self.assertEqual(name, "RideDeck/Theme/GlassSurface.swift")
        self.assertEqual(set(allowed), observed)

    def test_tab_scrollers_extend_to_the_view_bottom_and_use_actual_dock_coverage(self):
        for name in ("HomeViewController", "RecordsViewController", "RideDetailViewController", "TelemetryLayoutViewController"):
            path = f"RideDeck/ViewControllers/{name}.swift"
            with self.subTest(path=path):
                src = read(path)
                self.assertIn("scrollView.rd_reserveDock(in: self)", src)
                self.assertIn("scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor)", src)
                self.assertIn("scrollView.contentInsetAdjustmentBehavior = .always", src)
        host = read("RideDeck/ViewControllers/SettingsViewController.swift")
        self.assertIn("settingsPage.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)", host)
        for name in ("SettingsUI", "BMSCardOrderViewController"):
            src = read(f"RideDeck/Services/CarPlayCore/{name}.swift")
            self.assertIn("tableView.contentInsetAdjustmentBehavior = .always", src)
            self.assertIn("tableView.rd_reserveDock(in: self, spacing: GlassDesign.scrollTail)", src)
        self.assertIn("GlassTabHostingController(rootView:", read("RideDeck/ViewControllers/AboutViewController.swift"))
        swiftui = read("RideDeck/Theme/GlassCard.swift")
        self.assertNotIn("additionalSafeAreaInsets", swiftui)
        self.assertIn("Color.clear.frame(height: clearance)", swiftui)
        self.assertIn("GlassDesign.scrollBottomInset(viewportBottom: view.bounds.maxY", swiftui)
        self.assertRegex(swiftui, r"if #available\(iOS 26\.0, \*\) \{\s*page\.scrollEdgeEffectHidden\(true, for: \.bottom\)")
        release = read("RideDeck/Services/Releases/AppReleaseViews.swift")
        self.assertEqual(release.count("FloatingDockSpacer()"), 2)
        self.assertIn("ignoresSafeAreaEdges: floatingDockClearance > 0 ? [] : .all", release)
        helper = read("RideDeck/Views/UIKitHelpers.swift")
        self.assertIn("adjustedContentInset.bottom - contentInset.bottom", helper)
        self.assertIn("verticalScrollIndicatorInsets.bottom = target", helper)
        self.assertRegex(helper, r"if #available\(iOS 26\.0, \*\), dockTop != nil, !bottomEdgeEffect\.isHidden \{\s*bottomEdgeEffect\.isHidden = true")
        tab = read("RideDeck/ViewControllers/MainTabBarController.swift")
        self.assertIn("viewport.isDescendant(of: view)", tab)
        self.assertIn("dock.convert(dock.bounds, to: viewport).minY", tab)
        self.assertIn("dock.frame != measuredDockFrame || measuredTab !== selected", tab)
        self.assertNotIn("additionalSafeAreaInsets", tab)

    def test_dock_is_one_capsule_without_native_or_custom_underlay(self):
        tab = read("RideDeck/ViewControllers/MainTabBarController.swift")
        self.assertRegex(tab, r"if #available\(iOS 18\.0, \*\) \{\s*setTabBarHidden\(true, animated: false\)\s*\} else \{")
        self.assertIn("transparent.configureWithTransparentBackground()", tab)
        for state in ("standardAppearance", "scrollEdgeAppearance"):
            self.assertIn(f"tabBar.{state} = transparent", tab)
        self.assertIn("tabBar.isHidden = true", tab)
        self.assertIn("tabBar.isUserInteractionEnabled = false", tab)
        self.assertNotIn("UITabBar.appearance(", tab)
        self.assertIn("view.addSubview(dock)", tab)
        self.assertIn("constant: -GlassDesign.FloatingDock.bottomGap", tab)
        self.assertIn("constant: GlassDesign.FloatingDock.horizontalInset", tab)
        self.assertIn("constant: -GlassDesign.FloatingDock.horizontalInset", tab)
        dock = read("RideDeck/Views/RideTabDock.swift")
        self.assertEqual(dock.count("rd_applyCardStyle("), 1)
        self.assertIn("rd_applyCardStyle(radius: 0, role: .floatingDock)", dock)
        self.assertIn("DockLayout.cornerRadius(for: bounds.size)", dock)
        surface = read("RideDeck/Theme/GlassSurface.swift")
        self.assertNotIn(".floatingDock", re.search(r"var hasShadow: Bool \{([^\n]+)", surface)[1])
        self.assertIn("floatingDock ? .systemThinMaterial", surface)
        self.assertIn("floatingDock ? (dark ? dockStyle.legacyDarkTint : dockStyle.legacyLightTint)", surface)
        self.assertRegex(surface, r"backing\.contentView\.backgroundColor = newMode == \.legacyBlur\s*\? surface\.withAlphaComponent\(legacyTint\) : \.clear")
        self.assertIn("role == .floatingDock && mode == .legacyBlur", surface)
        self.assertIn("layer.shadowOpacity = castsLegacyDockShadow ?", surface)
        self.assertRegex(surface, r"if role\.hasShadow \|\| castsLegacyDockShadow \{\s*layer\.shadowPath = UIBezierPath\(roundedRect: bounds,")
        self.assertRegex(surface, r"if #available\(iOS 26\.0, \*\), floatingDock \{\s*backing\.cornerConfiguration = \.capsule\(\)")

        self.assertIn("updateDockGlint(visible: floatingDock && newMode == .legacyBlur", surface)

    def test_dock_selection_is_decorative_and_ride_stays_above_it(self):
        tab = read("RideDeck/ViewControllers/MainTabBarController.swift")
        self.assertIn("viewControllers = [home, records, ridePlaceholder, settings, mine]", tab)
        for label in ("爱车", "记录", "骑行", "设置", "我的"):
            self.assertIn(f'UITabBarItem(title: "{label}"', tab)
        self.assertRegex(tab, r"if viewController === ridePlaceholder \{\s*openRideHUD\(\)\s*return false")
        dock = read("RideDeck/Views/RideTabDock.swift")
        self.assertEqual(dock.count("let selectionTrack = RideDockSelectionView()"), 1)
        self.assertLess(dock.index("rd_applyCardStyle("), dock.index("addSubview(selectionTrack)"))
        self.assertLess(dock.index("addSubview(selectionTrack)"), dock.index("rd_fill(with: row"))
        self.assertIn("index != rideIndex, index != selectionIndex else { return }", dock)
        self.assertIn("row.alignment = .fill", dock)
        self.assertIn("let slot = button.convert(button.bounds, to: self)", dock)
        self.assertIn("DockLayout.selectionFrame(in: slot, dockBounds: bounds)", dock)
        self.assertRegex(dock, r"row\.layoutIfNeeded\(\)\s*placeSelectionIndicator\(animated: false\)")
        button = dock.split("private final class RideTabButton", maxsplit=1)[1]
        self.assertNotIn(".glassEffect", button)
        self.assertRegex(button, r"if isRide \{\s*let rideBadge = RideDockBadge\(\)")
        self.assertIn("rideBadge.heightAnchor.constraint(equalTo: rideBadge.widthAnchor)", button)
        self.assertIn("rideBadge.backgroundColor = Theme.color(GlassDesign.action)", button)
        self.assertIn("stack.centerYAnchor.constraint(equalTo: centerYAnchor)", button)
        self.assertIn("stack.spacing = DockLayout.labelGap", button)
        self.assertIn("isSelected ? .label : Theme.dynamicColor", button)
        self.assertIn("glyph.tintColor = isRide ? .white : foreground", button)

    def test_dock_morph_uses_native_geometry_or_one_interruptible_legacy_lens(self):
        selection = read("RideDeck/Views/RideDockSelection.swift")
        self.assertIn("isUserInteractionEnabled = false", selection)
        self.assertIn("accessibilityElementsHidden = true", selection)
        self.assertIn("clipsToBounds = true", selection)
        self.assertIn("guard next != target else { return }", selection)
        self.assertRegex(selection, r"if #available\(iOS 26\.0, \*\), next == \.liquidGlass \{\s*let state = DockLiquidSelectionState")
        native = selection.split("private struct DockLiquidSelection: View", 1)[1].split("private final class DockLegacySelection", 1)[0]
        self.assertIn("GlassEffectContainer(spacing: geometry.size.width)", native)
        self.assertIn("if let target = presentation.target", native)
        self.assertIn(".glassEffect(.regular, in: Capsule(style: .continuous))", native)
        self.assertNotIn(".tint(", native)
        self.assertIn('.glassEffectID("dock-selection", in: namespace)', native)
        self.assertIn(".glassEffectTransition(.matchedGeometry)", native)
        self.assertRegex(native, r"\.id\(target\.index\)\s*\.transition\(\.identity\)")
        self.assertIn(".keyframeAnimator(", native)
        self.assertIn("window != nil && !UIAccessibility.isReduceMotionEnabled", selection)
        self.assertIn("UIAccessibility.reduceTransparencyStatusDidChangeNotification", selection)
        self.assertIn("legacy?.move(to: target.frame, animated: false)", selection)
        self.assertIn("transaction.disablesAnimations = true", selection)
        self.assertIn("let visible = layer.presentation() ?? layer", selection)
        self.assertIn('CASpringAnimation(keyPath: keyPath)', selection)
        self.assertIn('CAKeyframeAnimation(keyPath: "transform.scale.x")', selection)
        for per_frame_driver in ("CADisplayLink", "Timer.scheduledTimer"):
            self.assertNotIn(per_frame_driver, selection)

    def test_smart_lean_calibration_is_automatic_and_ride_scoped(self):
        overlay = read("RideDeck/Views/LeanCalibrationView.swift")
        for label in ("智能校准", "智能倾角校准", "开始骑行", "返回", "跳过", "1 直立取样", "2 左倾取样"):
            self.assertIn(f'"{label}"', overlay)
        self.assertNotIn("确认直立", overlay)
        self.assertIn("LeanMountPreset.allCases.map", overlay)
        self.assertIn("accessibilityViewIsModal = true", overlay)
        self.assertIn("onSkip?(selectedPreset, renderedStatus != nil)", overlay)

        hud = read("RideDeck/ViewControllers/RideHUDViewController.swift")
        self.assertIn("overlay.window != nil", hud)
        self.assertIn("remember: fromSmart ? nil : preset", hud)
        resign = hud.split("case UIApplication.willResignActiveNotification:", 1)[1].split("case UIApplication.didEnterBackgroundNotification:", 1)[0]
        self.assertIn("setStatusAnimationsEnabled(false)", resign)
        self.assertIn("if smartCalibrationID != nil, !CarPlayService.shared.canGuideLeanCalibration {\n"
                      "                abandonSmartCalibration(returnToMounts: true)", resign)
        disappear = hud.split("override func viewWillDisappear", 1)[1].split("deinit", 1)[0]
        self.assertIn("abandonSmartCalibration(returnToMounts: true)", disappear)
        self.assertIn("pendingLeanReference = nil", hud)
        self.assertIn("using: .smart(pendingLeanReference.reference)", hud)
        self.assertIn("smartCalibrationID == id", hud)
        self.assertNotIn("save(nil,", hud)

        telemetry = read("RideDeck/Services/Telemetry.swift")
        self.assertIn("guard !RideRecorder.shared.snapshot.isRecording else { return }", telemetry)
        self.assertIn("request.id == id else { return }", telemetry)
        self.assertIn("motion.deviceMotionUpdateInterval = 1.0 / 30.0", telemetry)
        sampling = telemetry.split("private func handleCalibration", 1)[1].split("private func failCapture", 1)[0]
        self.assertNotIn("leanBasis", sampling, "sampling cannot install the taught transform")
        recorder = read("RideDeck/Services/RideRecorder.swift")
        finish = recorder.split("func finish()", 1)[1].split("func resumeDraft()", 1)[0]
        self.assertEqual(finish.count("endLeanSession()"), 2)
        self.assertIn("beginRide(using: .preset(preset), useRecentFallback: false)", recorder)

    def test_calibration_projection_uses_existing_output_without_controls(self):
        car_play = read("RideDeck/Services/CarPlayService.swift")
        self.assertIn("TelemetryService.shared.calibrationStatus", car_play)
        self.assertIn("LeanCalibrationInstrumentOverlay.shared.update(nil, reduceMotion: false)", car_play)
        server = read("RideDeck/Services/CarPlayCore/VideoOutputServer.swift")
        for command in ("touches", "control"):
            self.assertIn(f'case "{command}":\n            guard leanCalibrationStatus == nil else {{ return }}', server)
        self.assertIn("for client in self.visibleReadoutViewers { self.sendLeanCalibration(to: client) }", server)
        instrument = read("RideDeck/Services/CarPlayCore/LeanCalibrationInstrumentOverlay.swift")
        self.assertIn("guard let presentation else { return nil }", instrument)
        self.assertIn("cachedCard", instrument)
        self.assertNotIn("Timer", instrument)
        self.assertNotIn("CVPixelBufferCreate", instrument)

    def test_locked_calibration_requires_a_readable_projection(self):
        hud = read("RideDeck/ViewControllers/RideHUDViewController.swift")
        self.assertIn("case .smart: guard presentation != .unavailable, smartCalibrationID != nil", hud)
        self.assertIn("if self.calibrationPresentation(for: overlay) == .phone { overlay.render(update.status) }", hud)
        self.assertIn("case .leanCalibrationDisplayChanged:\n            reconcileBackgroundCalibration()", hud)
        background = hud.split("private func reconcileBackgroundCalibration()", 1)[1].split("private func resumePhoneCalibration()", 1)[0]
        self.assertIn("!inForeground, smartCalibrationID != nil", background)
        self.assertIn("CarPlayService.shared.canGuideLeanCalibration", background)
        self.assertIn("abandonSmartCalibration(returnToMounts: true)", background)
        resume = hud.split("private func resumePhoneCalibration()", 1)[1].split("private func startSmartCalibration", 1)[0]
        self.assertIn("TelemetryService.shared.calibrationStatus", resume)
        self.assertIn("startPendingCalibratedRide()", resume)

        service = read("RideDeck/Services/CarPlayService.swift")
        self.assertIn("isRunning && isConnected && receiver != nil && calibrationDisplayConnected && canRun", service)
        self.assertIn("setCalibrationDisplayConnected(false)", service)
        self.assertIn("transport != .kove800XEY", service)
        self.assertNotIn("beginBackgroundTask", service)
        browser = read("RideDeck/Services/CarPlayCore/VideoOutputServer.swift")
        visibility = browser.split('case "readoutVisibility":', 1)[1].split('case "audio":', 1)[0]
        self.assertIn("updateRemoteCalibrationViewer()", visibility)
        self.assertIn('!peer.hasPrefix("127.") && !localViewerAddresses.contains(peer)', browser)

    def test_key_controls_use_shared_style(self):
        expected = {
            "ViewControllers/HomeViewController.swift": ["RDAdaptiveGrid()", "switchButton.rd_style(.secondary", "castButton.rd_style(.primary", "castPreview.rd_applyCardStyle"],
            "ViewControllers/RecordsViewController.swift": ["RDAdaptiveGrid()", "manageButton.rd_style", "UIView.rd_card(role: .row)"],
            "ViewControllers/RideDetailViewController.swift": ["mapButtons.rd_applyCardStyle", "timelineButton.rd_style", "navigateButton.rd_style"],
            "Services/CarPlayCore/SettingsUI.swift": ["GlassListStyle.style", "SettingsValueStack", "indicator.rd_applyCardStyle"],
            "ViewControllers/MineViewController.swift": ["profileCard = UIView.rd_card()", "appNameLabel.rd_useFont"],
            "ViewControllers/RideHUDViewController.swift": ["mapModeButton.rd_style(.focusSecondary", "toastSurface = UIView.rd_card", "dockViewport.frameLayoutGuide"],
            "Views/LeanCalibrationView.swift": ["role: .focusCard", "isSelected ? .focusSelection : .focusInset", "actionButton.rd_style(.primary", "scroll.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor)"],
            "Views/RideTabDock.swift": ["rd_applyCardStyle", "caption.rd_useFont", "caption.numberOfLines = 2"],
        }
        for path, fragments in expected.items():
            source = read("RideDeck/" + path)
            for fragment in fragments:
                self.assertIn(fragment, source, path)

    def test_vehicle_output_settings_use_the_same_icon_tile(self):
        settings = read("RideDeck/ViewControllers/SettingsViewController.swift")
        vehicle_edit = read("RideDeck/ViewControllers/VehicleManagementViewController.swift")
        self.assertIn('.page("当前车辆的输出设置", icon: ("airplayvideo", .systemOrange),', settings)
        self.assertIn('.page("投屏画面与输出", icon: ("airplayvideo", .systemOrange),', vehicle_edit)

    def test_symbol_controls_keep_native_buttons_in_front_of_the_material(self):
        helpers = read("RideDeck/Views/UIKitHelpers.swift")
        symbol_control = helpers.split("final class RDSymbolControl: UIView", 1)[1].split("final class RDAdaptiveGrid", 1)[0]
        self.assertIn("let button = UIButton(type: .system)", symbol_control)
        self.assertLess(symbol_control.index("rd_applyCardStyle(radius: radius, role: role)"),
                        symbol_control.index("rd_fill(with: button)"))
        self.assertNotIn("button.rd_applyCardStyle", symbol_control)
        self.assertNotIn("button.rd_style", symbol_control)
        self.assertIn("UIButton.Configuration.plain()", symbol_control)
        self.assertIn("config.image = UIImage(systemName: symbol)", symbol_control)
        self.assertIn("config.baseForegroundColor = foreground", symbol_control)
        self.assertIn("button.configuration = config", symbol_control)

    def test_detail_header_reuses_symbol_controls_and_original_actions(self):
        detail = read("RideDeck/ViewControllers/RideDetailViewController.swift")
        for control, symbol, action in (("backControl", "chevron.left", "closeDetail"),
                                        ("shareControl", "square.and.arrow.up", "shareData(_:)")):
            with self.subTest(control=control):
                self.assertIn(f'{control} = RDSymbolControl(symbol: "{symbol}"', detail)
                self.assertIn(f"{control}.button.addTarget(self, action: #selector({action})", detail)
        self.assertIn("RideSharing.present(alert, from: self, anchor: sender)", detail)

    def test_focus_hud_symbol_controls_keep_their_slots_and_actions(self):
        hud = read("RideDeck/ViewControllers/RideHUDViewController.swift")
        controls = (("closeControl", "chevron.backward", "confirmExit"),
                    ("mapSwitchControl", "airplayvideo", "toggleLayer"),
                    ("menuControl", "slider.horizontal.3", "toggleDock"))
        for control, symbol, action in controls:
            with self.subTest(control=control):
                self.assertIn(f'{control} = RDSymbolControl(symbol: "{symbol}"', hud)
                self.assertIn(f"{control}.button.addTarget(self, action: #selector({action})", hud)
        self.assertIn("topPillStack.setItems([speedPill, leanPill, gPill, mapSwitchControl]", hud)
        self.assertIn('let icon = isShowingCarPlay ? "map" : "airplayvideo"', hud)
        self.assertIn("mapSwitchControl.setSymbol(icon, foreground: foreground)", hud)
        self.assertIn("menuControl.rd_applyCardStyle(radius: GlassDesign.Focus.menuSize / 2, role: paused ? .focusInset : .action)", hud)
        self.assertIn("dockViewport.bottomAnchor.constraint(equalTo: menuControl.topAnchor", hud)

    def test_app_theme_menu_follows_the_scene_or_keeps_the_saved_override(self):
        settings = read("RideDeck/ViewControllers/SettingsViewController.swift")
        theme = read("RideDeck/Theme/Theme.swift")
        scene = read("RideDeck/AppDelegate.swift")
        self.assertIn(r"ChoiceMenu(items: AppTheme.allCases.map(\.title))", settings)
        self.assertIn('.control("主题样式", icon:', settings)
        self.assertIn("Theme.shared.current = themes[sender.selectedSegmentIndex]", settings)
        self.assertIn("firstIndex(of: Theme.shared.current)", settings)
        self.assertIn('storageKey = "ridedeck.theme"', theme)
        self.assertIn("case .automatic: return .unspecified", theme)
        self.assertIn("window?.overrideUserInterfaceStyle = current.interfaceStyle", theme)
        self.assertIn("guard wasDark != isDark else { return }", theme)
        self.assertIn("scene.registerForTraitChanges([UITraitUserInterfaceStyle.self])", scene)
        self.assertIn("style != previousTraitCollection.userInterfaceStyle", scene)
        self.assertRegex(scene, r"func sceneWillEnterForeground.*\{\s*RenderState.setBackground\(false\)\s*"
                                r"if let scene = scene as\? UIWindowScene \{\s*Theme.shared.updateSystemAppearance")
        self.assertIn('.control("主页显示天气", icon: ("cloud.sun.fill", theme.blue), homeWeatherSwitch)', settings)
        self.assertIn("SettingsStore.shared.homeWeatherEnabled = sender.isOn", settings)

    def test_native_gravity_directions_share_the_red_heavy_number_style(self):
        telemetry = read("RideDeck/Services/TelemetryLayout.swift")
        draw = telemetry.split("private static func drawGravity(", 1)[1].split("static let gravityMarkerImage", 1)[0]
        self.assertIn("gravityNumberColor = UIColor(red: 1, green: 100.0 / 255, blue: 108.0 / 255, alpha: 1)", telemetry)
        self.assertIn("monospacedSystemFont(ofSize: 20 * u, weight: .heavy)", draw)
        self.assertIn(".foregroundColor: gravityNumberColor", draw)
        self.assertIn(".strokeColor: gravityNumberOutline", draw)
        for direction in ("top", "bottom", "left", "right"):
            self.assertIn(f"number(dial.{direction},", draw)
        self.assertIn("let color = dial.isWarning ? TelemetryAccent.danger.color : TelemetryAccent.normal.color", draw)

    def test_home_carplay_action_precedes_a_connected_only_preview(self):
        home = read("RideDeck/ViewControllers/HomeViewController.swift")
        build = home.split("private func buildCastCard()", 1)[1].split("private func buildRecentCard()", 1)[0]
        refresh = home.split("private func refreshCarPlay()", 1)[1].split("private func attachCarPlayPreview(", 1)[0]
        self.assertIn("UIStackView(arrangedSubviews: [header, castButton, castHintLabel, castPreview])", build)
        self.assertIn("castPreview.isHidden = true", build)
        self.assertNotIn("castPlaceholder", home)
        self.assertIn("previewHeight.priority = UILayoutPriority(999)", build)
        self.assertIn("castButton.addTarget(self, action: #selector(startOneTap)", build)
        self.assertIn('castButton.setTitle("一键启动", for: .normal)', build)
        self.assertIn('connected ? "断开 CarPlay" : running ? "停止投屏" : "一键启动"', refresh)
        self.assertIn("castHintLabel.text = status", refresh)
        self.assertIn("castHintLabel.isHidden = castHintLabel.text == nil", refresh)
        self.assertIn("castPreview.isHidden = !connected", refresh)
        self.assertIn("attachCarPlayPreview(connected: connected)", refresh)

    def test_detail_close_returns_to_its_source_without_selecting_a_tab(self):
        home = read("RideDeck/ViewControllers/HomeViewController.swift")
        records = read("RideDeck/ViewControllers/RecordsViewController.swift")
        detail = read("RideDeck/ViewControllers/RideDetailViewController.swift")
        self.assertIn("pushViewController(RideDetailViewController(record: latestRide)", home)
        self.assertIn("pushViewController(detail, animated: true)", records)
        show_records = home.split("func showRecords()", 1)[1].split("// MARK:", 1)[0]
        self.assertIn("tabBarController.selectedIndex = 1", show_records)
        close = detail.split("func closeDetail()", 1)[1].split("func deleteRecord()", 1)[0]
        self.assertIn("navigationController.topViewController === self", close)
        self.assertIn("popViewController(animated: true)", close)
        self.assertIn("dismiss(animated: true)", close)
        self.assertNotIn("selectedIndex", detail)
        self.assertNotIn("selectedViewController", detail)
        for control in ("backControl.button", "footerBackButton"):
            self.assertIn(f"{control}.addTarget(self, action: #selector(closeDetail)", detail)

    def test_detail_edge_swipe_reuses_close_and_leaves_other_gestures_intact(self):
        detail = read("RideDeck/ViewControllers/RideDetailViewController.swift")
        self.assertIn("pan.edges = .left", detail)
        self.assertIn("view.addGestureRecognizer(backSwipe)", detail)
        self.assertIn("target === mapView || target is UIControl { return false }", detail)
        self.assertNotIn("interactivePopGestureRecognizer?.delegate =", detail)
        self.assertRegex(detail, r"if #available\(iOS 26\.0, \*\), other === navigationController\?\.interactiveContentPopGestureRecognizer")
        swipe = detail.split("func handleBackSwipe(", 1)[1].split("private func closeDetail()", 1)[0]
        self.assertIn("gesture.state == .ended, canSwipeBack", swipe)
        self.assertIn("closeDetail()", swipe)

    def test_picture_in_picture_switch_controls_pip_without_resetting_carplay(self):
        settings = read("RideDeck/ViewControllers/SettingsViewController.swift")
        service = read("RideDeck/Services/CarPlayService.swift")
        controller = read("RideDeck/Services/CarPlayCore/CarPlayPictureInPicture.swift")
        self.assertIn('.control("显示画中画", icon: ("pip", theme.blue), pictureInPictureSwitch)', settings)
        self.assertIn("pictureInPictureSwitch.setOn(settings.pictureInPictureEnabled", settings)
        self.assertIn("SettingsStore.shared.pictureInPictureEnabled = sender.isOn", settings)
        self.assertRegex(service, r"if key == SettingsStore\.pictureInPictureKey \{\s*self\.updatePictureInPictureConfiguration\(\)\s*return")
        auto = service.split("private func updatePictureInPictureConfiguration()", 1)[1].split("private func preparePictureInPicture()", 1)[0]
        self.assertRegex(auto, r"guard settings\.pictureInPictureEnabled, receiver != nil else \{\s*pictureInPicture\?\.stop\(\)\s*return")
        self.assertIn("pictureInPicture?.setAutomatic(settings.keepAliveCarPlay)", auto)
        manual = service.split("func startPictureInPicture(", 1)[1].split("func stopPictureInPicture()", 1)[0]
        self.assertIn("guard settings.pictureInPictureEnabled else", manual)
        self.assertIn("pictureInPicture.start(onFailure: onFailure)", manual)
        self.assertRegex(controller, r"func stop\(\) \{\s*acceptsStarts = false\s*setAutomatic\(false\)\s*clearStartState\(\)\s*stopActive\(\)")
        self.assertIn("reportFailure?(message)", controller)
        self.assertIn("self?.pictureInPicture?.sourceMayBeReady()", service)
        for name in ("RideHUDViewController", "RDCarPlayDisplayViewController"):
            screen = read(f"RideDeck/ViewControllers/{name}.swift")
            self.assertIn("pipButton.isHidden = !SettingsStore.shared.pictureInPictureEnabled", screen)
            self.assertIn("service.startPictureInPicture { [weak self] message in", screen)
        hud = read("RideDeck/ViewControllers/RideHUDViewController.swift")
        self.assertRegex(hud, r"if service.isConnected \{\s*if isShowingCarPlay \{ refreshCarPlayLayer\(\) \} else \{ switchToCarPlay\(\) \}\s*view\.layoutIfNeeded\(\)\s*\}\s*service\.startPictureInPicture")

    def test_music_is_not_interrupted_by_handlebar_media_session(self):
        capture = read("RideDeck/Services/CarPlayCore/HandlebarKeyStore.swift")
        keep_alive = read("RideDeck/Services/CarPlayCore/BackgroundKeepAlive.swift")
        hold = capture.split("private func holdAudioSession()", 1)[1].split("private func startMediaWatchdog()", 1)[0]
        self.assertIn("guard !session.isOtherAudioPlaying else", hold)
        self.assertIn("BackgroundKeepAlive.prefersMixWithOthers = true", hold)
        watchdog = capture.split("private func startMediaWatchdog()", 1)[1].split("private func releaseAudioSession()", 1)[0]
        self.assertIn("if AVAudioSession.sharedInstance().isOtherAudioPlaying", watchdog)
        self.assertIn("self.yieldAudioSession()", watchdog)
        self.assertIn("private func yieldAudioSession()", capture)
        interruption = capture.split("@objc private func handleInterruption", 1)[1].split("private static func silentWave", 1)[0]
        self.assertIn("if keepAlivePlayer != nil { yieldAudioSession() }", interruption)
        now_playing = capture.split("func refreshNowPlaying()", 1)[1].split("private func clearNowPlaying()", 1)[0]
        self.assertIn("guard !AVAudioSession.sharedInstance().isOtherAudioPlaying else { return }", now_playing)
        revive = keep_alive.split("private func revive(reason: String)", 1)[1].split("private func play(reason: String?)", 1)[0]
        self.assertIn("guard !AVAudioSession.sharedInstance().isOtherAudioPlaying else { return }", revive)

    def test_picture_in_picture_keeps_receiving_frames_while_system_window_is_active(self):
        surface = read("RideDeck/Services/CarPlayCore/H264Surface.swift")
        pip = read("RideDeck/Services/CarPlayCore/CarPlayPictureInPicture.swift")
        service = read("RideDeck/Services/CarPlayService.swift")
        self.assertIn("var pictureInPictureActive = false", surface)
        self.assertIn("} else if #available(iOS 17.4, *), !pictureInPictureActive {", surface)
        self.assertIn("if #available(iOS 17.4, *), !pictureInPictureActive, !display.isReadyForDisplay", surface)
        self.assertIn("acceptsStarts && (waitingForReadiness || isStarting || isActive || awaitingSystemStart)", pip)
        self.assertIn("surface.pictureInPictureActive = true", pip)
        self.assertIn("surface.pictureInPictureActive = false", pip)
        self.assertIn("skippedLocalVideo = UIApplication.shared.applicationState == .background && !keepsLocalVideo", service)

    def test_check_update_falls_back_without_manifest_and_release_uploads_it(self):
        about = read("RideDeck/ViewControllers/AboutViewController.swift")
        self.assertIn("let service = AppReleaseService()", about)
        self.assertIn("release = try await service.latest()", about)
        self.assertIn("} catch ReleaseError.missingMetadata {", about)
        self.assertIn("release = try await service.publishedRelease()", about)
        self.assertIn("ReleaseDetailView(release: release", about)
        workflow = read(".github/workflows/ios-build.yml")
        self.assertIn("python3 ../Tools/make_ios_update.py", workflow)
        self.assertIn('"release-build/ios-update.json"', workflow)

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
