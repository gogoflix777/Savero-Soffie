import SwiftUI

// MARK: - Native-Feeling Apple Messages / Mail Swipe-to-Delete Container (ScrollView-Safe Strict Horizontal Axis Lock)

struct SwipeToDeleteContainer<Content: View>: View {
    let cornerRadius: CGFloat
    let deleteLabel: String
    let allowFullSwipeImmediate: Bool
    let onDeleteAction: () -> Void
    @ViewBuilder let content: () -> Content

    private let actionWidth: CGFloat = 84
    private let fullSwipeThreshold: CGFloat = 138

    private enum DragDirection { case undecided, horizontal, vertical }

    @State private var settledOffset: CGFloat = 0
    @State private var liveTranslation: CGFloat = 0
    @State private var dragDirection: DragDirection = .undecided
    @State private var didCrossFullSwipeHaptic = false

    private var currentOffset: CGFloat {
        let raw = settledOffset + liveTranslation
        if raw > 0 { return 0 }
        if !allowFullSwipeImmediate && raw < -(actionWidth + 46) {
            // Soft rubber band when full-swipe auto-dismiss is disabled (guarded delete)
            let excess = abs(raw) - (actionWidth + 46)
            return -(actionWidth + 46 + excess * 0.25)
        }
        return raw
    }

    var body: some View {
        let revealWidth = max(0, -currentOffset)
        let isFullSwipePrimed = allowFullSwipeImmediate && revealWidth >= fullSwipeThreshold

        ZStack(alignment: .trailing) {
            // Trailing Destructive Action Strip (Hidden completely at rest -> 0 red bleed around corners!)
            if revealWidth > 1 {
                ZStack(alignment: isFullSwipePrimed ? .leading : .center) {
                    SemanticPalette.destructive

                    Button {
                        Haptics.medium()
                        resetAndTriggerDelete()
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: "trash.fill")
                                .font(.callout.weight(.semibold))
                            Text(deleteLabel)
                                .font(.caption2.weight(.semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(.white)
                        .frame(width: actionWidth)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, isFullSwipePrimed ? 22 : 0)
                }
                .frame(width: max(actionWidth, revealWidth + 12))
                .frame(maxHeight: .infinity)
                .clipped()
            }

            // Foreground Row / Card
            content()
                .offset(x: currentOffset)
                .contentShape(Rectangle())
                .simultaneousGesture(
                    DragGesture(minimumDistance: 16, coordinateSpace: .local)
                        .onChanged { value in
                            let dx = value.translation.width
                            let dy = value.translation.height

                            if dragDirection == .undecided {
                                if abs(dy) > abs(dx) * 0.90 {
                                    dragDirection = .vertical
                                    return
                                }
                                if abs(dx) > abs(dy) * 1.25 {
                                    // Only capture left swipe (or right swipe when already open)
                                    if dx < 0 || settledOffset < 0 {
                                        dragDirection = .horizontal
                                    } else {
                                        dragDirection = .vertical
                                        return
                                    }
                                } else {
                                    return
                                }
                            }

                            guard dragDirection == .horizontal else { return }
                            liveTranslation = dx

                            if allowFullSwipeImmediate {
                                let total = -(settledOffset + dx)
                                if total >= fullSwipeThreshold && !didCrossFullSwipeHaptic {
                                    didCrossFullSwipeHaptic = true
                                    Haptics.medium()
                                } else if total < fullSwipeThreshold - 12 && didCrossFullSwipeHaptic {
                                    didCrossFullSwipeHaptic = false
                                }
                            }
                        }
                        .onEnded { value in
                            defer {
                                dragDirection = .undecided
                                didCrossFullSwipeHaptic = false
                            }
                            guard dragDirection == .horizontal else { return }
                            let total = settledOffset + value.translation.width
                            let predicted = settledOffset + value.predictedEndTranslation.width * 0.45

                            if allowFullSwipeImmediate && (-total >= fullSwipeThreshold || -predicted >= fullSwipeThreshold + 32) {
                                resetAndTriggerDelete()
                                return
                            }

                            if !allowFullSwipeImmediate && (-total >= 156) {
                                // Guarded full-swipe: snap cleanly back and open confirmation dialog!
                                withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                                    settledOffset = 0
                                    liveTranslation = 0
                                }
                                Haptics.warning()
                                onDeleteAction()
                                return
                            }

                            withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                                if -total >= actionWidth * 0.52 || -predicted >= actionWidth * 0.72 {
                                    settledOffset = -actionWidth
                                } else {
                                    settledOffset = 0
                                }
                                liveTranslation = 0
                            }
                        }
                )
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityAction(named: Text(deleteLabel)) {
            resetAndTriggerDelete()
        }
    }

    private func resetAndTriggerDelete() {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            settledOffset = 0
            liveTranslation = 0
        }
        onDeleteAction()
    }
}
