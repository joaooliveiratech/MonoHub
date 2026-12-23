import CoreGraphics
import Foundation

/// Resolves which action to execute when multiple `WindowAction`s share the same keyboard shortcut.
///
/// Supports both state-aware toggling (detecting if the active window already matches one of the
/// bound layouts and advancing to the next state) and sequential cycling for non-geometric actions
/// such as `restore`, display moves, or focus commands.
enum SharedShortcutResolver {
    static let defaultFrameTolerance: CGFloat = 24

    static func nextAction(
        from actions: [WindowAction],
        currentFrame: CGRect?,
        screen: ScreenLayout?,
        options: TileOptions = TileOptions(),
        lastAction: WindowAction? = nil,
        sameWindow: Bool = false,
        tolerance: CGFloat = defaultFrameTolerance
    ) -> WindowAction? {
        guard !actions.isEmpty else { return nil }
        guard actions.count > 1 else { return actions[0] }

        func matchesFrame(_ action: WindowAction) -> Bool {
            guard action.hasDeterministicFrame,
                  let currentFrame,
                  let screen else {
                return false
            }
            let target = TileCalculation.calculate(
                action: action,
                screen: screen,
                currentFrame: currentFrame,
                options: options,
                cycleIndex: 0
            )
            return currentFrame.isApproximatelyEqual(to: target, tolerance: tolerance)
        }

        if sameWindow, let lastAction, let lastIndex = actions.firstIndex(of: lastAction) {
            if !lastAction.hasDeterministicFrame || matchesFrame(lastAction) {
                return actions[(lastIndex + 1) % actions.count]
            }
        }

        if let matchedIndex = actions.firstIndex(where: matchesFrame) {
            return actions[(matchedIndex + 1) % actions.count]
        }

        return actions[0]
    }
}

extension WindowAction {
    /// Whether the action targets a deterministic window geometry on the active screen that can be
    /// matched against a window's current frame when toggling shared shortcuts.
    var hasDeterministicFrame: Bool {
        switch self {
        case .leftHalf, .rightHalf, .topHalf, .bottomHalf,
             .topLeftQuarter, .topRightQuarter, .bottomLeftQuarter, .bottomRightQuarter,
             .firstThird, .centerThird, .lastThird, .firstTwoThirds, .lastTwoThirds,
             .maximize, .almostMaximize, .maximizeHeight, .maximizeWidth, .center:
            return true
        case .restore, .nextDisplay, .previousDisplay,
             .moveLeft, .moveRight, .moveUp, .moveDown, .makeLarger, .makeSmaller,
             .focusLeft, .focusRight, .focusUp, .focusDown,
             .focusLastWindow, .focusQueueNext, .focusQueuePrevious, .swapWithLastWindow:
            return false
        }
    }
}
