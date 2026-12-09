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

    public static let all: [Track] = [oval]

    public static func track(id: String) -> Track? { all.first { $0.id == id } }
}
