import CoreGraphics
import SwiftUI
import Testing
@testable import PenknifeUI

// Keeping content clear of a fold, and grid columns that split evenly at
// it. Pure geometry: the reserved regions themselves need iOS 27.1 and a
// folding display.

private let bounds = CGRect(x: 0, y: 0, width: 800, height: 600)

@Test func noRegionsMeansNoInsets() {
    #expect(ReservedRegionLayout.insets(for: bounds, avoiding: []) == EdgeInsets())
}

@Test func aVerticalFoldMovesContentToTheLargerSide() {
    // Fold left of centre: the right side is larger, so content moves right.
    let leftFold = CGRect(x: 380, y: 0, width: 10, height: 600)
    #expect(ReservedRegionLayout.insets(for: bounds, avoiding: [leftFold]) == EdgeInsets(top: 0, leading: 390, bottom: 0, trailing: 0))
    // Fold right of centre: content stays left.
    let rightFold = CGRect(x: 420, y: 0, width: 10, height: 600)
    #expect(ReservedRegionLayout.insets(for: bounds, avoiding: [rightFold]) == EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 380))
}

@Test func aHorizontalFoldMovesContentUpOrDown() {
    let fold = CGRect(x: 0, y: 250, width: 800, height: 8)
    #expect(ReservedRegionLayout.insets(for: bounds, avoiding: [fold]) == EdgeInsets(top: 258, leading: 0, bottom: 0, trailing: 0))
}

@Test func regionsOutsideTheViewAreIgnored() {
    let elsewhere = CGRect(x: 900, y: 0, width: 10, height: 600)
    #expect(ReservedRegionLayout.insets(for: bounds, avoiding: [elsewhere]) == EdgeInsets())
}

@Test(arguments: [
    // width, divided, expected columns (minimum 96, spacing 12)
    (402.0, false, 3), (402.0, true, 2),
    (800.0, false, 7), (800.0, true, 6),
    (100.0, true, 1), (0.0, false, 1),
] as [(Double, Bool, Int)])
func gridColumnsAreEvenWhenAFoldDividesThem(width: Double, divided: Bool, expected: Int) {
    #expect(ReservedRegionLayout.columnCount(width: width, minimumWidth: 96, spacing: 12, divided: divided) == expected)
}

@Test func foldInsetsUseOnlyTallRegions() {
    // A vertical fold moves content left or right, as before.
    let fold = CGRect(x: 380, y: 0, width: 10, height: 600)
    #expect(ReservedRegionLayout.foldInsets(for: bounds, avoiding: [fold]) == EdgeInsets(top: 0, leading: 390, bottom: 0, trailing: 0))
    // A wide region, such as a horizontal fold or a sensor housing, would
    // add insets above or below that change as the content scrolls: ignored.
    let wide = CGRect(x: 0, y: 250, width: 800, height: 8)
    #expect(ReservedRegionLayout.foldInsets(for: bounds, avoiding: [wide]) == EdgeInsets())
    #expect(ReservedRegionLayout.foldInsets(for: bounds, avoiding: [wide, fold]) == EdgeInsets(top: 0, leading: 390, bottom: 0, trailing: 0))
}
