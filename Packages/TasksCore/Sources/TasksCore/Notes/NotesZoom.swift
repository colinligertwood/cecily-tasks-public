import Foundation

/// How large notes are drawn, as a multiple of their usual size: one of `steps`, from half to
/// three times, with 1 as Actual Size.
public enum NotesZoom {
    public static let steps: [Double] = [0.5, 0.75, 0.85, 1, 1.15, 1.25, 1.5, 1.75, 2, 2.5, 3]
    public static let actualSize: Double = 1

    /// The next step larger than `zoom`, or nil at the largest.
    public static func zoomedIn(from zoom: Double) -> Double? {
        steps.first { $0 > zoom + 0.001 }
    }

    /// The next step smaller than `zoom`, or nil at the smallest.
    public static func zoomedOut(from zoom: Double) -> Double? {
        steps.last { $0 < zoom - 0.001 }
    }

    /// `zoom` kept within the steps, or Actual Size for a value that isn't a number.
    public static func clamped(_ zoom: Double) -> Double {
        guard zoom.isFinite, zoom > 0 else { return actualSize }
        return min(max(zoom, steps[0]), steps[steps.count - 1])
    }
}
