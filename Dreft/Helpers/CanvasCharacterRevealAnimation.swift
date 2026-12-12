import Foundation

enum CanvasCharacterRevealAnimation {
    static let edgeDrawDuration: TimeInterval = 0.35
    static let edgeDrawWaitMs: Int = 360

    static let notePopStartScale: CGFloat = 0.88
    static let notePopSpringResponse: TimeInterval = 0.44
    static let notePopSpringDamping: Double = 0.66
    static let notePopWaitMs: Int = 480

    static let portraitLandingLiftRatio: CGFloat = 0.2
    static let portraitLandingMinLift: CGFloat = -44
    static let portraitLandingMaxLift: CGFloat = -128
    static let portraitLandingStartScale: CGFloat = 0.86
    static let portraitLandingPeakScale: CGFloat = 1.12
    static let portraitLandingRiseResponse: TimeInterval = 0.34
    static let portraitLandingSettleResponse: TimeInterval = 0.52
    static let portraitLandingRiseWaitMs: Int = 300
    static let portraitLandingSettleWaitMs: Int = 460
}
