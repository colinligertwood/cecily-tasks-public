import Testing

@testable import TasksCore

/// Zooming notes in and out by steps.
struct NotesZoomTests {
    @Test(
        arguments: [
            (1.0, 1.15, 0.85),
            (0.5, 0.75, nil),
            (3.0, nil, 2.5),
            (1.2, 1.25, 1.15),
        ] as [(Double, Double?, Double?)])
    func zoomsByStep(from zoom: Double, larger: Double?, smaller: Double?) {
        #expect(NotesZoom.zoomedIn(from: zoom) == larger)
        #expect(NotesZoom.zoomedOut(from: zoom) == smaller)
    }

    @Test(arguments: [(0.1, 0.5), (9.0, 3.0), (1.3, 1.3), (0.0, 1.0), (Double.nan, 1.0)] as [(Double, Double)])
    func keepsWithinTheSteps(_ zoom: Double, kept: Double) {
        #expect(NotesZoom.clamped(zoom) == kept)
    }
}
