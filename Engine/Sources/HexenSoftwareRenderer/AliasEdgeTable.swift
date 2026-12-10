// SPDX-License-Identifier: GPL-2.0-or-later
// Edge tables follow Raven's HeXen II d_polyse.c (edgetables, D_PolysetSetEdgeTable), which is C in the
// release and unchanged from WinQuake.

/// Which corners start, bend and end the left and right edges of a triangle (`edgetable`).
struct AliasEdgeTable {
    let leftEdgeCount: Int
    let left: [3 of Int]
    let rightEdgeCount: Int
    let right: [3 of Int]

    private static let tables: [12 of AliasEdgeTable] = [
        AliasEdgeTable(leftEdgeCount: 1, left: [0, 2, 0], rightEdgeCount: 2, right: [0, 1, 2]),
        AliasEdgeTable(leftEdgeCount: 2, left: [1, 0, 2], rightEdgeCount: 1, right: [1, 2, 0]),
        AliasEdgeTable(leftEdgeCount: 1, left: [0, 2, 0], rightEdgeCount: 1, right: [1, 2, 0]),
        AliasEdgeTable(leftEdgeCount: 1, left: [1, 0, 0], rightEdgeCount: 2, right: [1, 2, 0]),
        AliasEdgeTable(leftEdgeCount: 2, left: [0, 2, 1], rightEdgeCount: 1, right: [0, 1, 0]),
        AliasEdgeTable(leftEdgeCount: 1, left: [2, 1, 0], rightEdgeCount: 1, right: [2, 0, 0]),
        AliasEdgeTable(leftEdgeCount: 1, left: [2, 1, 0], rightEdgeCount: 2, right: [2, 0, 1]),
        AliasEdgeTable(leftEdgeCount: 2, left: [2, 1, 0], rightEdgeCount: 1, right: [2, 0, 0]),
        AliasEdgeTable(leftEdgeCount: 1, left: [1, 0, 0], rightEdgeCount: 1, right: [1, 2, 0]),
        AliasEdgeTable(leftEdgeCount: 1, left: [2, 1, 0], rightEdgeCount: 1, right: [0, 1, 0]),
        AliasEdgeTable(leftEdgeCount: 1, left: [1, 0, 0], rightEdgeCount: 1, right: [2, 0, 0]),
        AliasEdgeTable(leftEdgeCount: 1, left: [0, 2, 0], rightEdgeCount: 1, right: [0, 1, 0]),
    ]

    /// D_PolysetSetEdgeTable: chosen from how the three rows compare.
    static func select(_ points: [3 of FinalVertex]) -> AliasEdgeTable {
        let (first, second, third) = (points[0].y, points[1].y, points[2].y)
        var index = 0
        if first >= second {
            if first == second { return tables[first < third ? 2 : 5] }
            index = 1
        }
        if first == third { return tables[index != 0 ? 8 : 9] }
        if second == third { return tables[index != 0 ? 10 : 11] }
        if first > third { index += 2 }
        if second > third { index += 4 }
        return tables[index]
    }
}
