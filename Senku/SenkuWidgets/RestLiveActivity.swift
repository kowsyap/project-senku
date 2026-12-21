import ActivityKit
import WidgetKit
import SwiftUI
import SenkuCore
import SenkuUI

/// The rest timer on the lock screen and in the Dynamic Island.
///
/// Nothing here is driven by the app. The content state carries the whole
/// `RestTimer`, which carries an absolute deadline, so `Text(timerInterval:)`
/// and `ProgressView(timerInterval:)` animate the countdown by themselves. The
/// app pushes only when the timer's *state* changes — which is why this keeps
/// running correctly with Senku suspended.
struct RestLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RestActivityAttributes.self) { context in
            LockScreenView(timer: context.state.timer)
                .padding(16)
                .activityBackgroundTint(Color.black.opacity(0.45))
                .activitySystemActionForegroundColor(.white)
                // A tap anywhere but the two buttons opens the Rest screen.
                .widgetURL(URL(string: "senku://rest"))
        } dynamicIsland: { context in
            let timer = context.state.timer

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    RestActivityControls(timer: timer, size: 44)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    RestReadout(timer: timer, digitSize: 36)
                        .padding(.trailing, 4)
                }
            } compactLeading: {
                Image(systemName: "timer")
                    .foregroundStyle(timer.tint)
            } compactTrailing: {
                CountdownText(timer: timer)
                    .monospacedDigit()
                    .foregroundStyle(timer.tint)
                    .frame(maxWidth: 44)
            } minimal: {
                Image(systemName: "timer")
                    .foregroundStyle(timer.tint)
            }
            .widgetURL(URL(string: "senku://rest"))
        }
    }
}

// MARK: - Pieces

/// Hands the countdown to the system where it can run one, and falls back to a
/// static figure where it cannot — paused and finished timers have no deadline
/// to count towards.
private struct CountdownText: View {
    let timer: RestTimer

    var body: some View {
        if let endsAt = timer.endsAt {
            Text(timerInterval: endsAt.addingTimeInterval(-timer.duration)...endsAt,
                 countsDown: true)
                .multilineTextAlignment(.trailing)
        } else if timer.isPaused {
            Text(Display.clock(timer.remaining(at: .now)))
        } else {
            Text("Done")
        }
    }
}

/// The two round buttons, laid out like the system timer's: the action in the
/// rest's colour, the ✕ in grey beside it.
///
/// These exist because iOS never tells an app it was force quit: a rest whose
/// app has been swiped away keeps running, with the system holding both the
/// notification and this activity. Without a control out here there is no way
/// to stop it except reopening the app — which is exactly what someone who just
/// closed it does not want to do.
private struct RestActivityControls: View {
    let timer: RestTimer
    var size: CGFloat = 52

    var body: some View {
        HStack(spacing: 10) {
            Button(intent: ExtendRestIntent()) {
                Image(systemName: "goforward.30")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(timer.tint)
                    .frame(width: size, height: size)
                    .background(Circle().fill(timer.tint.opacity(0.28)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add 30 seconds")

            Button(intent: StopRestIntent()) {
                Image(systemName: "xmark")
                    .font(.system(size: size * 0.38, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(Circle().fill(.white.opacity(0.16)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("End rest")
        }
    }
}

/// "Rest 2:48": the word small, the time large, both in the rest's colour.
private struct RestReadout: View {
    let timer: RestTimer
    var digitSize: CGFloat = 56

    /// A countdown asks for all the width it is offered, which would push the
    /// word away from the digits; a width that fits "9:59", or "59:59" for a
    /// long rest, keeps the two together.
    private var digitWidth: CGFloat {
        digitSize * (timer.duration >= 600 ? 2.65 : 2.1)
    }

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 6) {
            Spacer(minLength: 0)
            Text(timer.label)
                .font(.system(size: digitSize * 0.4, weight: .medium))
                .lineLimit(1)
                // The word is never the one to give way: squeezed, the island
                // cut "Rest" to "R…" and left the digits whole.
                .fixedSize()
                .layoutPriority(1)
            CountdownText(timer: timer)
                .font(.system(size: digitSize, weight: .light))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: digitWidth, alignment: .trailing)
        }
        .foregroundStyle(timer.tint)
    }
}

private struct LockScreenView: View {
    let timer: RestTimer

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            RestActivityControls(timer: timer)
            RestReadout(timer: timer)
        }
    }
}

// MARK: - Shared presentation

private extension RestTimer {
    /// Matches `TimerRing`: green once done, amber over the last ten seconds.
    var tint: Color {
        if hasFinished(at: .now) { return Senku.Palette.surplus }
        if remaining(at: .now) <= 10 { return Senku.Palette.caution }
        return Senku.Palette.protein
    }

    /// The word beside the time. A finished rest's time already says "Done".
    var label: String {
        isPaused && !hasFinished(at: .now) ? "Paused" : "Rest"
    }
}
