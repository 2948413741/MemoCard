import XCTest
@testable import MemoCardCore

final class MemoCardCoreTests: XCTestCase {
    func testMasteryAutoArchiveAndPriority() {
        XCTAssertFalse(MasteryLevel.unfamiliar.shouldAutoArchive)
        XCTAssertFalse(MasteryLevel.vague.shouldAutoArchive)
        XCTAssertFalse(MasteryLevel.familiar.shouldAutoArchive)
        XCTAssertTrue(MasteryLevel.mastered.shouldAutoArchive)

        XCTAssertLessThan(
            MasteryLevel.unfamiliar.reviewPriorityRank,
            MasteryLevel.vague.reviewPriorityRank
        )
        XCTAssertLessThan(
            MasteryLevel.vague.reviewPriorityRank,
            MasteryLevel.familiar.reviewPriorityRank
        )
        XCTAssertEqual(MasteryLevel.activeLevels, [.unfamiliar, .vague, .familiar])
    }

    func testMarkdownExcerptStripsSyntaxAndPreservesReadableMath() {
        let md = """
        ## 欧拉公式
        核心公式为 $e^{i\\pi} + 1 = 0$，以及 **泰勒展开**：
        ```swift
        let x = 42
        ```
        - 记住 [复平面](https://example.com) 几何意义
        """
        let excerpt = MarkdownExcerpt.plainText(from: md, maxLength: 200)
        XCTAssertTrue(excerpt.contains("欧拉公式"))
        XCTAssertTrue(excerpt.contains("e^{i\\pi} + 1 = 0"))
        XCTAssertTrue(excerpt.contains("[代码片段]"))
        XCTAssertTrue(excerpt.contains("复平面"))
        XCTAssertFalse(excerpt.contains("##"))
        XCTAssertFalse(excerpt.contains("**"))
    }

    func testWidgetSnapshotFilteringPriorityAndLocalMasteredArchive() {
        let deckA = UUID()
        let deckB = UUID()
        let now = Date()

        let cardFamiliar = WidgetCardItem(
            id: UUID(),
            title: "熟悉卡片",
            excerpt: "内容A",
            masteryLevel: .familiar,
            stickyColor: .mint,
            deckID: deckA,
            deckName: "数学",
            tags: ["微积分"],
            hasSelfTestAnswer: false,
            hasHandwriting: false,
            imageCount: 0,
            thumbnailFilename: nil,
            updatedAt: now
        )
        let cardUnfamiliar = WidgetCardItem(
            id: UUID(),
            title: "生疏卡片",
            excerpt: "内容B",
            masteryLevel: .unfamiliar,
            stickyColor: .cream,
            deckID: deckA,
            deckName: "数学",
            tags: ["线代"],
            hasSelfTestAnswer: true,
            hasHandwriting: true,
            imageCount: 1,
            thumbnailFilename: "thumb.jpg",
            updatedAt: now.addingTimeInterval(-60)
        )
        let cardOtherDeck = WidgetCardItem(
            id: UUID(),
            title: "物理卡片",
            excerpt: "内容C",
            masteryLevel: .vague,
            stickyColor: .sky,
            deckID: deckB,
            deckName: "物理",
            tags: [],
            hasSelfTestAnswer: false,
            hasHandwriting: false,
            imageCount: 0,
            thumbnailFilename: nil,
            updatedAt: now
        )

        var snapshot = WidgetSnapshot(
            activeCount: 3,
            archivedCount: 1,
            decks: [
                WidgetDeckSummary(id: deckA, name: "数学", iconName: "function"),
                WidgetDeckSummary(id: deckB, name: "物理", iconName: "atom")
            ],
            activeCards: [cardFamiliar, cardUnfamiliar, cardOtherDeck]
        )

        // Unfamiliar should sort first globally
        let first = snapshot.card(at: 0, sortMode: .unfamiliarFirst)
        XCTAssertEqual(first?.id, cardUnfamiliar.id)

        // Filtering by deck B yields only the physics card
        let deckBCards = snapshot.filteredCards(deckID: deckB)
        XCTAssertEqual(deckBCards.map(\.id), [cardOtherDeck.id])

        // Marking unfamiliar card mastered removes it immediately and updates counters
        snapshot.markCardMasteredLocally(cardID: cardUnfamiliar.id)
        XCTAssertEqual(snapshot.activeCount, 2)
        XCTAssertEqual(snapshot.archivedCount, 2)
        XCTAssertFalse(snapshot.activeCards.contains { $0.id == cardUnfamiliar.id })
    }

    func testBackupCodecRoundTrip() throws {
        let deckID = UUID()
        let cardID = UUID()
        let archive = MemoCardBackupArchive(
            decks: [
                .init(id: deckID, name: "生物", iconName: "leaf", colorHex: "#20C997", sortOrder: 0)
            ],
            cards: [
                .init(
                    id: cardID,
                    title: "光合作用光反应",
                    markdownBody: "发生于 **类囊体薄膜**",
                    answerMarkdown: "生成 ATP、NADPH 与 $O_2$",
                    hasSelfTestAnswer: true,
                    images: [.init(filename: "img1.jpg", dataBase64: "AQID")],
                    drawingDataBase64: "BAUG",
                    paperStyle: .grid,
                    stickyColor: .mint,
                    masteryLevel: .vague,
                    isArchived: false,
                    archivedAt: nil,
                    deckID: deckID,
                    tags: ["必修一"],
                    reviewCount: 2,
                    lastReviewedAt: nil,
                    createdAt: Date(timeIntervalSince1970: 1_700_000_000),
                    updatedAt: Date(timeIntervalSince1970: 1_700_000_100)
                )
            ]
        )

        let data = try BackupCodec.encode(archive)
        let decoded = try BackupCodec.decode(data)
        XCTAssertEqual(decoded.schemaVersion, MemoCardBackupArchive.currentSchemaVersion)
        XCTAssertEqual(decoded.decks.count, 1)
        XCTAssertEqual(decoded.cards.first?.id, cardID)
        XCTAssertEqual(decoded.cards.first?.paperStyle, .grid)
        XCTAssertEqual(decoded.cards.first?.masteryLevel, .vague)
    }

    func testOpenAIClientURLNormalizationAndSummaryParsing() throws {
        let config1 = OpenAIConfig(baseURL: "https://api.example.com", model: "gpt-4o-mini", apiKey: "sk-test")
        XCTAssertEqual(config1.chatCompletionsURL?.absoluteString, "https://api.example.com/v1/chat/completions")

        let config2 = OpenAIConfig(baseURL: "https://api.example.com/v1/", model: "gpt-4o-mini", apiKey: "sk-test")
        XCTAssertEqual(config2.chatCompletionsURL?.absoluteString, "https://api.example.com/v1/chat/completions")

        let client = OpenAIClient()
        let req = try client.buildChatRequest(
            config: config2,
            systemPrompt: "sys",
            userText: "hello",
            imageDataList: [Data([0x89, 0x50, 0x4E, 0x47, 0x00])]
        )
        XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer sk-test")
        XCTAssertNotNil(req.httpBody)

        let parsed = OpenAIClient.parseSummaryResult("""
        ===KEY_POINTS===
        - 要点一
        - 要点二
        ===SELF_TEST_ANSWER===
        结论：$E = mc^2$
        """)
        XCTAssertTrue(parsed.keyPointsMarkdown.contains("要点一"))
        XCTAssertEqual(parsed.selfTestAnswerMarkdown, "结论：$E = mc^2$")
    }

    func testProvisioningProfileParserExtractsAppGroups() {
        let fakeCMSPrefix = Data([0x30, 0x82, 0x01, 0x02, 0x00, 0xFF])
        let plistXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Entitlements</key>
            <dict>
                <key>com.apple.security.application-groups</key>
                <array>
                    <string>group.example.shared.1</string>
                    <string>group.example.shared.2</string>
                </array>
            </dict>
        </dict>
        </plist>
        """
        let fakeCMSSuffix = Data([0xA0, 0x82, 0x00, 0x10])
        var blob = fakeCMSPrefix
        blob.append(Data(plistXML.utf8))
        blob.append(fakeCMSSuffix)

        let groups = ProvisioningProfileParser.extractAppGroups(from: blob)
        XCTAssertEqual(groups, ["group.example.shared.1", "group.example.shared.2"])
    }
}
