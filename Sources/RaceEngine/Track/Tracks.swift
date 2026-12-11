public enum Tracks {
    /// Corner and start-grid counts match the published mapboard (docs/rulings.md).
    public static let ovalSpec = OvalTrackSpec(
        id: "oval",
        name: "Oval",
        laneCount: 8,
        straightLength: 34,
        innerRadius: 2,
        safeSpeeds: [8, 9, 12, 15, 17, 20, 24, 28],
        cornerSquaresPerLane: [6, 9, 12, 15, 18, 21, 24, 27],
        startBoxesPerLane: [16, 15, 14, 13, 12, 11, 10, 9]
    )

    public static let oval = OvalTrackBuilder.build(ovalSpec)

    /// End turns as the oval's; every lane is the same length round a lap, so the start is level.
    public static let figureEightSpec = FigureEightTrackSpec(
        id: "figure8",
        name: "Figure 8",
        laneCount: 8,
        straightLength: 14,
        innerRadius: 2,
        safeSpeeds: ovalSpec.safeSpeeds,
        cornerSquaresPerLane: ovalSpec.cornerSquaresPerLane!,
        // ttt, 2026-12-11: end-turn speed + 3 per lane; bot-race analysis in issue #43.
        bendSafeSpeeds: ovalSpec.safeSpeeds.map { $0 + 3 },
        bendSquaresPerLane: [2, 3, 3, 4, 5, 6, 6, 7],
        startBoxes: 9
    )

    public static let figureEight = FigureEightTrackBuilder.build(figureEightSpec)

    public static let all: [Track] = [oval, figureEight]

    public static func track(id: String) -> Track? { all.first { $0.id == id } }
}
