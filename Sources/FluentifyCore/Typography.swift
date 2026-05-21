import Foundation

/// Pure, platform-neutral type-scale helpers. The View consumes these to keep
/// text legible across a 13" MacBook and a 4K external monitor without forcing
/// the user into a settings panel — both axes (content length, screen size)
/// adapt automatically.
public enum Typography {

    /// Maps `n` (character count of the input or output) to a font size in
    /// points. Short text reads like a headline (28pt), long text floors at
    /// 13pt — still legible but lets ~16 000 chars fit on screen.
    public static func contentFontSize(forCharacterCount n: Int) -> Double {
        let n = max(0, n)
        switch n {
        case ...30:   return 28
        case 31...100: return linearInterpolate(n, fromX: 30,  toX: 100, fromY: 28, toY: 18)
        case 101...400: return linearInterpolate(n, fromX: 100, toX: 400, fromY: 18, toY: 14)
        default:      return 13
        }
    }

    /// Maps an `NSScreen.frame.width` (logical points) to a global UI
    /// multiplier. Built-in MacBook displays stay at 1.0; bigger screens
    /// scale up so chrome doesn't shrink into nothing on a 4K monitor.
    public static func screenScaleMultiplier(forScreenWidth width: Double) -> Double {
        switch width {
        case ..<1800:  return 1.0
        case 1800..<2400: return 1.1
        case 2400..<3200: return 1.3
        default:       return 1.5
        }
    }

    private static func linearInterpolate(
        _ x: Int, fromX x0: Int, toX x1: Int, fromY y0: Double, toY y1: Double
    ) -> Double {
        let t = Double(x - x0) / Double(x1 - x0)
        return y0 + (y1 - y0) * t
    }
}
