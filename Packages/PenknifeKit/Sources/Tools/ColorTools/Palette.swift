import Foundation

/// Changes to the saved palette, kept apart from the screens so they can
/// be tested. The palette is stored under ``ColorPickerSettings/paletteKey``.
public enum Palette {
    /// `palette` with `color` added at the start, unless the same color is
    /// already saved (then it moves to the start). At most
    /// ``ColorPickerSettings/maxPaletteColors`` are kept; the oldest go.
    public static func adding(_ color: ColorValue, to palette: [SavedColor]) -> [SavedColor] {
        var result = palette
        if let index = result.firstIndex(where: { isSame($0.color, color) }) {
            let existing = result.remove(at: index)
            result.insert(existing, at: 0)
        } else {
            result.insert(SavedColor(color: color), at: 0)
        }
        return Array(result.prefix(ColorPickerSettings.maxPaletteColors))
    }

    /// Whether `palette` already holds `color`, by the same rule as
    /// ``adding(_:to:)``.
    public static func contains(_ color: ColorValue, in palette: [SavedColor]) -> Bool {
        palette.contains { isSame($0.color, color) }
    }

    /// `palette` without the colors at `offsets`.
    public static func removing(at offsets: IndexSet, from palette: [SavedColor]) -> [SavedColor] {
        palette.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
    }

    /// `palette` with the colors at `offsets` moved to `destination`, which
    /// is an index in the palette before the move, as `List` reports it.
    public static func moving(from offsets: IndexSet, to destination: Int, in palette: [SavedColor]) -> [SavedColor] {
        let moved = offsets.filter { palette.indices.contains($0) }.map { palette[$0] }
        var remaining = removing(at: offsets, from: palette)
        let target = destination - offsets.filter { $0 < destination }.count
        remaining.insert(contentsOf: moved, at: min(max(target, 0), remaining.count))
        return remaining
    }

    /// Two colors that would show the same 8-bit values count as one.
    static func isSame(_ first: ColorValue, _ second: ColorValue) -> Bool {
        func bytes(_ c: ColorValue) -> [Int] {
            [c.red, c.green, c.blue, c.alpha].map { Int(($0 * 255).rounded()) }
        }
        return first.space == second.space && bytes(first) == bytes(second)
    }
}
