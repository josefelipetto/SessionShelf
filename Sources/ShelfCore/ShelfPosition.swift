import CoreGraphics

/// Fractions of the travel available to the shelf, independent of screen origin
/// and panel size. Both sizes stay flush with the same edge when docked there.
public struct ShelfPosition: Codable, Equatable {
    private let x: CGFloat
    private let y: CGFloat

    public init(frame: CGRect, in bounds: CGRect) {
        func fraction(_ offset: CGFloat, _ travel: CGFloat) -> CGFloat {
            guard travel > 0 else { return 0 }
            return min(1, max(0, offset / travel))
        }
        x = fraction(frame.minX - bounds.minX, bounds.width - frame.width)
        y = fraction(frame.minY - bounds.minY, bounds.height - frame.height)
    }

    public func frame(size: CGSize, in bounds: CGRect) -> CGRect {
        func offset(_ fraction: CGFloat, _ travel: CGFloat) -> CGFloat {
            min(max(0, travel), max(0, (fraction * travel).rounded()))
        }
        return CGRect(x: bounds.minX + offset(x, bounds.width - size.width),
                      y: bounds.minY + offset(y, bounds.height - size.height),
                      width: size.width, height: size.height)
    }
}
