import Foundation

package enum TreemapLayout {
    package static func rectangles(for sizes: [Double], in bounds: CGRect) -> [CGRect] {
        let total = sizes.reduce(0, +)
        guard total > 0, bounds.width > 0, bounds.height > 0 else { return sizes.map { _ in .zero } }
        let scale = bounds.width * bounds.height / total
        let areas = sizes.map { $0 * scale }
        var rectangles: [CGRect] = []
        var remaining = bounds
        var start = 0
        while start < areas.count {
            let side = min(remaining.width, remaining.height)
            var end = start + 1
            while end < areas.count, worstRatio(areas[start ... end], side: side) <= worstRatio(areas[start ..< end], side: side) { end += 1 }
            let row = areas[start ..< end]
            rectangles += place(row, in: remaining)
            remaining = rest(of: remaining, after: row.reduce(0, +))
            start = end
        }
        return rectangles
    }

    private static func worstRatio(_ row: ArraySlice<Double>, side: Double) -> Double {
        let sum = row.reduce(0, +)
        guard let largest = row.max(), let smallest = row.min(), smallest > 0, sum > 0, side > 0 else { return .infinity }
        let (area, square) = (sum * sum, side * side)
        return max(square * largest / area, area / (square * smallest))
    }

    private static func place(_ row: ArraySlice<Double>, in bounds: CGRect) -> [CGRect] {
        let sum = row.reduce(0, +)
        let isColumn = bounds.width >= bounds.height
        let thickness = sum / max(isColumn ? bounds.height : bounds.width, .ulpOfOne)
        var offset = 0.0
        return row.map { area in
            let length = area / max(thickness, .ulpOfOne)
            defer { offset += length }
            return isColumn
                ? CGRect(x: bounds.minX, y: bounds.minY + offset, width: thickness, height: length)
                : CGRect(x: bounds.minX + offset, y: bounds.minY, width: length, height: thickness)
        }
    }

    private static func rest(of bounds: CGRect, after sum: Double) -> CGRect {
        if bounds.width >= bounds.height {
            let thickness = min(bounds.width, sum / max(bounds.height, .ulpOfOne))
            return CGRect(x: bounds.minX + thickness, y: bounds.minY, width: bounds.width - thickness, height: bounds.height)
        }
        let thickness = min(bounds.height, sum / max(bounds.width, .ulpOfOne))
        return CGRect(x: bounds.minX, y: bounds.minY + thickness, width: bounds.width, height: bounds.height - thickness)
    }
}
