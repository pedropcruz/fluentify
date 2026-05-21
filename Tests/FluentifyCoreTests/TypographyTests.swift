import XCTest
@testable import FluentifyCore

/// `Typography` is a pure, platform-neutral helper that maps two raw inputs
/// (input/output character count, and physical screen width) to font-size
/// multipliers. The View consumes these to keep text legible across a 13" MBP
/// and a 4K monitor without forcing the user into a settings panel.
final class TypographyTests: XCTestCase {

    // MARK: - Content-aware font size

    /// Short text reads like a headline — biggest font.
    func test_contentFontSize_shortText_isAtMaximum() {
        XCTAssertEqual(Typography.contentFontSize(forCharacterCount: 0), 28)
        XCTAssertEqual(Typography.contentFontSize(forCharacterCount: 12), 28)
        XCTAssertEqual(Typography.contentFontSize(forCharacterCount: 30), 28,
                       "30 chars is still in the headline band")
    }

    /// Between 30 and 100 chars the size interpolates linearly from 28 to 18.
    /// Mid-band (65 chars) should land roughly halfway.
    func test_contentFontSize_mediumText_interpolatesDownToBodySize() {
        XCTAssertEqual(Typography.contentFontSize(forCharacterCount: 65), 23, accuracy: 0.5)
        XCTAssertEqual(Typography.contentFontSize(forCharacterCount: 100), 18, accuracy: 0.01)
    }

    /// Between 100 and 400 chars the size eases down from body (18) to caption (14).
    func test_contentFontSize_longText_easesToCaptionSize() {
        XCTAssertEqual(Typography.contentFontSize(forCharacterCount: 250), 16, accuracy: 0.5)
        XCTAssertEqual(Typography.contentFontSize(forCharacterCount: 400), 14, accuracy: 0.01)
    }

    /// Beyond 400 chars the font floors at 13pt — small but still legible.
    /// A higher count must never make the font smaller than that floor.
    func test_contentFontSize_extraLongText_floorsAtThirteen() {
        XCTAssertEqual(Typography.contentFontSize(forCharacterCount: 800), 13)
        XCTAssertEqual(Typography.contentFontSize(forCharacterCount: 16_000), 13)
    }

    /// Curve must be monotonic non-increasing — a longer text never gets
    /// rendered with a bigger font than a shorter one.
    func test_contentFontSize_isMonotonicNonIncreasing() {
        let samples = [0, 10, 30, 50, 100, 200, 400, 800, 16_000]
        let sizes = samples.map { Typography.contentFontSize(forCharacterCount: $0) }
        for (a, b) in zip(sizes, sizes.dropFirst()) {
            XCTAssertGreaterThanOrEqual(a, b, "curve regressed between adjacent samples")
        }
    }

    // MARK: - Screen-size scale multiplier

    /// Standard MacBook Retina widths (13"–16" built-in) leave the multiplier at 1.0 —
    /// the design's base sizes already fit those displays.
    func test_screenScaleMultiplier_builtInMacBook_isOne() {
        XCTAssertEqual(Typography.screenScaleMultiplier(forScreenWidth: 1512), 1.0)
        XCTAssertEqual(Typography.screenScaleMultiplier(forScreenWidth: 1728), 1.0)
    }

    /// External Retina-class displays (older 4K running in HiDPI) get a gentle bump.
    func test_screenScaleMultiplier_externalRetina_isSlightlyLarger() {
        XCTAssertEqual(Typography.screenScaleMultiplier(forScreenWidth: 1920), 1.1, accuracy: 0.01)
    }

    /// 4K monitors running near-native (lots of logical points) get a real bump.
    func test_screenScaleMultiplier_fourK_native_isLarger() {
        XCTAssertEqual(Typography.screenScaleMultiplier(forScreenWidth: 2560), 1.3, accuracy: 0.01)
        XCTAssertEqual(Typography.screenScaleMultiplier(forScreenWidth: 2880), 1.3, accuracy: 0.01)
    }

    /// 5K+ and ultrawide native modes get the biggest bump.
    func test_screenScaleMultiplier_fiveKAndUp_isLargest() {
        XCTAssertEqual(Typography.screenScaleMultiplier(forScreenWidth: 3840), 1.5, accuracy: 0.01)
        XCTAssertEqual(Typography.screenScaleMultiplier(forScreenWidth: 5120), 1.5, accuracy: 0.01)
    }
}
