@testable import EarReader
import Foundation
import Library
import Playback
import SnapshotTesting
import SwiftData
import SwiftUI
import Testing
import UIKit

/// Key screens from the demo library, light and dark, at AX3 and with Increase Contrast (PLAN §7). Reduce Transparency
/// can't be forced in-process (no trait, read-only environment value), so it stays a manual check (docs/ACCESSIBILITY.md).
///
/// References are recorded on the CI simulator only, since rendering differs between Xcode versions: run the CI
/// workflow with `record`, or let a PR run record missing ones, then commit the `__Snapshots__` artifact.
/// Off unless `SNAPSHOT_TESTS` is set (CI sets it), so a local run on another Xcode doesn't fail.
/// Serialized: every test draws in the host app's one key window, and parallel tests shifted each other's layout.
@MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SNAPSHOT_TESTS"] != nil))
struct SnapshotTests {
    enum Variant: String, CaseIterable {
        case light, dark, lightAX3, darkAX3, increaseContrast
    }

    let container = try! LibraryStore.makeContainer(directory: nil) // swiftlint:disable:this force_try
    let player = PlayerController(engine: FakeEngine())

    init() async throws {
        DemoLibrary.seed(into: container.mainContext, now: Date(timeIntervalSince1970: 1_800_000_000))
        await player.load(hero.book, folder: .temporaryDirectory, at: hero.duration * 0.38)
    }

    var hero: BookRecord {
        // swiftlint:disable:next force_try force_unwrapping
        try! container.mainContext.fetch(FetchDescriptor<BookRecord>()).first { $0.id == DemoLibrary.heroID }!
    }

    @Test(arguments: Variant.allCases) func home(_ variant: Variant) {
        snapshot(HomeScreen(), variant)
    }

    @Test(arguments: Variant.allCases) func library(_ variant: Variant) {
        snapshot(LibraryScreen(), variant)
    }

    @Test(arguments: Variant.allCases) func `book detail`(_ variant: Variant) {
        snapshot(NavigationStack { BookDetailScreen(book: hero) }, variant)
    }

    @Test(arguments: Variant.allCases) func player(_ variant: Variant) {
        snapshot(FullPlayerScreen(), variant)
    }

    @Test(arguments: Variant.allCases) func chapters(_ variant: Variant) {
        snapshot(ChaptersSheet(), variant)
    }

    @Test(arguments: Variant.allCases) func `sleep timer`(_ variant: Variant) {
        snapshot(SleepTimerSheet(), variant)
    }

    private static func oneX(_ image: UIImage) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard // 8-bit sRGB: wide colour doubles the file size
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in image.draw(at: .zero) }
    }

    private func snapshot(_ view: some View, _ variant: Variant, testName: String = #function, line: UInt = #line) {
        let isDark = variant == .dark || variant == .darkAX3
        let isAX3 = variant == .lightAX3 || variant == .darkAX3
        let root = view
            .tint(Theme.primary)
            .environment(ImportCoordinator(container: container))
            .environment(LibraryHealth(container: container))
            .environment(player)
            .modelContainer(container)
        let traits = UITraitCollection { traits in
            traits.userInterfaceStyle = isDark ? .dark : .light
            traits.preferredContentSizeCategory = isAX3 ? .accessibilityExtraExtraLarge : .large
            traits.accessibilityContrast = variant == .increaseContrast ? .high : .normal
        }
        // Drawn in the host app's window: layer rendering drops glass and much of iOS 26's SwiftUI content.
        let window = Snapshotting<UIViewController, UIImage>.image(
            drawHierarchyInKeyWindow: true, precision: 0.99, perceptualPrecision: 0.98,
            size: CGSize(width: 402, height: 874), traits: traits, // iPhone 17 Pro size; CI runs iPhone 18 Pro
        )
        // ponytail: stored at 1× to keep references small (~3 MB for all); drop the map if diffs get hard to read
        let oneX = Snapshotting<UIViewController, UIImage>(pathExtension: "png", diffing: window.diffing) {
            window.snapshot($0).map(Self.oneX)
        }
        // The player's cover fills what the navigation bar leaves; captured before the bar settles, it comes out larger
        let settled = Snapshotting.wait(for: 0.3, on: oneX)
        assertSnapshot(
            of: UIHostingController(rootView: root),
            as: settled,
            named: variant.rawValue,
            testName: testName.components(separatedBy: "(").first ?? testName,
            line: line,
        )
    }
}
