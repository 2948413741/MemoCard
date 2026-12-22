import SwiftUI
import SwiftData
import MemoCardCore

/// Distraction-free full-screen Immersive Review Mode prioritizing unfamiliar cards,
/// supporting tap-to-reveal self-test answers and 1-tap 4-level mastery / auto-archiving.
struct ReviewSessionView: View {
    let title: String
    let initialCards: [StudyCard]
    var isArchiveSpotCheck: Bool = false

    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    @State private var queue: [StudyCard] = []
    @State private var currentIndex = 0
    @State private var revealAnswer = false
    @State private var masteredInSession = 0
    @State private var reviewedCount = 0
    @State private var preferences = AppPreferences.shared

    var body: some View {
        NavigationStack {
            ZStack {
                Color(.systemGroupedBackground).ignoresSafeArea()

                if queue.isEmpty {
                    ContentUnavailableView(
                        "当前没有可复习的卡片",
                        systemImage: "checkmark.seal.fill",
                        description: Text("所有卡片都已掌握并归档，去新建几张学习便签吧！")
                    )
                } else if currentIndex >= queue.count {
                    completionSummaryView
                } else {
                    let card = queue[currentIndex]
                    VStack(spacing: 0) {
                        progressHeader
                        ScrollView {
                            reviewCardBody(card)
                                .padding(.horizontal, 24)
                                .padding(.top, 12)
                                .padding(.bottom, 120)
                                .frame(maxWidth: 860)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .overlay(alignment: .bottom) {
                        masteryActionDock(for: card)
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("结束复习") {
                        dismiss()
                    }
                }
                if currentIndex > 0 && currentIndex < queue.count {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            withAnimation {
                                currentIndex = max(0, currentIndex - 1)
                                revealAnswer = false
                            }
                        } label: {
                            Label("上一张", systemImage: "chevron.left")
                        }
                    }
                }
            }
            .onAppear {
                if queue.isEmpty {
                    if isArchiveSpotCheck {
                        queue = initialCards.shuffled()
                    } else {
                        queue = initialCards.sorted { lhs, rhs in
                            if lhs.masteryLevel.reviewPriorityRank != rhs.masteryLevel.reviewPriorityRank {
                                return lhs.masteryLevel.reviewPriorityRank < rhs.masteryLevel.reviewPriorityRank
                            }
                            return (lhs.lastReviewedAt ?? .distantPast) < (rhs.lastReviewedAt ?? .distantPast)
                        }
                    }
                }
            }
        }
    }

    private var progressHeader: some View {
        VStack(spacing: 6) {
            HStack {
                Text("第 \(min(currentIndex + 1, queue.count)) / \(queue.count) 张")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if masteredInSession > 0 {
                    Label("本轮已归档 \(masteredInSession) 张", systemImage: "archivebox.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                }
            }
            ProgressView(value: Double(currentIndex), total: Double(max(queue.count, 1)))
                .tint(.accentColor)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
    }

    private func reviewCardBody(_ card: StudyCard) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                MasteryBadgeView(level: card.masteryLevel)
                if let deck = card.deck {
                    Label(deck.name, systemImage: deck.iconName)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(.primary.opacity(0.06), in: Capsule())
                }
                Spacer()
                if isArchiveSpotCheck {
                    Text("归档抽查")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.purple)
                }
            }

            Text(card.displayTitle)
                .font(.title.bold())

            if !card.markdownBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                MarkdownWebView(
                    markdown: card.markdownBody,
                    fontSize: preferences.markdownFontSize + 1
                )
            }

            if let thumb = card.drawingThumbnailFilename,
               let image = MediaStorageService.shared.loadImage(filename: thumb) {
                VStack(alignment: .leading, spacing: 6) {
                    Label("手写便签", systemImage: "pencil.tip")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }

            if !card.imageFilenames.isEmpty {
                VStack(spacing: 12) {
                    ForEach(card.imageFilenames, id: \.self) { filename in
                        if let img = MediaStorageService.shared.loadImage(filename: filename) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                }
            }

            // Optional Self-Test Answer reveal area
            if card.hasSelfTestAnswer && !card.answerMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Divider()
                if revealAnswer {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("自测答案", systemImage: "checkmark.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.green)
                        MarkdownWebView(
                            markdown: card.answerMarkdown,
                            fontSize: preferences.markdownFontSize
                        )
                    }
                } else {
                    Button {
                        withAnimation(.spring(duration: 0.28)) {
                            revealAnswer = true
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "eye.fill")
                            Text("点击显示自测答案")
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                        .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(24)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(card.stickyColor.surfaceColor(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(card.stickyColor.accentColor.opacity(0.32), lineWidth: 1.2)
        )
        .shadow(color: .black.opacity(0.08), radius: 12, x: 0, y: 5)
    }

    private func masteryActionDock(for card: StudyCard) -> some View {
        HStack(spacing: 10) {
            ForEach(MasteryLevel.allCases) { level in
                Button {
                    rateCard(card, as: level)
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: level.symbolName)
                            .font(.headline)
                        Text(level == .mastered ? "已掌握·归档" : level.title)
                            .font(.caption.weight(.bold))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .foregroundStyle(.white)
                    .background(level.tintColor, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .frame(maxWidth: 720)
        .adaptiveGlassCard(cornerRadius: 22)
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
    }

    private var completionSummaryView: some View {
        VStack(spacing: 20) {
            Image(systemName: "party.popper.fill")
                .font(.system(size: 56))
                .foregroundStyle(Color.accentColor)

            Text("本轮复习完成！")
                .font(.largeTitle.bold())

            Text("共复习 \(reviewedCount) 张卡片，其中 \(masteredInSession) 张已标记为「已掌握」并自动归档。")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            Button("返回便签墙") {
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(32)
        .adaptiveGlassCard(cornerRadius: 26)
        .padding()
    }

    private func rateCard(_ card: StudyCard, as level: MasteryLevel) {
        card.applyReviewMastery(level)
        reviewedCount += 1
        if level == .mastered {
            masteredInSession += 1
        }
        try? modelContext.save()
        SnapshotSyncService.syncSnapshot(from: modelContext)

        withAnimation(.easeInOut(duration: 0.2)) {
            revealAnswer = false
            currentIndex += 1
        }
    }
}
