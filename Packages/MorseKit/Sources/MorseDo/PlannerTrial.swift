import Foundation
import MorseContext

/// What `just do-suite` can change for one launch, to measure what the planner's time goes
/// on: launch arguments read only by builds made here (debug), never saved. Release builds
/// always use the defaults.
enum PlannerTrial {
    /// The planner picture's longest side, in pixels (`--picture N`).
    static var pictureSide: Int { number("doTrialPictureSide") ?? ScreenFrame.longestSide }
    /// The most controls read from the window (`--controls N`).
    static var controls: Int { number("doTrialControls") ?? AppControls.most }
    /// `--no-follow-up-picture`: after a reply whose steps all named controls by number, the
    /// next turn goes without a picture while there are controls to name.
    static var followUpPicture: Bool { !flag("doTrialNoFollowUpPicture") }

    /// Whether this turn sends the picture.
    static func sendsPicture(turn: Int, pointed: Bool, controls: Int) -> Bool {
        followUpPicture || turn == 1 || pointed || controls == 0
    }

    private static func number(_ key: String) -> Int? {
        #if DEBUG
            let value = UserDefaults.standard.integer(forKey: key)
            return value > 0 ? value : nil
        #else
            return nil
        #endif
    }

    private static func flag(_ key: String) -> Bool {
        #if DEBUG
            return UserDefaults.standard.bool(forKey: key)
        #else
            return false
        #endif
    }
}
