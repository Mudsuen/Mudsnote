@preconcurrency import Foundation
import XCTest
import PDFKit
import PencilKit
import UIKit
import MudsnoteSharedCore
@testable import MudsnoteCompanion

final class MudsnoteCompanionTests: XCTestCase {
    func testReaderProjectionCacheInvalidatesBodyAndMetadataTogether() {
        let cache = MarkdownReaderProjectionCache()
        let initial = "---\ntags: [work]\n---\n# Title\n\nFirst body"
        XCTAssertEqual(cache.projections(for: initial).1.title, "Title")
        XCTAssertEqual(cache.renderBlocks(for: initial), MarkdownRenderBlock.parse("First body"))
        XCTAssertEqual(cache.renderBlocks(for: initial), MarkdownRenderBlock.parse("First body"))
        let updated = "# Only title\n"
        XCTAssertNil(cache.projections(for: updated).0.metadata)
        XCTAssertEqual(cache.projections(for: updated).1.title, "Only title")
        XCTAssertEqual(cache.renderBlocks(for: updated), MarkdownRenderBlock.parse(""))
        XCTAssertEqual(cache.renderBlocks(for: "中文正文"), MarkdownRenderBlock.parse("中文正文"))
    }

    func testReaderInsertionUsesTheTappedRepeatedParagraphAndUTF16Offset() {
        let markdown = "同一段\n\n同一段😀后面"
        XCTAssertEqual(ReaderInsertionPosition.sourceOffset(
            in: markdown, location: NoteFindLocation(blockIndex: 1, cellIndex: nil),
            displayedSource: "同一段😀后面", renderedOffset: 5
        ), 10)
    }

    func testReaderInsertionSkipsHeadingAndInlineMarkup() {
        let markdown = "## Hello **world** end"
        XCTAssertEqual(ReaderInsertionPosition.sourceOffset(
            in: markdown, location: NoteFindLocation(blockIndex: 0, cellIndex: nil),
            displayedSource: "Hello **world** end", renderedOffset: 8
        ), 13)
    }

    func testReaderInsertionDoesNotMatchChecklistStateOrFenceLanguage() {
        XCTAssertEqual(ReaderInsertionPosition.sourceOffset(
            in: "- [x] x", location: NoteFindLocation(blockIndex: 0, cellIndex: nil),
            displayedSource: "x", renderedOffset: 0
        ), 6)
        XCTAssertEqual(ReaderInsertionPosition.sourceOffset(
            in: "```swift\nswift\n```", location: NoteFindLocation(blockIndex: 0, cellIndex: nil),
            displayedSource: "swift", renderedOffset: 2, inlineMarkdown: false
        ), 11)
    }

    func testReaderInsertionFindsRepeatedTableCellAndCodeLine() {
        let markdown = "| same | same |\n| --- | --- |\n| same | value |\n\n```swift\nlet x = 1\n```"
        XCTAssertEqual(ReaderInsertionPosition.sourceOffset(
            in: markdown, location: NoteFindLocation(blockIndex: 0, cellIndex: 1),
            displayedSource: "same", renderedOffset: 2
        ), 11)
        let code = (markdown as NSString).range(of: "let x = 1").location
        XCTAssertEqual(ReaderInsertionPosition.sourceOffset(
            in: markdown, location: NoteFindLocation(blockIndex: 1, cellIndex: nil),
            displayedSource: "let x = 1", renderedOffset: 4, inlineMarkdown: false
        ), code + 4)
    }

    func testDirectoryDrawerMotionTracksOneContinuousPresentation() {
        let presentation = DirectoryDrawerMotion.presentation(
            isOpen: false,
            translation: 160,
            width: 320
        )

        XCTAssertEqual(presentation.reveal, 160)
        XCTAssertEqual(presentation.progress, 0.5)
        XCTAssertEqual(presentation.contentOffset, 0, accuracy: 0.001)
        XCTAssertEqual(presentation.drawerOffset, -160, accuracy: 0.001)
        XCTAssertEqual(presentation.cornerRadius, 0, accuracy: 0.001)
        XCTAssertEqual(presentation.scrimOpacity, 0.10, accuracy: 0.001)
        XCTAssertEqual(presentation.shadowOpacity, 0.09, accuracy: 0.001)
    }

    func testDirectoryDrawerMotionUsesSymmetricOpenAndClosePresentations() {
        let opening = DirectoryDrawerMotion.presentation(
            isOpen: false,
            translation: 160,
            width: 320
        )
        let closing = DirectoryDrawerMotion.presentation(
            isOpen: true,
            translation: -160,
            width: 320
        )

        XCTAssertEqual(opening, closing)
        XCTAssertEqual(
            DirectoryDrawerMotion.reveal(isOpen: false, translation: -80, width: 320),
            0
        )
        XCTAssertEqual(
            DirectoryDrawerMotion.reveal(isOpen: true, translation: 80, width: 320),
            320
        )
    }

    func testDirectoryDrawerMotionSeparatesHorizontalIntentFromVerticalScrolling() {
        XCTAssertEqual(
            DirectoryDrawerMotion.dragAxis(for: CGSize(width: 3, height: 1)),
            .undecided
        )
        XCTAssertEqual(
            DirectoryDrawerMotion.dragAxis(for: CGSize(width: 7, height: 6.5)),
            .horizontal
        )
        XCTAssertEqual(
            DirectoryDrawerMotion.dragAxis(for: CGSize(width: 9, height: 6)),
            .horizontal
        )
        XCTAssertEqual(
            DirectoryDrawerMotion.dragAxis(for: CGSize(width: 5, height: 9)),
            .vertical
        )
    }

    func testDirectoryDrawerMotionUsesDistanceAndProjectedMomentum() {
        XCTAssertFalse(
            DirectoryDrawerMotion.shouldOpen(
                isOpen: false,
                translation: 120,
                projectedTranslation: 130,
                width: 320
            )
        )
        XCTAssertTrue(
            DirectoryDrawerMotion.shouldOpen(
                isOpen: false,
                translation: 80,
                projectedTranslation: 210,
                width: 320
            )
        )
        XCTAssertFalse(
            DirectoryDrawerMotion.shouldOpen(
                isOpen: true,
                translation: -80,
                projectedTranslation: -210,
                width: 320
            )
        )
        XCTAssertFalse(
            DirectoryDrawerMotion.shouldOpen(
                isOpen: false,
                translation: 16,
                projectedTranslation: 210,
                width: 320
            ),
            "Projected momentum must not complete an opening from an incidental short drag"
        )
        XCTAssertTrue(
            DirectoryDrawerMotion.shouldOpen(
                isOpen: true,
                translation: -16,
                projectedTranslation: -210,
                width: 320
            ),
            "Projected momentum must not complete a closing from an incidental short drag"
        )
    }

    func testDirectoryDrawerHapticStartsWithSettlement() {
        XCTAssertEqual(
            DirectoryDrawerMotion.hapticTiming(wasOpen: false, willOpen: true),
            .atSettlementStart
        )
        XCTAssertNil(DirectoryDrawerMotion.hapticTiming(wasOpen: true, willOpen: true))
    }

    func testDirectoryDrawerKeepsUnchangedTopChromeStatic() {
        XCTAssertFalse(
            DirectoryDrawerMotion.shouldAnimateTopChrome(
                previous: "sidebar.left",
                next: "sidebar.left"
            ),
            "The unchanged leading directory icon must not be reanimated"
        )
        XCTAssertFalse(
            DirectoryDrawerMotion.shouldAnimateTopChrome(
                previous: "Notes",
                next: "Notes"
            ),
            "The unchanged centered Notes title must not be reanimated"
        )
        XCTAssertTrue(
            DirectoryDrawerMotion.shouldAnimateTopChrome(
                previous: "Notes",
                next: "Folders"
            ),
            "A real title change may still use its native transition"
        )
    }

    func testHomeChromeUsesOneRestrainedBidirectionalTitleTransition() {
        XCTAssertEqual(HomeChromeMotion.titleTransition, .opacity)
        XCTAssertEqual(HomeChromeMotion.titleDuration, 0.12)
        XCTAssertEqual(
            HomeChromeMotion.titleDuration(from: .notes, to: .folders, reduceMotion: false),
            HomeChromeMotion.titleDuration(from: .folders, to: .notes, reduceMotion: false)
        )
        XCTAssertEqual(
            HomeChromeMotion.titleDuration(from: .notes, to: .notes, reduceMotion: false),
            0
        )
        XCTAssertEqual(
            HomeChromeMotion.titleDuration(from: .notes, to: .folders, reduceMotion: true),
            0
        )
    }

    func testSuccessfulCaptureUsesFasterDismissalMotion() {
        XCTAssertEqual(HomeChromeMotion.captureDismissDuration(reduceMotion: false), 0.18)
        XCTAssertEqual(HomeChromeMotion.captureDismissDuration(reduceMotion: true), 0)
    }

    func testHomeTopBarUsesNativeTranslucentMaterialOverAdaptiveCanvas() {
        XCTAssertTrue(
            NotesTopBarAppearance.notes.isToolbarBackgroundVisible,
            "The native navigation material should blur content across the full top chrome"
        )
        XCTAssertTrue(
            NotesTopBarAppearance.notes.usesSystemScrollEdgeBlur,
            "The top edge should use native scrolling blur instead of a tinted gradient overlay"
        )
        XCTAssertTrue(
            NotesTopBarAppearance.notes.usesAdaptiveCanvas,
            "The navigation material must preserve the selected light or dark canvas"
        )
        XCTAssertEqual(NotesTopBarAppearance.notes.scrollEdgeBottom, 128)
        XCTAssertEqual(
            NotesTopBarAppearance.notes.scrollEdgeExtensionHeight(chromeBottom: 116),
            12,
            "The system blur should extend to the former opaque header boundary"
        )
        XCTAssertEqual(
            NotesTopBarAppearance.notes.scrollEdgeExtensionHeight(chromeBottom: 132),
            0
        )
    }

    func testHomeFolderScopeIncludesNestedFoldersWithoutPrefixCollisions() {
        XCTAssertTrue(
            HomeFolderScope.contains(
                fileRelativePath: "Projects/UI Lifecycle.md",
                folderRelativePath: "Projects"
            )
        )
        XCTAssertTrue(
            HomeFolderScope.contains(
                fileRelativePath: "Projects/Launch/Brief.md",
                folderRelativePath: "Projects"
            )
        )
        XCTAssertFalse(
            HomeFolderScope.contains(
                fileRelativePath: "Projects2/Unrelated.md",
                folderRelativePath: "Projects"
            )
        )
        XCTAssertFalse(
            HomeFolderScope.contains(
                fileRelativePath: "Archive/Projects/Old.md",
                folderRelativePath: "Projects"
            )
        )
    }

    func testHomeTimelineKeepsPinnedNotesInASectionBesideDateSections() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-08-18T10:00:00Z"))
        let pinned = RecentMarkdownFile(
            id: "Pinned.md",
            relativePath: "Pinned.md",
            title: "Pinned",
            modifiedAt: now.addingTimeInterval(-30 * 24 * 60 * 60),
            isPinned: true
        )
        let recent = RecentMarkdownFile(
            id: "Recent.md",
            relativePath: "Recent.md",
            title: "Recent",
            modifiedAt: now
        )

        let sections = HomeTimelinePresentation.sections(
            for: [.file(recent), .file(pinned)],
            sortedBy: .modified,
            groupByDate: true,
            now: now,
            calendar: calendar
        )

        XCTAssertEqual(sections.map(\.id), ["pinned", "today"])
        XCTAssertEqual(sections.first?.title, String(localized: "Pinned"))
        XCTAssertEqual(sections.first?.entries.map(\.id), ["file:Pinned.md"])
    }

    func testQuickCaptureLaunchPlanSharesComposerWhilePreservingEntryBehavior() {
        XCTAssertEqual(
            QuickCaptureLaunchPlan.make(for: .text),
            QuickCaptureLaunchPlan(
                focusesEditor: true,
                presentsPhotoPicker: false,
                startsAudioRecording: false
            )
        )
        XCTAssertEqual(
            QuickCaptureLaunchPlan.make(for: .audio),
            QuickCaptureLaunchPlan(
                focusesEditor: false,
                presentsPhotoPicker: false,
                startsAudioRecording: true
            )
        )
        XCTAssertTrue(QuickCaptureLaunchPlan.make(for: .image).presentsPhotoPicker)
    }

    func testNoteMetadataUsesDocumentTimestampAndInjectedFallback() {
        let locale = Locale(identifier: "en_US")
        let timeZone = TimeZone(secondsFromGMT: 0)!
        let documentDate = Date(timeIntervalSince1970: 1_700_000_000)
        let fallbackDate = Date(timeIntervalSince1970: 1_600_000_000)

        let documentText = NoteMetadataPresentation.documentText(
            modifiedAt: documentDate,
            fallbackDate: fallbackDate,
            locale: locale,
            timeZone: timeZone
        )
        let fallbackText = NoteMetadataPresentation.documentText(
            modifiedAt: nil,
            fallbackDate: fallbackDate,
            locale: locale,
            timeZone: timeZone
        )

        XCTAssertTrue(documentText.contains("Nov 14, 2023"))
        XCTAssertTrue(documentText.contains("10:13"))
        XCTAssertTrue(fallbackText.contains("Sep 13, 2020"))
        XCTAssertNotEqual(documentText, fallbackText)
    }

    func testMarkdownFrontMatterIsHiddenFromPreviewWithoutChangingSource() {
        let markdown = """
        ---
        aliases:
          - launch
        status: active
        ---
        # Launch Plan

        Ship the release.
        """

        let projection = MarkdownFrontMatterProjection(markdown)

        XCTAssertEqual(
            projection.metadata,
            """
            ---
            aliases:
              - launch
            status: active
            ---
            """
        )
        XCTAssertEqual(
            projection.body,
            """
            # Launch Plan

            Ship the release.
            """
        )
        XCTAssertEqual(
            projection.metadata.map { $0 + "\n" + projection.body },
            markdown
        )
    }

    func testMarkdownWithoutFrontMatterRemainsUnchanged() {
        let markdown = "# Launch Plan\n\nShip the release."
        let projection = MarkdownFrontMatterProjection(markdown)

        XCTAssertNil(projection.metadata)
        XCTAssertEqual(projection.body, markdown)
    }

    func testEditingBodyPreservesAllFrontMatterWithoutShowingMarkers() {
        let markdown = """
        ---
        captured_at: 2026-08-22T15:00:00+08:00
        aliases:
          - inbox
        status: active
        ---
        # Captured Note

        Original
        """
        let projection = MarkdownFrontMatterProjection(markdown)

        XCTAssertFalse(projection.body.contains("---"))
        XCTAssertEqual(
            projection.replacingBody(with: "# Captured Note\n\nUpdated"),
            """
            ---
            captured_at: 2026-08-22T15:00:00+08:00
            aliases:
              - inbox
            status: active
            ---
            # Captured Note

            Updated
            """
        )
    }

    func testNoteMentionRankingPrefersExactTitleOverBodyAndPathMatches() {
        let now = Date()
        let notes = [
            RecentMarkdownFile(
                id: "body",
                relativePath: "Notes/Weekly.md",
                title: "Weekly",
                modifiedAt: now,
                preview: "Project Atlas details"
            ),
            RecentMarkdownFile(
                id: "title",
                relativePath: "Projects/Atlas.md",
                title: "Project Atlas",
                modifiedAt: now.addingTimeInterval(-100)
            ),
        ]

        XCTAssertEqual(
            NoteMentionRanker.rank(notes, query: "Project Atlas").map(\.id),
            ["title", "body"]
        )
    }

    func testPlainBodyTextIsNotStoredAsAnImplicitTitle() {
        let metadata = MarkdownListMetadata.extract(
            from: "Ship the release.\n\nCoordinate launch.",
            fallbackTitle: "Release Plan"
        )

        XCTAssertEqual(metadata.title, "Release Plan")
        XCTAssertEqual(metadata.preview, "Ship the release.\nCoordinate launch.")
    }

    func testEditingReaderUsesOneDirectDismissDetent() {
        XCTAssertEqual(
            ReaderPresentationPolicy.detents(isEditing: true),
            [.large]
        )
        XCTAssertEqual(
            ReaderPresentationPolicy.detents(isEditing: false),
            [.medium, .large]
        )
    }

    func testAppearanceOffersSystemLightAndExistingDarkModes() {
        XCTAssertEqual(MudsnoteAppearance.allCases, [.system, .light, .dark])
        XCTAssertNil(MudsnoteAppearance.system.colorScheme)
        XCTAssertEqual(MudsnoteAppearance.light.colorScheme, .light)
        XCTAssertEqual(MudsnoteAppearance.dark.colorScheme, .dark)
    }

    func testAttachmentPresentationPreferencesPersistAndFollowNoteLifecycle() throws {
        let suiteName = "MudsnoteAttachmentPresentationPreferences-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let preferences = AttachmentPresentationPreferences(defaults: defaults)

        XCTAssertEqual(
            preferences.mode(
                notePath: "Projects/Plan.md",
                attachmentPath: "Attachments/hero.png"
            ),
            .large
        )

        preferences.set(
            .plainLink,
            notePath: "Projects/Plan.md",
            attachmentPath: "Attachments/hero.png"
        )
        XCTAssertEqual(
            AttachmentPresentationPreferences(defaults: defaults).mode(
                notePath: "Projects/Plan.md",
                attachmentPath: "Attachments/hero.png"
            ),
            .plainLink
        )

        preferences.setAll(.small, notePath: "Projects/Plan.md")
        XCTAssertEqual(
            preferences.mode(
                notePath: "Projects/Plan.md",
                attachmentPath: "Attachments/hero.png"
            ),
            .small
        )
        XCTAssertEqual(
            preferences.mode(
                notePath: "Projects/Plan.md",
                attachmentPath: "Attachments/brief.pdf"
            ),
            .small
        )

        preferences.moveNote(from: "Projects/Plan.md", to: "Archive/Plan.md")
        preferences.set(
            .plainLink,
            notePath: "Archive/Plan.md",
            attachmentPath: "Attachments/brief.pdf"
        )
        preferences.moveAttachment(
            notePath: "Archive/Plan.md",
            from: "Attachments/brief.pdf",
            to: "Attachments/launch-brief.pdf"
        )
        XCTAssertEqual(
            preferences.mode(
                notePath: "Archive/Plan.md",
                attachmentPath: "Attachments/launch-brief.pdf"
            ),
            .plainLink
        )
        preferences.moveFolder(from: "Archive", to: "Reference/Archive")
        XCTAssertEqual(
            preferences.mode(
                notePath: "Reference/Archive/Plan.md",
                attachmentPath: "Attachments/launch-brief.pdf"
            ),
            .plainLink
        )
        XCTAssertEqual(
            preferences.mode(
                notePath: "Projects/Plan.md",
                attachmentPath: "Attachments/hero.png"
            ),
            .large
        )

        preferences.removeNote("Reference/Archive/Plan.md")
        XCTAssertEqual(
            preferences.mode(
                notePath: "Reference/Archive/Plan.md",
                attachmentPath: "Attachments/launch-brief.pdf"
            ),
            .large
        )
        XCTAssertNil(defaults.object(forKey: AttachmentPresentationPreferences.defaultsKey))
    }

    @MainActor
    func testNotePDFExporterCreatesAPaginatedPortableDocumentWithoutChangingMarkdown() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let markdown = (["# Project Brief", "A **rendered** Markdown note."]
            + (1...220).map { "- Milestone \($0): ship a polished iPhone experience." })
            .joined(separator: "\n")
        let original = markdown

        let export = try NotePDFExporter.export(
            title: "Launch / Plan",
            markdown: markdown,
            modifiedAt: Date(timeIntervalSince1970: 1_700_000_000),
            directory: root
        )
        let data = try Data(contentsOf: export.url)
        let provider = CGDataProvider(data: data as CFData)
        let document = provider.flatMap(CGPDFDocument.init)

        XCTAssertEqual(markdown, original)
        XCTAssertEqual(export.url.lastPathComponent, "Launch - Plan.pdf")
        XCTAssertTrue(data.starts(with: Data("%PDF".utf8)))
        XCTAssertGreaterThan(document?.numberOfPages ?? 0, 1)
    }

    func testCameraPhotoProducesAValidatedJPEGAttachment() throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 18)).image { context in
            UIColor.systemYellow.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 24, height: 18))
        }

        let data = try CameraPhotoCapture.jpegData(for: image)
        let attachment = try CaptureAttachment.validatedImage(data: data)

        XCTAssertFalse(data.isEmpty)
        XCTAssertEqual(attachment.preferredExtension, "jpg")
    }

    func testCameraPhotoRejectsAnEmptyImage() {
        XCTAssertThrowsError(try CameraPhotoCapture.jpegData(for: UIImage())) { error in
            XCTAssertEqual(error as? CameraPhotoCapture.Error, .invalidImage)
        }
    }

    func testCameraVideoProducesAPortableVideoAttachment() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("Camera Clip.mov")
        try Data([0x00, 0x01, 0x02]).write(to: url)

        let attachment = try CameraPhotoCapture.videoAttachment(at: url)

        XCTAssertEqual(attachment.referenceKind, .video)
        XCTAssertEqual(attachment.preferredExtension, "mov")
        XCTAssertEqual(attachment.filePrefix, "Camera Clip")
    }

    func testMarkdownTagSyntaxReadsAndRewritesOnlyFrontMatterTags() throws {
        let markdown = """
        ---
        author: Donald
        tags:
          - #Project
          - #work
        ---

        # Heading

        Visible #Project and #project.
        `#project` and ``#project`` stay code.
        https://example.com/#project and (#project) stay destinations.

        ~~~text
        #project
        ~~~
        """

        XCTAssertEqual(MarkdownTagSyntax.normalizedTag(" client-work "), "#client-work")
        XCTAssertEqual(MarkdownTagSyntax.normalizedTag("#项目_2"), "#项目_2")
        XCTAssertEqual(MarkdownTagSyntax.normalizedTag("#area/topic"), "#area/topic")
        XCTAssertEqual(MarkdownTagSyntax.normalizedTag("#中文/层级"), "#中文/层级")
        XCTAssertNil(MarkdownTagSyntax.normalizedTag("two words"))
        XCTAssertNil(MarkdownTagSyntax.normalizedTag("#-leading"))
        XCTAssertNil(MarkdownTagSyntax.normalizedTag("#bad/"))
        XCTAssertNil(MarkdownTagSyntax.normalizedTag("#bad//tag"))
        XCTAssertEqual(MarkdownTagSyntax.tags(in: markdown), ["#Project", "#work"])

        let renamed = try XCTUnwrap(MarkdownTagSyntax.rewriting(
            markdown,
            tag: "#PROJECT",
            mutation: .rename(to: "#client")
        ))
        XCTAssertEqual(renamed.occurrenceCount, 1)
        XCTAssertTrue(renamed.markdown.contains("  - client"))
        XCTAssertTrue(renamed.markdown.contains("Visible #Project and #project."))
        XCTAssertTrue(renamed.markdown.contains("`#project` and ``#project``"))
        XCTAssertTrue(renamed.markdown.contains("https://example.com/#project and (#project)"))
        XCTAssertTrue(renamed.markdown.contains("~~~text\n#project\n~~~"))
        XCTAssertEqual(
            MarkdownTagSyntax.adding("launch", to: "# Heading\n\nBody\n"),
            "---\ntags:\n  - launch\n---\n\n# Heading\n\nBody\n"
        )
        XCTAssertEqual(
            MarkdownTagSyntax.adding("#PROJECT", to: markdown),
            markdown
        )

        let deleted = try XCTUnwrap(MarkdownTagSyntax.rewriting(
            "---\ntags: [project, keep]\n---\n\nbefore #project after",
            tag: "project",
            mutation: .delete
        ))
        XCTAssertEqual(deleted.occurrenceCount, 1)
        XCTAssertTrue(deleted.markdown.contains("  - keep"))
        XCTAssertTrue(deleted.markdown.contains("before #project after"))
    }

    func testInlineTagCompletionTracksCaretAndOffersNewOrExistingTags() throws {
        let text = "Body text #pro"
        let draft = try XCTUnwrap(MarkdownTagSyntax.inlineDraft(
            in: text,
            selection: NSRange(location: (text as NSString).length, length: 0)
        ))

        XCTAssertEqual(draft.query, "pro")
        XCTAssertEqual((text as NSString).substring(with: draft.replacementRange), "#pro")
        XCTAssertEqual(
            MarkdownTagSyntax.rankedInlineSuggestions(
                query: draft.query,
                knownTags: ["#archive", "#project", "#product", "#Project"],
                activeTags: ["#archive"]
            ),
            ["#pro", "#product", "#project"]
        )
        XCTAssertNil(MarkdownTagSyntax.inlineDraft(
            in: "Body#pro",
            selection: NSRange(location: 8, length: 0)
        ))
        XCTAssertNil(MarkdownTagSyntax.inlineDraft(
            in: text,
            selection: NSRange(location: 0, length: 4)
        ))
        let hierarchicalText = "Body #area/to"
        XCTAssertEqual(
            MarkdownTagSyntax.inlineDraft(
                in: hierarchicalText,
                selection: NSRange(
                    location: (hierarchicalText as NSString).length,
                    length: 0
                )
            )?.query,
            "area/to"
        )

        let migration = MarkdownTagSyntax.migratingInlineTagsToFrontMatter(
            in: """
            ---
            tags:
              - #archive/path
            ---

            # Heading

            Plan #area/topic.
            Body #project and #work.

            `#code`

            ```
            #fence
            ```

            """
        )
        XCTAssertEqual(
            migration.tags,
            ["#archive/path", "#area/topic", "#project", "#work"]
        )
        XCTAssertEqual(migration.occurrenceCount, 3)
        XCTAssertTrue(migration.body.contains("Plan."))
        XCTAssertTrue(migration.body.contains("Body and."))
        XCTAssertTrue(migration.body.contains("`#code`"))
        XCTAssertTrue(migration.body.contains("#fence"))
        XCTAssertFalse(migration.body.contains("Plan #area/topic"))
        XCTAssertFalse(migration.body.contains("Body #project"))
    }

    func testLocalizedNoteCountUsesSingularEnglishGrammar() {
        XCTAssertEqual(localizedNoteCount(1), "1 Note")
        XCTAssertEqual(localizedNoteCount(2), "2 Notes")
    }

    func testTagSuggestionsReactToInputThenUseSemanticContextAndFrequency() {
        let summaries = [
            TagSummary(name: "#archive", count: 12, semanticTerms: ["finished", "history"]),
            TagSummary(name: "#product", count: 8, semanticTerms: ["roadmap"]),
            TagSummary(
                name: "#project",
                count: 3,
                semanticTerms: ["launch", "client", "roadmap"]
            ),
        ]

        XCTAssertEqual(
            TagSuggestionRanker.rank(
                query: "pro",
                noteText: "Client launch roadmap",
                summaries: summaries
            ).map(\.name),
            ["#project", "#product", "#archive"]
        )
        XCTAssertEqual(
            TagSuggestionRanker.rank(
                query: "arch",
                noteText: "Client launch roadmap",
                summaries: summaries
            ).first?.name,
            "#archive"
        )
    }

    func testTagMutationRenamesAndDeletesAcrossOrdinaryNotes() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let projects = root.appendingPathComponent("Projects", isDirectory: true)
        try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)
        try "---\ntags: [project, work]\n---\n\n# Alpha\n\n#project #work\n`#project`\n".write(
            to: projects.appendingPathComponent("Alpha.md"),
            atomically: true,
            encoding: .utf8
        )
        try "---\ntags: [PROJECT]\n---\n\n# Beta\n\nReview #PROJECT.\n".write(
            to: projects.appendingPathComponent("Beta.md"),
            atomically: true,
            encoding: .utf8
        )
        let inboxURL = root.appendingPathComponent("Inbox.md")
        try "---\ntags: [project]\n---\n\n# Inbox\n\nQuick #project\n".write(
            to: inboxURL,
            atomically: true,
            encoding: .utf8
        )
        let trashNote = root.appendingPathComponent(".mudsnote/Trash/hidden.md")
        try "#project\n".write(to: trashNote, atomically: true, encoding: .utf8)

        let store = MarkdownFileStore()
        await store.configure(root: root)
        _ = try await store.loadLibrarySnapshot()
        let renamed = try await store.mutateTag("#Project", mutation: .rename(to: "#client"))

        XCTAssertEqual(renamed.occurrenceCount, 3)
        XCTAssertEqual(Set(renamed.changedPaths), [
            "Inbox.md",
            "Projects/Alpha.md",
            "Projects/Beta.md",
        ])
        XCTAssertTrue(try String(
            contentsOf: projects.appendingPathComponent("Alpha.md"),
            encoding: .utf8
        ).contains("  - client\n  - work"))
        XCTAssertTrue(
            try String(contentsOf: projects.appendingPathComponent("Beta.md"), encoding: .utf8)
                .contains("Review #PROJECT.")
        )
        XCTAssertTrue(try String(contentsOf: inboxURL, encoding: .utf8).contains("  - client"))
        XCTAssertEqual(try String(contentsOf: trashNote, encoding: .utf8), "#project\n")

        let snapshot = try await store.loadLibrarySnapshot()
        XCTAssertTrue(snapshot.allFiles.contains { $0.tags.contains("#client") })
        XCTAssertEqual(
            snapshot.allFiles.first { $0.relativePath == "Inbox.md" }?.tags,
            ["#client"]
        )

        let deleted = try await store.mutateTag("client", mutation: .delete)
        XCTAssertEqual(deleted.occurrenceCount, 3)
        XCTAssertFalse(try String(contentsOf: inboxURL, encoding: .utf8).contains("#client"))
        do {
            _ = try await store.mutateTag("#missing", mutation: .delete)
            XCTFail("Missing tags should not report a successful mutation")
        } catch {
            XCTAssertEqual(error as? MarkdownTagMutationError, .notFound)
        }
    }

    func testTagSelectionFilterSupportsAnyAllAndExclusions() {
        var filter = TagSelectionFilter()

        XCTAssertTrue(filter.matches(tags: ["#project"]))
        XCTAssertFalse(filter.matches(tags: []))

        filter.cycle("#project")
        XCTAssertEqual(filter.state(for: "#PROJECT"), .included)
        XCTAssertTrue(filter.matches(tags: ["#Project", "#work"]))
        XCTAssertFalse(filter.matches(tags: ["#quick"]))

        filter.cycle("#quick")
        XCTAssertTrue(filter.matches(tags: ["#quick"]))
        filter.matchMode = .all
        XCTAssertTrue(filter.matches(tags: ["#project", "#quick"]))
        XCTAssertFalse(filter.matches(tags: ["#project", "#work"]))

        filter.cycle("#quick")
        XCTAssertEqual(filter.state(for: "#quick"), .excluded)
        XCTAssertFalse(filter.matches(tags: ["#project", "#quick"]))
        XCTAssertTrue(filter.matches(tags: ["#project", "#work"]))

        filter.cycle("#quick")
        filter.clear()
        XCTAssertTrue(filter.isEmpty)
        XCTAssertTrue(filter.matches(tags: ["#work"]))
    }

    func testSmartFolderDefinitionNormalizesAndMatchesAllSupportedFilters() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-07-15T12:00:00Z"))
        let recent = try XCTUnwrap(calendar.date(byAdding: .day, value: -2, to: now))
        let old = try XCTUnwrap(calendar.date(byAdding: .day, value: -45, to: now))

        let normalized = try XCTUnwrap(SmartFolderDefinition(
            name: "  Active Projects  ",
            includedTags: ["project", "#PROJECT", "#work"],
            excludedTags: ["#archive", "#Project"],
            dateFilter: .editedPast7Days,
            attachmentFilter: .withAttachments,
            checklistFilter: .withUncheckedItems,
            pinned: true
        ).normalized)
        XCTAssertEqual(normalized.name, "Active Projects")
        XCTAssertEqual(normalized.includedTags, ["#project", "#work"])
        XCTAssertEqual(normalized.excludedTags, ["#archive"])
        XCTAssertEqual(normalized.filterCount, 7)

        let matchingFile = RecentMarkdownFile(
            id: "Plan.md",
            relativePath: "Plan.md",
            title: "Plan",
            modifiedAt: recent,
            createdAt: old,
            preview: "",
            hasAttachments: true,
            hasChecklist: true,
            hasUncheckedChecklist: true,
            isPinned: true,
            tags: ["#Project", "#work"]
        )
        XCTAssertTrue(normalized.matches(file: matchingFile, now: now, calendar: calendar))

        var rejected = matchingFile
        rejected.tags.append("#archive")
        XCTAssertFalse(normalized.matches(file: rejected, now: now, calendar: calendar))
        rejected = matchingFile
        rejected.hasUncheckedChecklist = false
        XCTAssertFalse(normalized.matches(file: rejected, now: now, calendar: calendar))

        let any = try XCTUnwrap(SmartFolderDefinition(
            name: "Any Project Signal",
            matchMode: .any,
            includedTags: ["#quick"],
            attachmentFilter: .withAttachments
        ).normalized)
        XCTAssertTrue(any.matches(file: matchingFile, now: now, calendar: calendar))

        let memo = MemoBlock(
            id: "memo",
            dateText: "2026-07-15 08:30",
            body: "- [ ] Follow up\n![Photo](Attachments/photo.png)",
            tags: ["#quick"]
        )
        XCTAssertTrue(any.matches(memo: memo, now: now, calendar: calendar))
        XCTAssertNil(SmartFolderDefinition(name: "No Filters").normalized)
        XCTAssertNil(SmartFolderDefinition(name: "Bad/Name", includedTags: ["#project"]).normalized)
    }

    func testSearchSuggestionsProduceStructuredScopedResultsWithoutFakeQueries() throws {
        let now = Date()
        let memoDateFormatter = DateFormatter()
        memoDateFormatter.locale = Locale(identifier: "en_US_POSIX")
        memoDateFormatter.dateFormat = "yyyy-MM-dd HH:mm"
        let attached = RecentMarkdownFile(
            id: "Attached.md",
            relativePath: "Projects/Attached.md",
            title: "Attached",
            modifiedAt: now,
            preview: "Reference file",
            hasAttachments: true
        )
        let pinned = RecentMarkdownFile(
            id: "Pinned.md",
            relativePath: "Pinned.md",
            title: "Pinned",
            modifiedAt: now.addingTimeInterval(-3 * 24 * 60 * 60),
            isPinned: true
        )
        let checklist = RecentMarkdownFile(
            id: "Checklist.md",
            relativePath: "Checklist.md",
            title: "Checklist",
            modifiedAt: now.addingTimeInterval(-120),
            hasChecklist: true,
            hasUncheckedChecklist: true
        )
        let memo = MemoBlock(
            id: "attachment-memo",
            dateText: memoDateFormatter.string(from: now),
            body: "Quick reference\n![Photo](Attachments/photo.png)",
            tags: []
        )
        let files = [attached, pinned, checklist]

        let allAttachments = NotesSearchSuggestion.attachments.results(
            files: files,
            memos: [memo],
            scope: .all,
            now: now
        )
        XCTAssertEqual(Set(allAttachments.map(\.id)), ["file:Projects/Attached.md", "memo:attachment-memo"])
        XCTAssertEqual(
            NotesSearchSuggestion.attachments.results(
                files: files,
                memos: [memo],
                scope: .notes,
                now: now
            ).map(\.id),
            ["file:Projects/Attached.md"]
        )
        XCTAssertEqual(MarkdownSearchScope.allCases, [.all, .notes])
        XCTAssertEqual(
            NotesSearchSuggestion.pinned.results(
                files: files,
                memos: [memo],
                scope: .all,
                now: now
            ).map(\.id),
            ["file:Pinned.md"]
        )
        XCTAssertEqual(
            NotesSearchSuggestion.checklists.results(
                files: files,
                memos: [memo],
                scope: .all,
                now: now
            ).map(\.id),
            ["file:Checklist.md"]
        )
        XCTAssertEqual(
            Set(NotesSearchSuggestion.editedToday.results(
                files: files,
                memos: [memo],
                scope: .all,
                now: now
            ).map(\.id)),
            ["file:Projects/Attached.md", "file:Checklist.md", "memo:attachment-memo"]
        )
    }

    func testSearchFilterMatchesSelectedFolderAndDateBeforeLimiting() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-08-18T10:00:00Z"))
        let filter = MarkdownSearchFilter(
            folderRelativePath: "Projects",
            dateFilter: .editedPast7Days
        )
        let matching = RecentMarkdownFile(
            id: "Projects/Launch.md",
            relativePath: "Projects/Launch.md",
            title: "Launch",
            modifiedAt: now.addingTimeInterval(-2 * 24 * 60 * 60)
        )
        var outsideFolder = matching
        outsideFolder.id = "Archive/Launch.md"
        outsideFolder.relativePath = "Archive/Launch.md"
        var tooOld = matching
        tooOld.id = "Projects/Old.md"
        tooOld.relativePath = "Projects/Old.md"
        tooOld.modifiedAt = now.addingTimeInterval(-8 * 24 * 60 * 60)

        XCTAssertTrue(filter.matches(matching, now: now, calendar: calendar))
        XCTAssertFalse(filter.matches(outsideFolder, now: now, calendar: calendar))
        XCTAssertFalse(filter.matches(tooOld, now: now, calendar: calendar))
    }

    func testSmartFolderStorePersistsLifecycleWithoutMovingNotes() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let noteURL = root.appendingPathComponent("Project.md")
        let markdown = "---\ntags: [project]\n---\n\n# Project\n\nShip it. #project\n"
        try markdown.write(to: noteURL, atomically: true, encoding: .utf8)

        let store = MarkdownFileStore()
        await store.configure(root: root)
        let created = try await store.createSmartFolder(SmartFolderDefinition(
            name: "Projects",
            includedTags: ["#project"]
        ))
        var snapshot = try await store.loadLibrarySnapshot()
        XCTAssertEqual(snapshot.smartFolders, [created])
        XCTAssertTrue(snapshot.smartFolders[0].matches(file: try XCTUnwrap(
            snapshot.allFiles.first { $0.relativePath == "Project.md" }
        )))
        XCTAssertEqual(try String(contentsOf: noteURL, encoding: .utf8), markdown)

        await XCTAssertThrowsErrorAsync(
            try await store.createSmartFolder(SmartFolderDefinition(
                name: "projects",
                includedTags: ["#work"]
            ))
        ) { error in
            XCTAssertEqual(error as? SmartFolderStoreError, .duplicateName)
        }

        var updated = created
        updated.name = "Active Projects"
        updated.matchMode = .any
        updated.includedTags.append("#work")
        _ = try await store.updateSmartFolder(updated)

        let reopenedStore = MarkdownFileStore()
        await reopenedStore.configure(root: root)
        snapshot = try await reopenedStore.loadLibrarySnapshot()
        XCTAssertEqual(snapshot.smartFolders, [try XCTUnwrap(updated.normalized)])
        XCTAssertTrue(FileManager.default.fileExists(atPath: noteURL.path))

        try await reopenedStore.deleteSmartFolder(id: created.id)
        snapshot = try await reopenedStore.loadLibrarySnapshot()
        XCTAssertTrue(snapshot.smartFolders.isEmpty)
        XCTAssertEqual(try String(contentsOf: noteURL, encoding: .utf8), markdown)
    }

    func testDamagedSmartFolderMetadataDoesNotBlockLibraryOrGetOverwritten() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let configurationURL = root.appendingPathComponent(".mudsnote/smart-folders.json")
        let damagedData = Data("not-json".utf8)
        try damagedData.write(to: configurationURL)
        try "# Still Available\n".write(
            to: root.appendingPathComponent("Available.md"),
            atomically: true,
            encoding: .utf8
        )

        let store = MarkdownFileStore()
        await store.configure(root: root)
        let snapshot = try await store.loadLibrarySnapshot()
        XCTAssertTrue(snapshot.smartFolders.isEmpty)
        XCTAssertTrue(snapshot.allFiles.contains { $0.relativePath == "Available.md" })
        XCTAssertEqual(try Data(contentsOf: configurationURL), damagedData)

        await XCTAssertThrowsErrorAsync(
            try await store.createSmartFolder(SmartFolderDefinition(
                name: "Projects",
                includedTags: ["#project"]
            ))
        ) { error in
            XCTAssertEqual(error as? SmartFolderStoreError, .damagedConfiguration)
        }
        XCTAssertEqual(try Data(contentsOf: configurationURL), damagedData)
    }

    @MainActor
    func testDrawingExportProducesBoundedPortablePNG() throws {
        let points = [
            PKStrokePoint(
                location: CGPoint(x: 20, y: 30),
                timeOffset: 0,
                size: CGSize(width: 5, height: 5),
                opacity: 1,
                force: 1,
                azimuth: 0,
                altitude: .pi / 2
            ),
            PKStrokePoint(
                location: CGPoint(x: 120, y: 80),
                timeOffset: 0.1,
                size: CGSize(width: 5, height: 5),
                opacity: 1,
                force: 1,
                azimuth: 0,
                altitude: .pi / 2
            ),
            PKStrokePoint(
                location: CGPoint(x: 220, y: 130),
                timeOffset: 0.2,
                size: CGSize(width: 5, height: 5),
                opacity: 1,
                force: 1,
                azimuth: 0,
                altitude: .pi / 2
            )
        ]
        let stroke = PKStroke(
            ink: PKInk(.pen, color: .black),
            path: PKStrokePath(controlPoints: points, creationDate: Date())
        )
        let drawing = PKDrawing(strokes: [stroke])
        let data = try MarkdownDrawingExport.pngData(
            for: drawing,
            screenScale: 3
        )
        let image = try XCTUnwrap(UIImage(data: data))
        let pixelData = try XCTUnwrap(image.cgImage?.dataProvider?.data as Data?)

        XCTAssertEqual(data.prefix(8), Data([137, 80, 78, 71, 13, 10, 26, 10]))
        XCTAssertTrue(pixelData.contains { $0 < 200 }, "The exported PNG should contain visible ink")
        XCTAssertLessThanOrEqual(max(image.size.width * image.scale, image.size.height * image.scale), 4_096)
        XCTAssertThrowsError(try MarkdownDrawingExport.pngData(for: PKDrawing()))
    }

    func testAudioCaptureErrorsExplainRecovery() {
        XCTAssertNotNil(AudioCaptureError.microphonePermissionDenied.errorDescription)
        XCTAssertNotNil(AudioCaptureError.couldNotStart.errorDescription)
        XCTAssertNotNil(SpeechTranscriptionError.notAuthorized.errorDescription)
        XCTAssertNotNil(SpeechTranscriptionError.recognizerUnavailable.errorDescription)
        XCTAssertNotNil(SpeechTranscriptionError.timedOut.errorDescription)
    }

    @MainActor
    func testSystemCaptureWaitsForLibraryBeforePresenting() {
        let model = AppModel(bootstrapImmediately: false)
        model.handle(url: URL(string: "mudsnote://capture?mode=audio")!)

        XCTAssertFalse(model.isCapturePresented)
        XCTAssertEqual(model.folderStatus, .loading)

        model.folderStatus = .ready(URL(fileURLWithPath: "/tmp/MudsnoteLibrary"))
        model.presentPendingCaptureIfPossible()

        XCTAssertTrue(model.isCapturePresented)
        XCTAssertEqual(model.captureRoute, .audio)
    }

    @MainActor
    func testSearchDeepLinkRequestsLibrarySearchExactlyOnce() {
        let model = AppModel(bootstrapImmediately: false)

        model.handle(url: URL(string: "mudsnote://search")!)

        XCTAssertTrue(model.isLibrarySearchRequested)
        XCTAssertTrue(model.consumeLibrarySearchRequest())
        XCTAssertFalse(model.isLibrarySearchRequested)
        XCTAssertFalse(model.consumeLibrarySearchRequest())
    }

    @MainActor
    func testLatestFolderSelectionWinsAndOnlyPublishesReadySnapshot() async throws {
        let firstRoot = try temporaryRoot()
        let secondRoot = try temporaryRoot()
        defer {
            try? FileManager.default.removeItem(at: firstRoot)
            try? FileManager.default.removeItem(at: secondRoot)
        }
        let suiteName = "MudsnoteCompanionTests.switch.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let access = FolderAccessService(defaults: defaults)
        let model = AppModel(bootstrapImmediately: false, folderAccess: access)
        model.draft.target = .folder("Projects")

        model.selectFolder(firstRoot)
        model.selectFolder(secondRoot)

        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline {
            if case .ready(let root) = model.folderStatus,
               root == secondRoot,
               model.libraryRevision == 1 {
                break
            }
            try await Task.sleep(for: .milliseconds(20))
        }

        guard case .ready(let selectedRoot) = model.folderStatus else {
            return XCTFail("The latest folder never became ready")
        }
        guard model.libraryRevision == 1 else {
            return XCTFail("The latest folder snapshot never finished publishing")
        }
        XCTAssertEqual(selectedRoot, secondRoot)
        XCTAssertEqual(access.currentRoot, secondRoot)
        XCTAssertEqual(model.draft.target, .folder(nil))
        XCTAssertEqual(model.libraryFiles.count, 0)
        XCTAssertEqual(model.libraryRevision, 1)
    }

    @MainActor
    func testFolderShellAppearsBeforeInitialLibraryIndexCompletes() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let suiteName = "MudsnoteCompanionTests.cold-launch.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let access = FolderAccessService(defaults: defaults)
        let (barrier, releaseBarrier) = AsyncStream<Void>.makeStream()
        let model = AppModel(
            bootstrapImmediately: false,
            folderAccess: access,
            initialLibraryLoadBarrier: {
                for await _ in barrier { break }
            }
        )

        model.selectFolder(root)

        let shellDeadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < shellDeadline {
            if case .ready = model.folderStatus { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        guard case .ready(let selectedRoot) = model.folderStatus else {
            return XCTFail("The library shell never became ready")
        }
        XCTAssertEqual(selectedRoot, root)
        XCTAssertTrue(model.isInitialLibraryLoading)
        XCTAssertEqual(model.libraryRevision, 0)

        releaseBarrier.yield()
        releaseBarrier.finish()

        let indexDeadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < indexDeadline, model.isInitialLibraryLoading {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(model.isInitialLibraryLoading)
        XCTAssertEqual(model.libraryRevision, 1)
        XCTAssertEqual(model.libraryFiles.count, 0)
    }

    @MainActor
    func testAblationPendingReplayDoesNotBlockInteractiveShell() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let store = MarkdownFileStore()
        await store.configure(root: root)
        let pending = try await store.preparePendingWrite(
            for: CaptureDraft(body: "Replay after shell"),
            root: root
        )
        let queue = PendingWriteQueue(root: root)
        try await queue.load()
        try await queue.enqueue(pending)

        let suiteName = "MudsnoteCompanionTests.replay-shell.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let (barrier, releaseBarrier) = AsyncStream<Void>.makeStream()
        let model = AppModel(
            bootstrapImmediately: false,
            folderAccess: FolderAccessService(defaults: defaults),
            restoreDraftImmediately: false,
            defaults: defaults,
            initialLibraryLoadBarrier: {
                for await _ in barrier { break }
            }
        )

        model.selectFolder(root)

        let shellDeadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < shellDeadline {
            if case .ready = model.folderStatus { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        guard case .ready = model.folderStatus else {
            return XCTFail("The interactive shell was blocked by pending replay")
        }
        XCTAssertTrue(model.isInitialLibraryLoading)
        XCTAssertEqual(model.syncStatus, .pending)
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: root.appendingPathComponent(pending.targetRelativePath).path
            ),
            "The control barrier must still be holding replay while the shell is visible"
        )

        releaseBarrier.yield()
        releaseBarrier.finish()
        let replayDeadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < replayDeadline, model.isInitialLibraryLoading {
            try await Task.sleep(for: .milliseconds(10))
        }

        XCTAssertFalse(model.isInitialLibraryLoading)
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: root.appendingPathComponent(pending.targetRelativePath).path
            )
        )
        let verificationQueue = PendingWriteQueue(root: root)
        try await verificationQueue.load()
        let remainingCount = await verificationQueue.pendingCount()
        XCTAssertEqual(remainingCount, 0)
    }

    @MainActor
    func testSceneActivationReloadsSharedQueueAndExternalMarkdownChanges() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let suiteName = "MudsnoteCompanionTests.resume.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let access = FolderAccessService(defaults: defaults)
        let model = AppModel(bootstrapImmediately: false, folderAccess: access)
        model.selectFolder(root)

        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline {
            if case .ready = model.folderStatus { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        guard case .ready = model.folderStatus else {
            return XCTFail("The test library never became ready")
        }

        try "# External note\n\nChanged while the app was inactive.\n".write(
            to: root.appendingPathComponent("External.md"),
            atomically: true,
            encoding: .utf8
        )
        let extensionQueue = PendingWriteQueue(root: root)
        try await extensionQueue.load()
        try await extensionQueue.enqueue(
            PendingWrite(
                id: UUID(),
                createdAt: .now,
                targetRelativePath: "Inbox.md",
                markdownBlock: "Captured by an extension while inactive\n",
                attachments: []
            )
        )

        let revisionBeforeResume = model.libraryRevision
        await model.refreshAfterSceneActivation()

        XCTAssertTrue(model.libraryFiles.contains { $0.relativePath == "External.md" })
        XCTAssertGreaterThan(model.libraryRevision, revisionBeforeResume)
        XCTAssertEqual(model.syncStatus, .idle)
        XCTAssertTrue(
            try String(contentsOf: root.appendingPathComponent("Inbox.md"), encoding: .utf8)
                .contains("Captured by an extension while inactive")
        )
        let verificationQueue = PendingWriteQueue(root: root)
        try await verificationQueue.load()
        let remainingCount = await verificationQueue.pendingCount()
        XCTAssertEqual(remainingCount, 0)
    }

    @MainActor
    func testLaunchReplaysAlreadyWrittenIndependentNoteWithoutLeavingQueueFailure() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let projects = root.appendingPathComponent("Projects", isDirectory: true)
        try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)

        let store = MarkdownFileStore()
        await store.configure(root: root)
        let pending = try await store.preparePendingWrite(
            for: CaptureDraft(
                body: "Recovered independent note",
                target: .folder("Projects")
            ),
            root: root,
            now: Date(timeIntervalSince1970: 1_754_640_000)
        )
        let queue = PendingWriteQueue(root: root)
        try await queue.load()
        try await queue.enqueue(pending)
        try await store.performPendingWrite(pending)

        let suiteName = "MudsnoteCompanionTests.launch-replay.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = AppModel(
            bootstrapImmediately: false,
            folderAccess: FolderAccessService(defaults: defaults),
            restoreDraftImmediately: false,
            defaults: defaults
        )
        model.selectFolder(root)

        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline, model.isInitialLibraryLoading {
            try await Task.sleep(for: .milliseconds(20))
        }

        XCTAssertFalse(model.isInitialLibraryLoading)
        XCTAssertTrue(
            model.libraryFiles.contains { $0.relativePath == pending.targetRelativePath }
        )
        XCTAssertNotEqual(model.statusToast?.message, String(localized: "Queue replay failed"))
        let verificationQueue = PendingWriteQueue(root: root)
        try await verificationQueue.load()
        let remainingCount = await verificationQueue.pendingCount()
        XCTAssertEqual(remainingCount, 0)
    }

    @MainActor
    func testLaunchRecoversConflictedPendingNoteAsVisibleMarkdown() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let projects = root.appendingPathComponent("Projects", isDirectory: true)
        try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)
        let existingURL = projects.appendingPathComponent("Conflict.md")
        let existingMarkdown = "# Conflict\n\nExisting user content.\n"
        try existingMarkdown.write(to: existingURL, atomically: true, encoding: .utf8)
        let pending = PendingWrite(
            id: UUID(uuidString: "4A680D7E-EF37-4CB4-9F7D-FF0704073294")!,
            createdAt: Date(timeIntervalSince1970: 1_754_640_000),
            targetRelativePath: "Projects/Conflict.md",
            markdownBlock: "Pending content that must be preserved",
            attachments: []
        )
        let queue = PendingWriteQueue(root: root)
        try await queue.load()
        try await queue.enqueue(pending)

        let suiteName = "MudsnoteCompanionTests.launch-conflict.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = AppModel(
            bootstrapImmediately: false,
            folderAccess: FolderAccessService(defaults: defaults),
            restoreDraftImmediately: false,
            defaults: defaults
        )
        model.selectFolder(root)

        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline, model.isInitialLibraryLoading {
            try await Task.sleep(for: .milliseconds(20))
        }

        XCTAssertFalse(model.isInitialLibraryLoading)
        XCTAssertNotEqual(model.statusToast?.message, String(localized: "Queue replay failed"))
        XCTAssertEqual(try String(contentsOf: existingURL, encoding: .utf8), existingMarkdown)
        let recoveredPath = "Projects/Conflict 4a680d7e-ef37-4cb4-9f7d-ff0704073294.md"
        let recoveredURL = root.appendingPathComponent(recoveredPath)
        XCTAssertEqual(
            try String(contentsOf: recoveredURL, encoding: .utf8),
            "# Conflict\n\nPending content that must be preserved\n"
        )
        XCTAssertTrue(
            model.libraryFiles.contains { $0.relativePath == recoveredPath }
        )
        let verificationQueue = PendingWriteQueue(root: root)
        try await verificationQueue.load()
        let remainingCount = await verificationQueue.pendingCount()
        XCTAssertEqual(remainingCount, 0)
        XCTAssertFalse(model.conflictWarnings.contains { $0.contains("queue-failed-") })
    }

    @MainActor
    func testTrashRemovesNoteBeforeFullLibraryRefreshCompletes() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let suiteName = "MudsnoteCompanionTests.trash-projection.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let projects = root.appendingPathComponent("Projects", isDirectory: true)
        try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)
        try "# Delete Immediately\n\nDo not wait for a rescan.\n".write(
            to: projects.appendingPathComponent("Delete Immediately.md"),
            atomically: true,
            encoding: .utf8
        )
        let access = FolderAccessService(defaults: defaults)
        let (refreshBarrier, releaseRefresh) = AsyncStream<Void>.makeStream()
        let model = AppModel(
            bootstrapImmediately: false,
            folderAccess: access,
            libraryRefreshBarrier: {
                for await _ in refreshBarrier { break }
            }
        )
        model.selectFolder(root)

        let inventoryDeadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < inventoryDeadline,
              model.libraryFiles.contains(where: { $0.relativePath != "Inbox.md" }) == false {
            try await Task.sleep(for: .milliseconds(10))
        }
        let file = try XCTUnwrap(
            model.libraryFiles.first { $0.relativePath != "Inbox.md" }
        )
        let originalCount = model.libraryFiles.count
        let trashTask = Task { await model.trashNote(file) }

        let removalDeadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < removalDeadline,
              model.libraryFiles.contains(where: { $0.relativePath == file.relativePath }) {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(
            model.libraryFiles.contains { $0.relativePath == file.relativePath },
            "The visible projection should update before the full filesystem refresh"
        )
        XCTAssertEqual(model.libraryFiles.count, originalCount - 1)
        XCTAssertEqual(model.librarySummary.allNotesCount, originalCount - 1)
        XCTAssertEqual(model.librarySummary.recentlyDeletedCount, 1)

        releaseRefresh.yield()
        releaseRefresh.finish()
        let didTrash = await trashTask.value
        XCTAssertTrue(didTrash)
        XCTAssertFalse(model.libraryFiles.contains { $0.relativePath == file.relativePath })
        XCTAssertEqual(model.trashedFiles.first?.originalRelativePath, file.relativePath)
    }

    @MainActor
    func testNewCaptureIsDurableOpenableAndDeletableWithPendingSyncStatus() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let suiteName = "MudsnoteCompanionTests.capture-durable.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = AppModel(
            bootstrapImmediately: false,
            folderAccess: FolderAccessService(defaults: defaults),
            restoreDraftImmediately: false,
            defaults: defaults
        )
        model.selectFolder(root)

        let libraryDeadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < libraryDeadline, model.isInitialLibraryLoading {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(model.isInitialLibraryLoading)

        model.draft = CaptureDraft(
            body: "Open After Create",
            target: .folder(nil)
        )
        model.sendDraft(continueCapturing: false)
        let captureDeadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < captureDeadline, model.isSendingDraft {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(model.isSendingDraft)

        let created = try XCTUnwrap(
            model.libraryFiles.first { $0.title == "Open After Create" }
        )
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: root.appendingPathComponent(created.relativePath).path
            )
        )

        model.openFile(created)
        let openDeadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < openDeadline, model.selectedDocument == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(model.selectedDocument?.relativePath, created.relativePath)
        XCTAssertTrue(model.selectedDocument?.markdown.contains("Open After Create") == true)

        model.draft = CaptureDraft(
            body: "Open After Create",
            target: .folder(nil)
        )
        model.sendDraft(continueCapturing: false)
        let duplicateDeadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < duplicateDeadline, model.isSendingDraft {
            try await Task.sleep(for: .milliseconds(10))
        }
        let matchingFiles = model.libraryFiles.filter {
            $0.title.hasPrefix("Open After Create")
        }
        XCTAssertEqual(matchingFiles.count, 2)
        XCTAssertEqual(Set(matchingFiles.map(\.relativePath)).count, 2)

        model.syncStatus = .pending
        let didTrash = await model.trashNote(created)
        XCTAssertTrue(didTrash)
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: root.appendingPathComponent(created.relativePath).path
            )
        )
    }

    func testForegroundTextCaptureNeverUsesPendingInfrastructure() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let queue = PendingWriteQueue(root: root)
        try await queue.load()
        let queueURL = root.appendingPathComponent(".mudsnote/queue.json")
        let queueBytesBefore = try Data(contentsOf: queueURL)

        let store = MarkdownFileStore()
        await store.configure(root: root)
        let created = try await store.createCapturedMarkdown(
            from: CaptureDraft(body: "Direct foreground capture"),
            root: root,
            now: Date(timeIntervalSince1970: 1_754_640_000)
        )

        XCTAssertEqual(created.relativePath, "Direct foreground capture.md")
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(created.relativePath).path))
        XCTAssertEqual(try Data(contentsOf: queueURL), queueBytesBefore)
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: root.appendingPathComponent(".mudsnote/write-claims").path
            )
        )
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: root.appendingPathComponent(".mudsnote/completed-writes").path
            )
        )
    }

    func testCapturedNoteUsesFirstLineOnceAndHidesContextInFrontMatter() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let store = MarkdownFileStore()
        await store.configure(root: root)
        let createdAt = Date(timeIntervalSince1970: 1_754_640_000)

        let created = try await store.createCapturedMarkdown(
            from: CaptureDraft(
                body: "Trip plan\nBook the train\nPack a charger",
                createdAt: createdAt,
                locationStamp: "Shanghai Hongqiao",
                weatherStamp: "Cloudy · 27°C"
            ),
            root: root,
            now: createdAt
        )
        let markdown = try String(
            contentsOf: root.appendingPathComponent(created.relativePath),
            encoding: .utf8
        )
        let projection = MarkdownFrontMatterProjection(markdown)

        XCTAssertTrue(markdown.hasPrefix("---\ncaptured_at:"))
        XCTAssertTrue(markdown.contains("location: \"Shanghai Hongqiao\""))
        XCTAssertTrue(markdown.contains("weather: \"Cloudy · 27°C\""))
        XCTAssertEqual(markdown.components(separatedBy: "Trip plan").count - 1, 1)
        XCTAssertEqual(created.title, "Trip plan")
        XCTAssertEqual(
            projection.body.trimmingCharacters(in: .whitespacesAndNewlines),
            "# Trip plan\n\nBook the train\nPack a charger"
        )
        XCTAssertEqual(created.preview, "Book the train\nPack a charger")
    }

    func testConcurrentDirectCapturesWithSameTitleAndContentCreateTwoFiles() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let firstStore = MarkdownFileStore()
        let secondStore = MarkdownFileStore()
        await firstStore.configure(root: root)
        await secondStore.configure(root: root)
        let draft = CaptureDraft(body: "Concurrent direct capture")
        let now = Date(timeIntervalSince1970: 1_754_640_000)

        async let first = firstStore.createCapturedMarkdown(from: draft, root: root, now: now)
        async let second = secondStore.createCapturedMarkdown(from: draft, root: root, now: now)
        let files = try await [first, second]

        XCTAssertEqual(Set(files.map(\.relativePath)).count, 2)
        XCTAssertTrue(files.allSatisfy {
            FileManager.default.fileExists(atPath: root.appendingPathComponent($0.relativePath).path)
        })
    }

    func testAblationDirectoryCoordinationNotifiesRegisteredFilePresenter() async throws {
        let controlRoot = try temporaryRoot()
        let coordinatedRoot = try temporaryRoot()
        defer {
            try? FileManager.default.removeItem(at: controlRoot)
            try? FileManager.default.removeItem(at: coordinatedRoot)
        }
        try FolderInitializer.initialize(controlRoot)
        try FolderInitializer.initialize(coordinatedRoot)

        let controlPresenter = DirectoryWriteFilePresenterProbe(url: controlRoot)
        let coordinatedPresenter = DirectoryWriteFilePresenterProbe(url: coordinatedRoot)
        NSFileCoordinator.addFilePresenter(controlPresenter)
        NSFileCoordinator.addFilePresenter(coordinatedPresenter)
        defer {
            NSFileCoordinator.removeFilePresenter(controlPresenter)
            NSFileCoordinator.removeFilePresenter(coordinatedPresenter)
        }

        let controlStore = MarkdownFileStore(
            directoryWriteCoordinationMode: .uncoordinatedForTesting
        )
        await controlStore.configure(root: controlRoot)
        _ = try await controlStore.createCapturedMarkdown(
            from: CaptureDraft(body: "Uncoordinated control"),
            root: controlRoot
        )

        let coordinatedStore = MarkdownFileStore()
        await coordinatedStore.configure(root: coordinatedRoot)
        _ = try await coordinatedStore.createCapturedMarkdown(
            from: CaptureDraft(body: "Coordinated protected path"),
            root: coordinatedRoot
        )

        XCTAssertEqual(controlPresenter.relinquishCount, 0)
        XCTAssertGreaterThan(coordinatedPresenter.relinquishCount, 0)
    }

    @MainActor
    func testHistoricalFailedQueueArtifactDoesNotEmitStartupRecoveryToast() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let recoveryFilename = "queue-failed-5d63bd41-8cb9-4607-a719-83a5ef1a37a7.json"
        try Data("preserved diagnostic".utf8).write(
            to: root.appendingPathComponent(".mudsnote/\(recoveryFilename)")
        )
        let suiteName = "MudsnoteCompanionTests.historical-recovery.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = AppModel(
            bootstrapImmediately: false,
            folderAccess: FolderAccessService(defaults: defaults),
            restoreDraftImmediately: false,
            defaults: defaults
        )

        model.selectFolder(root)
        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline, model.isInitialLibraryLoading {
            try await Task.sleep(for: .milliseconds(10))
        }

        XCTAssertFalse(model.isInitialLibraryLoading)
        XCTAssertNotEqual(
            model.statusToast?.message,
            String(localized: "Damaged pending captures were preserved")
        )
        XCTAssertTrue(model.conflictWarnings.contains { $0.contains(recoveryFilename) })
    }

    @MainActor
    func testNewQueueQuarantineEmitsRecoveryToastOnDiscovery() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        try Data("not valid queue json".utf8).write(
            to: root.appendingPathComponent(".mudsnote/queue.json")
        )
        let suiteName = "MudsnoteCompanionTests.new-quarantine.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = AppModel(
            bootstrapImmediately: false,
            folderAccess: FolderAccessService(defaults: defaults),
            restoreDraftImmediately: false,
            defaults: defaults
        )

        model.selectFolder(root)
        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline, model.isInitialLibraryLoading {
            try await Task.sleep(for: .milliseconds(10))
        }

        XCTAssertEqual(
            model.statusToast?.message,
            String(localized: "Damaged pending captures were preserved")
        )
        XCTAssertTrue(model.conflictWarnings.contains { $0.contains("queue-damaged-") })
    }

    func testMarkdownBlockFormat() {
        let date = Date(timeIntervalSince1970: 1_717_747_920)
        let block = MarkdownFileStore.markdownBlock(
            body: "把 iCloud 文件夹作为唯一数据源。",
            tags: "#闪念",
            attachmentReferences: [
                MarkdownAttachmentReference(relativePath: "Attachments/2026/06/IMG-test.jpg", kind: .image),
                MarkdownAttachmentReference(relativePath: "Attachments/2026/06/launch-test.mp4", kind: .video),
                MarkdownAttachmentReference(relativePath: "Attachments/2026/06/audio-test.m4a", kind: .audio)
            ],
            attachmentTags: ["#图片"],
            now: date
        )

        XCTAssertFalse(block.contains("2024-06-07"))
        XCTAssertFalse(block.contains("mudsnote-write:"))
        XCTAssertTrue(block.hasPrefix("把 iCloud 文件夹作为唯一数据源。"))
        XCTAssertTrue(block.contains("![Image](Attachments/2026/06/IMG-test.jpg)"))
        XCTAssertTrue(block.contains("[Video](Attachments/2026/06/launch-test.mp4)"))
        XCTAssertTrue(block.contains("[Audio](Attachments/2026/06/audio-test.m4a)"))
        XCTAssertTrue(block.contains("#闪念 #图片"))
    }

    func testStandaloneNotesAreCreatedAsUniquePortableMarkdownFiles() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("Projects", isDirectory: true),
            withIntermediateDirectories: true
        )
        let store = MarkdownFileStore()
        await store.configure(root: root)

        let first = try await store.createMarkdownDocument()
        let second = try await store.createMarkdownDocument()
        let project = try await store.createMarkdownDocument(inFolder: "Projects")

        XCTAssertEqual(first.relativePath, "Untitled Note.md")
        XCTAssertEqual(second.relativePath, "Untitled Note 2.md")
        XCTAssertEqual(project.relativePath, "Projects/Untitled Note.md")
        XCTAssertTrue(first.isNew)
        XCTAssertEqual(
            try String(contentsOf: root.appendingPathComponent(first.relativePath), encoding: .utf8),
            ""
        )

        let saved = try await store.finalizeNewMarkdownDocument(
            relativePath: first.relativePath,
            markdown: "# Standalone note / launch\n",
            expectedMarkdown: ""
        )
        XCTAssertFalse(saved.isNew)
        XCTAssertEqual(saved.relativePath, "Standalone note - launch.md")
        XCTAssertEqual(saved.markdown, "# Standalone note / launch\n")
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(first.relativePath).path))

        try await store.discardEmptyNewMarkdownDocument(relativePath: second.relativePath)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(second.relativePath).path))
        try await store.discardEmptyNewMarkdownDocument(relativePath: saved.relativePath)
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(saved.relativePath).path))
    }

    func testInboxParserFindsMemoBlocks() {
        let markdown = """
        # Inbox

        ## 2026-06-07 14:32

        <!-- mudsnote-tags: #闪念 -->

        第一条

        ## 2026-06-07 14:35

        ![Image](Attachments/2026/06/IMG.jpg)

        #图片

        <!-- mudsnote-write:1e989c6a-2aae-47c5-a8e7-4c7d854cb2d8 -->
        """

        let blocks = InboxParser.parse(markdown)
        XCTAssertEqual(blocks.count, 2)
        XCTAssertEqual(blocks.first?.dateText, "2026-06-07 14:35")
        XCTAssertFalse(blocks.first?.body.contains("mudsnote-write") ?? true)
        XCTAssertEqual(
            blocks.first?.writeMarker,
            "<!-- mudsnote-write:1e989c6a-2aae-47c5-a8e7-4c7d854cb2d8 -->"
        )
        XCTAssertEqual(blocks.last?.tags, ["#闪念"])
    }

    @MainActor
    func testInboxRewritePreservesHiddenWriteMarker() {
        let marker = "<!-- mudsnote-write:1e989c6a-2aae-47c5-a8e7-4c7d854cb2d8 -->"
        let memo = MemoBlock(
            id: "memo",
            dateText: "2026-06-07 14:35",
            body: "Visible body",
            tags: [],
            writeMarker: marker
        )

        let rewritten = InboxParser.markdown(forDisplayItems: [memo])
        XCTAssertTrue(rewritten.contains(marker))
        let reparsed = InboxParser.parse(rewritten)
        XCTAssertEqual(reparsed.first?.body, "Visible body")
        XCTAssertEqual(reparsed.first?.writeMarker, marker)
    }

    func testCaptureTargetRelativePaths() {
        XCTAssertNil(CaptureTarget.folder(nil).relativeFolderPath)
        XCTAssertEqual(
            CaptureTarget.folder("000-inbox").relativeFolderPath,
            "000-inbox"
        )
    }

    func testCaptureFolderPreferencesRequireAnExplicitExistingDefault() throws {
        let suiteName = "MudsnoteCompanionTests.capture-folders.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let preferences = CaptureFolderPreferences(defaults: defaults)
        let folders = LibraryFolderNode.makeTree(
            directoryPaths: ["Inbox", "Projects", "Projects/Launch"],
            files: []
        )

        XCTAssertNil(preferences.resolveDefaultFolder(in: folders))

        preferences.setDefaultFolder("Projects/Launch")
        XCTAssertEqual(preferences.resolveDefaultFolder(in: folders), "Projects/Launch")

        preferences.setDefaultFolder("Deleted Folder")
        XCTAssertNil(preferences.resolveDefaultFolder(in: folders))
        XCTAssertEqual(preferences.storedDefaultFolder, nil)
    }

    func testCaptureFolderPreferencesKeepTenMostRecentExistingWritableFolders() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let suiteName = "MudsnoteCompanionTests.capture-recents.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let preferences = CaptureFolderPreferences(defaults: defaults)
        let paths = (0..<12).map { "Folder \($0)" }
        for path in paths {
            try FileManager.default.createDirectory(
                at: root.appendingPathComponent(path, isDirectory: true),
                withIntermediateDirectories: true
            )
        }
        let folders = LibraryFolderNode.makeTree(directoryPaths: paths, files: [])
        let base = Date(timeIntervalSince1970: 1_755_000_000)

        for (index, path) in paths.enumerated() {
            preferences.recordSuccessfulSave(
                to: path,
                at: base.addingTimeInterval(TimeInterval(index))
            )
        }
        preferences.recordSuccessfulSave(
            to: "Folder 5",
            at: base.addingTimeInterval(100)
        )

        XCTAssertEqual(
            preferences.recentFolders(in: folders, libraryRoot: root).map(\.relativePath),
            ["Folder 5", "Folder 11", "Folder 10", "Folder 9", "Folder 8",
             "Folder 7", "Folder 6", "Folder 4", "Folder 3", "Folder 2"]
        )

        try FileManager.default.removeItem(
            at: root.appendingPathComponent("Folder 11", isDirectory: true)
        )
        let remainingFolders = LibraryFolderNode.makeTree(
            directoryPaths: paths.filter { $0 != "Folder 11" },
            files: []
        )
        XCTAssertFalse(
            preferences.recentFolders(in: remainingFolders, libraryRoot: root)
                .contains { $0.relativePath == "Folder 11" }
        )
    }

    func testDefaultSelectionAndCancelledCaptureDoNotCreateRecentFolderHistory() throws {
        let suiteName = "MudsnoteCompanionTests.capture-history-boundary.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let preferences = CaptureFolderPreferences(defaults: defaults)
        let folders = LibraryFolderNode.makeTree(
            directoryPaths: ["Inbox", "Projects"],
            files: []
        )

        preferences.setDefaultFolder("Projects")

        XCTAssertEqual(preferences.resolveDefaultFolder(in: folders), "Projects")
        XCTAssertTrue(preferences.recentFolders(in: folders, libraryRoot: nil).isEmpty)
    }

    @MainActor
    func testOnlyCompletedCaptureWriteUpdatesRecentFolderHistory() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("Projects", isDirectory: true),
            withIntermediateDirectories: true
        )
        let suiteName = "MudsnoteCompanionTests.capture-success-history.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let recoveryDirectory = root.appendingPathComponent(".test-draft", isDirectory: true)
        let model = AppModel(
            bootstrapImmediately: false,
            folderAccess: FolderAccessService(defaults: defaults),
            draftRecoveryStore: CaptureDraftRecoveryStore(directory: recoveryDirectory),
            restoreDraftImmediately: false,
            defaults: defaults
        )
        model.selectFolder(root)

        let readyDeadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < readyDeadline, model.allFolders.isEmpty {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertNil(model.defaultCaptureFolderPath)

        model.selectCaptureFolder("Missing")
        model.draft.body = "This save must fail"
        model.sendDraft(continueCapturing: false)
        let failedDeadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < failedDeadline, model.isSendingDraft {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertNotNil(model.captureSubmissionIssue)
        XCTAssertTrue(model.recentCaptureFolders.isEmpty)

        model.draft.body = "This save completes"
        model.selectCaptureFolder("Projects")
        model.sendDraft(continueCapturing: false)
        let savedDeadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < savedDeadline,
              model.recentCaptureFolders.first?.relativePath != "Projects" {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(model.recentCaptureFolders.first?.relativePath, "Projects")
    }

    @MainActor
    func testAblationDurableFallbackRetainsTransientForegroundFailure() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let suiteName = "MudsnoteCompanionTests.capture-fallback.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = AppModel(
            bootstrapImmediately: false,
            folderAccess: FolderAccessService(defaults: defaults),
            draftRecoveryStore: CaptureDraftRecoveryStore(
                directory: root.appendingPathComponent(".test-draft", isDirectory: true)
            ),
            restoreDraftImmediately: false,
            defaults: defaults,
            foregroundCaptureWriter: { _, _, _ in
                throw CocoaError(.fileWriteUnknown)
            }
        )
        model.selectFolder(root)

        let readyDeadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < readyDeadline {
            if case .ready = model.folderStatus { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        guard case .ready = model.folderStatus else {
            return XCTFail("Fixture library did not become ready")
        }

        model.draft.body = "Keep this capture durable"
        model.sendDraft(continueCapturing: false)
        let saveDeadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < saveDeadline, model.isSendingDraft {
            try await Task.sleep(for: .milliseconds(20))
        }

        XCTAssertNil(model.captureSubmissionIssue)
        XCTAssertFalse(model.draft.canSend)
        XCTAssertEqual(model.syncStatus, .pending)
        XCTAssertEqual(
            model.statusToast?.message,
            String(localized: "Saved to pending queue")
        )
        let verificationQueue = PendingWriteQueue(root: root)
        try await verificationQueue.load()
        let pendingCount = await verificationQueue.pendingCount()
        let pendingItems = await verificationQueue.allItems()
        XCTAssertEqual(pendingCount, 1)
        XCTAssertEqual(
            pendingItems.first?.targetRelativePath
                .contains("Keep this capture durable"),
            true
        )

        model.replayQueue()
        let replayDeadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < replayDeadline, model.syncStatus != .idle {
            try await Task.sleep(for: .milliseconds(20))
        }
        let replayedQueue = PendingWriteQueue(root: root)
        try await replayedQueue.load()
        let replayedPendingCount = await replayedQueue.pendingCount()
        XCTAssertEqual(replayedPendingCount, 0)
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: root.appendingPathComponent(
                    try XCTUnwrap(pendingItems.first?.targetRelativePath)
                ).path
            )
        )
    }

    @MainActor
    func testAblationFullRefreshDoesNotExtendCaptureSubmissionLatency() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let suiteName = "MudsnoteCompanionTests.capture-refresh.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let (refreshBarrier, releaseRefresh) = AsyncStream<Void>.makeStream()
        let model = AppModel(
            bootstrapImmediately: false,
            folderAccess: FolderAccessService(defaults: defaults),
            restoreDraftImmediately: false,
            defaults: defaults,
            libraryRefreshBarrier: {
                for await _ in refreshBarrier { break }
            }
        )
        model.selectFolder(root)

        let readyDeadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < readyDeadline, model.isInitialLibraryLoading {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(model.isInitialLibraryLoading)

        let imageData = try XCTUnwrap(Data(base64Encoded: Self.onePixelPNG))
        model.draft = CaptureDraft(
            body: "Refresh must not hold save",
            attachments: [.image(data: imageData, preferredExtension: "png")]
        )
        model.sendDraft(continueCapturing: false)
        let saveDeadline = ContinuousClock.now + .seconds(2)
        while ContinuousClock.now < saveDeadline, model.isSendingDraft {
            try await Task.sleep(for: .milliseconds(10))
        }

        XCTAssertFalse(
            model.isSendingDraft,
            "A successful durable write must finish before the background inventory refresh"
        )
        XCTAssertNil(model.captureSubmissionIssue)
        XCTAssertTrue(
            model.libraryFiles.contains {
                $0.relativePath == "Refresh must not hold save.md"
            }
        )

        try await Task.sleep(for: .milliseconds(250))
        XCTAssertFalse(model.isSendingDraft)
        releaseRefresh.yield()
        releaseRefresh.finish()
    }

    @MainActor
    func testPostWriteRefreshCoalescesRapidCaptureBurst() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let suiteName = "MudsnoteCompanionTests.capture-refresh-burst.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let refreshCounter = LockedCounter()
        let model = AppModel(
            bootstrapImmediately: false,
            folderAccess: FolderAccessService(defaults: defaults),
            restoreDraftImmediately: false,
            defaults: defaults,
            libraryRefreshBarrier: {
                refreshCounter.increment()
            }
        )
        model.selectFolder(root)

        let readyDeadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < readyDeadline, model.isInitialLibraryLoading {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(model.isInitialLibraryLoading)

        let imageData = try XCTUnwrap(Data(base64Encoded: Self.onePixelPNG))
        for title in ["Burst one", "Burst two"] {
            model.draft = CaptureDraft(
                body: title,
                attachments: [.image(data: imageData, preferredExtension: "png")]
            )
            model.sendDraft(continueCapturing: true)
            let saveDeadline = ContinuousClock.now + .seconds(2)
            while ContinuousClock.now < saveDeadline, model.isSendingDraft {
                try await Task.sleep(for: .milliseconds(5))
            }
            XCTAssertFalse(model.isSendingDraft)
        }

        let refreshDeadline = ContinuousClock.now + .seconds(2)
        while ContinuousClock.now < refreshDeadline, refreshCounter.value == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        try await Task.sleep(for: .milliseconds(250))

        XCTAssertEqual(refreshCounter.value, 1)
        XCTAssertEqual(
            Set(model.libraryFiles.map(\.relativePath)),
            ["Burst one.md", "Burst two.md"]
        )
    }

    @MainActor
    func testTextCaptureSkipsRedundantLibraryRefresh() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let suiteName = "MudsnoteCompanionTests.capture-refresh-text.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let refreshCounter = LockedCounter()
        let model = AppModel(
            bootstrapImmediately: false,
            folderAccess: FolderAccessService(defaults: defaults),
            restoreDraftImmediately: false,
            defaults: defaults,
            libraryRefreshBarrier: {
                refreshCounter.increment()
            }
        )
        model.selectFolder(root)

        let readyDeadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < readyDeadline, model.isInitialLibraryLoading {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(model.isInitialLibraryLoading)

        model.draft.body = "Projection is complete"
        model.sendDraft(continueCapturing: false)
        let saveDeadline = ContinuousClock.now + .seconds(2)
        while ContinuousClock.now < saveDeadline, model.isSendingDraft {
            try await Task.sleep(for: .milliseconds(5))
        }
        try await Task.sleep(for: .milliseconds(300))

        XCTAssertFalse(model.isSendingDraft)
        XCTAssertEqual(refreshCounter.value, 0)
        XCTAssertTrue(
            model.libraryFiles.contains {
                $0.relativePath == "Projection is complete.md"
            }
        )
    }

    @MainActor
    func testTextCaptureSurvivesPendingMetadataPageAndKeepsRecentBounded() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let suiteName = "MudsnoteCompanionTests.capture-pagination.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let now = Date()
        for index in 0..<41 {
            let url = root.appendingPathComponent("Existing \(index).md")
            try "# Existing \(index)\n\nBody".write(
                to: url,
                atomically: true,
                encoding: .utf8
            )
            try FileManager.default.setAttributes(
                [.modificationDate: now.addingTimeInterval(TimeInterval(-index - 1))],
                ofItemAtPath: url.path
            )
        }
        let model = AppModel(
            bootstrapImmediately: false,
            folderAccess: FolderAccessService(defaults: defaults),
            restoreDraftImmediately: false,
            defaults: defaults
        )
        model.selectFolder(root)

        let readyDeadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < readyDeadline, model.isInitialLibraryLoading {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(model.isInitialLibraryLoading)
        XCTAssertTrue(model.hasMoreLibraryFiles)
        XCTAssertEqual(model.recentFiles.count, 24)

        model.draft.body = "Captured during pagination"
        model.sendDraft(continueCapturing: false)
        let saveDeadline = ContinuousClock.now + .seconds(2)
        while ContinuousClock.now < saveDeadline, model.isSendingDraft {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(
            model.libraryFiles.contains { $0.relativePath == "Captured during pagination.md" }
        )
        XCTAssertEqual(model.recentFiles.count, 24)
        XCTAssertEqual(model.recentFiles.first?.relativePath, "Captured during pagination.md")

        await model.loadNextLibraryPage()
        XCTAssertTrue(
            model.libraryFiles.contains { $0.relativePath == "Captured during pagination.md" }
        )
        XCTAssertEqual(model.recentFiles.count, 24)
    }

    @MainActor
    func testCaptureOpenedFromFolderSavesAndRefreshesInsideThatFolder() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("Projects", isDirectory: true),
            withIntermediateDirectories: true
        )
        let suiteName = "MudsnoteCompanionTests.capture-folder-scope.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let (refreshBarrier, releaseRefresh) = AsyncStream<Void>.makeStream()
        let model = AppModel(
            bootstrapImmediately: false,
            folderAccess: FolderAccessService(defaults: defaults),
            draftRecoveryStore: CaptureDraftRecoveryStore(
                directory: root.appendingPathComponent(".test-draft", isDirectory: true)
            ),
            restoreDraftImmediately: false,
            defaults: defaults,
            libraryRefreshBarrier: {
                for await _ in refreshBarrier { break }
            }
        )
        model.selectFolder(root)

        let readyDeadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < readyDeadline, model.allFolders.isEmpty {
            try await Task.sleep(for: .milliseconds(20))
        }

        model.showCapture(.text, inFolder: "Projects")
        model.draft.body = "Visible in current folder"
        model.sendDraft(continueCapturing: false)

        let expectedPath = "Projects/Visible in current folder.md"
        let savedDeadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < savedDeadline,
              !model.libraryFiles.contains(where: { $0.relativePath == expectedPath }) {
            try await Task.sleep(for: .milliseconds(20))
        }

        XCTAssertNil(model.captureSubmissionIssue)
        XCTAssertTrue(
            model.libraryFiles.contains { $0.relativePath == expectedPath },
            "The current list projection should update before the filesystem refresh completes"
        )
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: root.appendingPathComponent(expectedPath).path
            )
        )
        releaseRefresh.yield()
        releaseRefresh.finish()
    }

    func testCaptureCommandMetricsKeepLowSaveVisualInsideAccessibleHitTarget() {
        XCTAssertGreaterThan(CaptureCommandMetrics.saveVisualWidth, 36)
        XCTAssertLessThan(CaptureCommandMetrics.saveVisualHeight, 40)
        XCTAssertGreaterThanOrEqual(CaptureCommandMetrics.minimumHitHeight, 44)
    }

    func testCaptureCreatesIndependentNotesInsideSelectedFolderWithoutMutatingExistingNote() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let inboxFolder = root.appendingPathComponent("000-inbox", isDirectory: true)
        try FileManager.default.createDirectory(
            at: inboxFolder,
            withIntermediateDirectories: true
        )
        let existing = inboxFolder.appendingPathComponent("Existing.md")
        let existingMarkdown = "# Existing\n\nDo not append here.\n"
        try existingMarkdown.write(to: existing, atomically: true, encoding: .utf8)

        let store = MarkdownFileStore()
        await store.configure(root: root)
        let capturedAt = Date(timeIntervalSince1970: 1_754_640_000)
        let draft = CaptureDraft(
            body: "Independent capture",
            target: .folder("000-inbox"),
            createdAt: capturedAt
        )
        let first = try await store.preparePendingWrite(
            for: draft,
            root: root,
            now: capturedAt
        )
        let second = try await store.preparePendingWrite(
            for: draft,
            root: root,
            now: capturedAt
        )

        XCTAssertTrue(first.targetRelativePath.hasPrefix("000-inbox/"))
        XCTAssertTrue(first.targetRelativePath.hasSuffix(".md"))
        XCTAssertNotEqual(first.targetRelativePath, "000-inbox/Existing.md")
        XCTAssertNotEqual(first.targetRelativePath, second.targetRelativePath)
        XCTAssertEqual(first.targetRelativePath, "000-inbox/Independent capture.md")
        XCTAssertEqual(second.targetRelativePath, "000-inbox/Independent capture 2.md")

        let firstProjection = try await store.performPendingWrite(first)
        let secondProjection = try await store.performPendingWrite(second)

        XCTAssertEqual(firstProjection.relativePath, first.targetRelativePath)
        XCTAssertEqual(firstProjection.title, "Independent capture")
        XCTAssertEqual(firstProjection.modifiedAt, first.createdAt)
        XCTAssertEqual(firstProjection.createdAt, first.createdAt)
        XCTAssertEqual(firstProjection.preview, "")
        XCTAssertEqual(secondProjection.relativePath, second.targetRelativePath)

        XCTAssertEqual(
            try String(contentsOf: existing, encoding: .utf8),
            existingMarkdown
        )
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: root.appendingPathComponent(first.targetRelativePath).path
            )
        )
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: root.appendingPathComponent(second.targetRelativePath).path
            )
        )
        let createdMarkdown = try String(
            contentsOf: root.appendingPathComponent(first.targetRelativePath),
            encoding: .utf8
        )
        XCTAssertTrue(createdMarkdown.hasPrefix("---\ncaptured_at:"))
        XCTAssertTrue(createdMarkdown.hasSuffix("---\n# Independent capture\n"))
        XCTAssertEqual(
            createdMarkdown.components(separatedBy: "Independent capture").count - 1,
            1
        )
        XCTAssertFalse(createdMarkdown.contains("mudsnote-write:"))
    }

    func testAblationUTF8ByteBoundPreventsEmojiFilenameFailure() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let store = MarkdownFileStore()
        await store.configure(root: root)
        let title = String(repeating: "📝", count: 80)
        XCTAssertGreaterThan(
            "\(title).md".utf8.count,
            255,
            "The character-count control exceeds common File Provider byte limits"
        )

        let created = try await store.createCapturedMarkdown(
            from: CaptureDraft(body: "\(title)\nBody"),
            root: root
        )

        XCTAssertLessThanOrEqual(
            created.relativePath.utf8.count,
            184,
            "The Markdown extension must remain below common 255-byte File Provider limits"
        )
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: root.appendingPathComponent(created.relativePath).path
            )
        )
    }

    func testDistinctPendingCapturesWithSameTargetAndContentCreateDistinctNotes() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let store = MarkdownFileStore()
        await store.configure(root: root)
        let first = PendingWrite(
            id: UUID(),
            createdAt: .now,
            libraryID: LibraryIdentity.identifier(for: root),
            targetRelativePath: "Same.md",
            markdownBlock: "Identical content",
            attachments: []
        )
        var second = first
        second.id = UUID()

        let firstFile = try await store.performPendingWrite(first, root: root)
        let secondFile = try await store.performPendingWrite(second, root: root)

        XCTAssertNotEqual(firstFile.relativePath, secondFile.relativePath)
        XCTAssertEqual(
            try String(contentsOf: root.appendingPathComponent(firstFile.relativePath), encoding: .utf8),
            try String(contentsOf: root.appendingPathComponent(secondFile.relativePath), encoding: .utf8)
        )
    }

    func testAttachmentNamesAndBytesStayDistinctForSameTimestamp() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let store = MarkdownFileStore()
        await store.configure(root: root)
        let now = Date(timeIntervalSince1970: 1_754_640_000)
        let first = try await store.preparePendingWrite(
            for: CaptureDraft(
                body: "First",
                attachments: [.audio(data: Data([0x01]), preferredExtension: "m4a")]
            ),
            root: root,
            now: now
        )
        let second = try await store.preparePendingWrite(
            for: CaptureDraft(
                body: "Second",
                attachments: [.audio(data: Data([0x02]), preferredExtension: "m4a")]
            ),
            root: root,
            now: now
        )

        XCTAssertNotEqual(first.attachments.first?.relativePath, second.attachments.first?.relativePath)
        _ = try await store.performPendingWrite(first, root: root)
        _ = try await store.performPendingWrite(second, root: root)
        let firstPath = try XCTUnwrap(first.attachments.first?.relativePath)
        let secondPath = try XCTUnwrap(second.attachments.first?.relativePath)
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent(firstPath)), Data([0x01]))
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent(secondPath)), Data([0x02]))
    }

    func testLocalAudioSaveUsesReadableNamesAndNeverOverwrites() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("Meeting.m4a")
        try Data([0x00, 0x01, 0x02]).write(to: source)
        let destination = root.appendingPathComponent("Saved Audio", isDirectory: true)
        let service = LocalAudioSaveService()

        let first = try service.save(sourceURL: source, to: destination)
        let second = try service.save(sourceURL: source, to: destination)

        XCTAssertEqual(first.lastPathComponent, "Meeting.m4a")
        XCTAssertEqual(second.lastPathComponent, "Meeting 2.m4a")
        XCTAssertEqual(try Data(contentsOf: first), Data([0x00, 0x01, 0x02]))
        XCTAssertEqual(try Data(contentsOf: second), Data([0x00, 0x01, 0x02]))
    }

    func testAttachmentOnlyDraftCanSend() {
        let draft = CaptureDraft(
            body: "",
            attachments: [.image(data: Data([0x01, 0x02]), preferredExtension: "jpg")]
        )

        XCTAssertTrue(draft.canSend)
    }

    func testQuickCaptureDraftRecoversBodyTargetAndAttachmentsAcrossLaunches() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("CaptureDraft", isDirectory: true)
        let image = try CaptureAttachment.validatedImage(
            data: try XCTUnwrap(Data(base64Encoded: Self.onePixelPNG))
        )
        let video = try CaptureAttachment.validatedVideo(
            data: Data([0x04, 0x05, 0x06]),
            suggestedName: "Launch Clip.mp4"
        )
        let audio = try CaptureAttachment.validatedAudio(data: Data([0x01, 0x02, 0x03]))
        let file = try CaptureAttachment.validatedFile(
            data: Data("launch brief".utf8),
            suggestedName: "Launch Brief.pdf"
        )
        let date = Date(timeIntervalSince1970: 1_752_384_000)
        var draft = CaptureDraft(
            body: "Recovered thought",
            tags: "#launch",
            target: .folder("Projects"),
            attachments: [image, video, audio, file],
            createdAt: date
        )
        let store = CaptureDraftRecoveryStore(directory: directory)

        try await store.save(draft)
        XCTAssertEqual(
            try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup,
            true
        )
        let initialFiles = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        draft.body += " updated"
        try await store.save(draft)
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted(),
            initialFiles.sorted()
        )

        let relaunchedStore = CaptureDraftRecoveryStore(directory: directory)
        let recovered = try await relaunchedStore.load()
        XCTAssertEqual(recovered, draft)
        try await relaunchedStore.save(CaptureDraft())
        let cleared = try await relaunchedStore.load()
        XCTAssertNil(cleared)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }

    func testLegacyDailyRecoveryRedirectsToInboxWithoutCreatingDailyArtifacts() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("CaptureDraft", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let legacyMetadata = """
        {
          "version": 1,
          "body": "Legacy thought",
          "tags": "",
          "target": { "daily": { "_0": "2025-07-13T05:20:00Z" } },
          "createdAt": "2025-07-13T05:20:00Z",
          "attachments": []
        }
        """
        try Data(legacyMetadata.utf8).write(
            to: directory.appendingPathComponent("draft.json"),
            options: .atomic
        )

        let recovered = try await CaptureDraftRecoveryStore(directory: directory).load()

        XCTAssertEqual(recovered?.body, "Legacy thought")
        XCTAssertEqual(recovered?.target, .folder(nil))
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: root.appendingPathComponent("Daily", isDirectory: true).path
            )
        )
    }

    func testDamagedQuickCaptureRecoveryHasStableErrorAndCanBeCleared() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("CaptureDraft", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not-json".utf8).write(
            to: directory.appendingPathComponent("draft.json"),
            options: .atomic
        )
        let store = CaptureDraftRecoveryStore(directory: directory)

        do {
            _ = try await store.load()
            XCTFail("Damaged recovery should fail")
        } catch {
            XCTAssertEqual(error as? CaptureDraftRecoveryError, .damaged)
        }
        try await store.clear()
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }

    func testQuickCaptureRecoveryRestoresBodyAndHealthyAttachmentsWhenOneSidecarIsDamaged() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("CaptureDraft", isDirectory: true)
        let store = CaptureDraftRecoveryStore(directory: directory)
        try await store.save(CaptureDraft(
            body: "Keep this recovered text",
            attachments: [
                .audio(data: Data([0x01, 0x02]), preferredExtension: "m4a"),
                .file(data: Data("healthy".utf8), preferredExtension: "pdf", preferredBaseName: "Healthy"),
            ]
        ))
        let sidecars = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        ).filter { $0.lastPathComponent.hasPrefix("attachment-") }
        XCTAssertEqual(sidecars.count, 2)
        try Data().write(to: sidecars[0], options: .atomic)

        let loadedRecovery = try await store.loadRecovery()
        let recovery = try XCTUnwrap(loadedRecovery)

        XCTAssertEqual(recovery.draft.body, "Keep this recovered text")
        XCTAssertEqual(recovery.draft.attachments.count, 1)
        XCTAssertEqual(recovery.damagedAttachmentFilenames, [sidecars[0].lastPathComponent])
    }

    func testEmptyDraftCannotPreparePendingWrite() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let store = MarkdownFileStore()

        await XCTAssertThrowsErrorAsync(
            try await store.preparePendingWrite(for: CaptureDraft(), root: root)
        ) { error in
            XCTAssertEqual(error as? CaptureDraftError, .empty)
        }
    }

    func testPendingWriteRejectsDamagedPathsAndAttachmentData() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let store = MarkdownFileStore()
        await store.configure(root: root)

        let escapingTarget = PendingWrite(
            id: UUID(),
            createdAt: .now,
            targetRelativePath: "../outside.md",
            markdownBlock: "memo",
            attachments: []
        )
        await XCTAssertThrowsErrorAsync(try await store.performPendingWrite(escapingTarget)) { error in
            XCTAssertEqual(error as? PendingWriteValidationError, .invalidTargetPath)
        }

        let escapingAttachment = PendingWrite(
            id: UUID(),
            createdAt: .now,
            targetRelativePath: "Inbox.md",
            markdownBlock: "memo",
            attachments: [PendingAttachment(relativePath: "../outside.m4a", base64Data: "AQ==")]
        )
        await XCTAssertThrowsErrorAsync(try await store.performPendingWrite(escapingAttachment)) { error in
            XCTAssertEqual(error as? PendingWriteValidationError, .invalidAttachmentPath)
        }

        let damagedAttachment = PendingWrite(
            id: UUID(),
            createdAt: .now,
            targetRelativePath: "Inbox.md",
            markdownBlock: "memo",
            attachments: [PendingAttachment(relativePath: "Attachments/audio.m4a", base64Data: "invalid")]
        )
        await XCTAssertThrowsErrorAsync(try await store.performPendingWrite(damagedAttachment)) { error in
            XCTAssertEqual(error as? PendingWriteValidationError, .invalidAttachmentData)
        }
    }

    func testPendingWriteCannotReplayIntoAnotherLibrary() async throws {
        let firstRoot = try temporaryRoot()
        let secondRoot = try temporaryRoot()
        defer {
            try? FileManager.default.removeItem(at: firstRoot)
            try? FileManager.default.removeItem(at: secondRoot)
        }
        try FolderInitializer.initialize(firstRoot)
        try FolderInitializer.initialize(secondRoot)
        let pending = PendingWrite(
            id: UUID(),
            createdAt: .now,
            libraryID: LibraryIdentity.identifier(for: firstRoot),
            targetRelativePath: "Wrong Library.md",
            markdownBlock: "Must stay with its original library",
            attachments: []
        )
        let store = MarkdownFileStore()
        await store.configure(root: secondRoot)

        await XCTAssertThrowsErrorAsync(
            try await store.performPendingWrite(pending, root: secondRoot)
        ) { error in
            XCTAssertEqual(error as? PendingWriteValidationError, .libraryMismatch)
        }
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: secondRoot.appendingPathComponent("Wrong Library.md").path
            )
        )
    }

    func testFolderInitializationNeverReplacesAnExistingQueue() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let queueURL = root.appendingPathComponent(".mudsnote/queue.json")
        let sentinel = Data("[{\"owned\":\"elsewhere\"}]".utf8)
        try sentinel.write(to: queueURL, options: .atomic)

        try FolderInitializer.initialize(root)

        XCTAssertEqual(try Data(contentsOf: queueURL), sentinel)
    }

    func testImageAttachmentUsesDetectedContentTypeInsteadOfMisleadingSuffix() throws {
        let pngData = try XCTUnwrap(Data(base64Encoded: Self.onePixelPNG))
        let attachment = try CaptureAttachment.validatedImage(
            data: pngData,
            suggestedExtension: "jpg"
        )

        XCTAssertEqual(attachment.preferredExtension, "png")
    }

    func testImageAttachmentRejectsNonImageData() {
        XCTAssertThrowsError(
            try CaptureAttachment.validatedImage(data: Data("not-an-image".utf8))
        ) { error in
            XCTAssertEqual(error as? CaptureAttachmentError, .unsupportedImage)
        }
    }

    func testVideoAttachmentRejectsNonVideoSuffix() {
        XCTAssertThrowsError(
            try CaptureAttachment.validatedVideo(
                data: Data([0x01]),
                suggestedName: "Not a Movie.pdf"
            )
        ) { error in
            XCTAssertEqual(error as? CaptureAttachmentError, .unsupportedVideo)
        }
    }

    func testAttachmentPolicyBoundsCountAndCombinedDraftSize() throws {
        let tinyAudio = try CaptureAttachment.validatedAudio(data: Data([0x01]))
        let existing = Array(
            repeating: tinyAudio,
            count: CaptureAttachmentPolicy.maximumAttachmentCount
        )
        XCTAssertThrowsError(
            try CaptureAttachmentPolicy.validateAppending(tinyAudio, to: existing)
        ) { error in
            XCTAssertEqual(
                error as? CaptureAttachmentError,
                .tooMany(maximum: CaptureAttachmentPolicy.maximumAttachmentCount)
            )
        }

        let largeAudio = try CaptureAttachment.validatedAudio(
            data: Data(count: CaptureAttachmentPolicy.maximumAudioBytes)
        )
        let largeVideo = try CaptureAttachment.validatedVideo(
            data: Data(
                count: CaptureAttachmentPolicy.maximumDraftBytes
                    - CaptureAttachmentPolicy.maximumAudioBytes + 1
            ),
            suggestedName: "Large.mov"
        )
        XCTAssertThrowsError(
            try CaptureAttachmentPolicy.validateAppending(largeVideo, to: [largeAudio])
        ) { error in
            XCTAssertEqual(
                error as? CaptureAttachmentError,
                .draftTooLarge(maximumBytes: CaptureAttachmentPolicy.maximumDraftBytes)
            )
        }
    }

    func testPendingQueuePolicyRejectsUnboundedGrowth() {
        let pending = PendingWrite(
            id: UUID(),
            createdAt: .now,
            targetRelativePath: "Inbox.md",
            markdownBlock: "memo",
            attachments: [PendingAttachment(relativePath: "Attachments/test", base64Data: "12345")]
        )

        XCTAssertThrowsError(
            try PendingWriteQueuePolicy.validate(
                existing: [pending],
                appending: pending,
                maximumItems: 10,
                maximumEncodedBytes: 9
            )
        ) { error in
            XCTAssertEqual(error as? PendingWriteQueueError, .tooLarge)
        }
        XCTAssertThrowsError(
            try PendingWriteQueuePolicy.validate(
                existing: [pending],
                appending: pending,
                maximumItems: 1,
                maximumEncodedBytes: 100
            )
        ) { error in
            XCTAssertEqual(error as? PendingWriteQueueError, .tooManyItems(maximum: 1))
        }
    }

    func testDamagedPendingQueueIsPreservedWithoutBlockingNewCaptures() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let queueURL = root.appendingPathComponent(".mudsnote/queue.json")
        let damaged = Data("truncated pending queue".utf8)
        try damaged.write(to: queueURL, options: .atomic)
        let queue = PendingWriteQueue(root: root)
        let now = Date(timeIntervalSince1970: 1_752_384_000)

        let result = try await queue.load(now: now)
        let quarantineName: String
        switch result {
        case .quarantined(let filename):
            quarantineName = filename
        case .ready:
            XCTFail("Expected the damaged queue to be quarantined")
            return
        }
        XCTAssertEqual(
            try Data(contentsOf: root.appendingPathComponent(".mudsnote/\(quarantineName)")),
            damaged
        )
        let rebuiltItems = try JSONDecoder().decode(
            [PendingWrite].self,
            from: Data(contentsOf: queueURL)
        )
        XCTAssertEqual(rebuiltItems, [])

        let pending = PendingWrite(
            id: UUID(),
            createdAt: now,
            targetRelativePath: "Inbox.md",
            markdownBlock: "Recovered queue path\n",
            attachments: []
        )
        try await queue.enqueue(pending)
        let relaunched = PendingWriteQueue(root: root)
        let relaunchResult = try await relaunched.load()
        let pendingCount = await relaunched.pendingCount()
        XCTAssertEqual(relaunchResult, .ready)
        XCTAssertEqual(pendingCount, 1)
    }

    func testPendingQueueTransientReadFailureIsNotQuarantined() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let queueURL = root.appendingPathComponent(".mudsnote/queue.json", isDirectory: true)
        try FileManager.default.removeItem(at: queueURL)
        try FileManager.default.createDirectory(at: queueURL, withIntermediateDirectories: false)
        let sentinelURL = queueURL.appendingPathComponent("sentinel")
        try Data("keep me".utf8).write(to: sentinelURL)
        let queue = PendingWriteQueue(root: root)

        await XCTAssertThrowsErrorAsync(try await queue.load()) { _ in }
        XCTAssertTrue(FileManager.default.fileExists(atPath: queueURL.path))
        XCTAssertEqual(try Data(contentsOf: sentinelURL), Data("keep me".utf8))
        let mudsnoteFiles = try FileManager.default.contentsOfDirectory(
            atPath: root.appendingPathComponent(".mudsnote").path
        )
        XCTAssertFalse(mudsnoteFiles.contains { $0.hasPrefix("queue-damaged-") })
    }

    func testCorruptFolderBookmarkRequiresReselectionAndCanBeForgotten() throws {
        let suiteName = "MudsnoteCompanionTests.folder.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(Data("not-a-bookmark".utf8), forKey: FolderAccessService.DefaultsKey.bookmarkData)
        let service = FolderAccessService(defaults: defaults)

        XCTAssertThrowsError(try service.resolvePersistedFolder()) { error in
            XCTAssertEqual(error as? FolderAccessError, .bookmarkResolutionFailed)
        }
        XCTAssertNil(service.currentRoot)

        service.forgetPersistedFolder()
        XCTAssertNil(defaults.data(forKey: FolderAccessService.DefaultsKey.bookmarkData))
        XCTAssertNil(try service.resolvePersistedFolder())
    }

    func testFolderSelectionRejectsIndividualFile() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("note.md")
        try "# Note\n".write(to: file, atomically: true, encoding: .utf8)
        let suiteName = "MudsnoteCompanionTests.folder.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let service = FolderAccessService(defaults: defaults)

        XCTAssertThrowsError(try service.persistFolder(file)) { error in
            XCTAssertEqual(error as? FolderAccessError, .notDirectory)
        }
        XCTAssertNil(defaults.data(forKey: FolderAccessService.DefaultsKey.bookmarkData))
    }

    func testFolderBookmarkUsesCurrentMinimalFormatAndClearsItsVersion() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let suiteName = "MudsnoteCompanionTests.folder-format.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let service = FolderAccessService(defaults: defaults)

        try service.persistFolder(root)

        XCTAssertNotNil(defaults.data(forKey: FolderAccessService.DefaultsKey.bookmarkData))
        XCTAssertEqual(
            defaults.integer(forKey: FolderAccessService.DefaultsKey.bookmarkFormatVersion),
            1
        )
        service.forgetPersistedFolder()
        XCTAssertNil(defaults.object(forKey: FolderAccessService.DefaultsKey.bookmarkFormatVersion))
    }

    func testLegacyFolderBookmarkMigratesToCurrentFormat() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let suiteName = "MudsnoteCompanionTests.folder-migration.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(
            try root.bookmarkData(
                options: [],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            ),
            forKey: FolderAccessService.DefaultsKey.bookmarkData
        )
        let service = FolderAccessService(defaults: defaults)

        XCTAssertEqual(try service.resolvePersistedFolder(), root)
        XCTAssertEqual(
            defaults.integer(forKey: FolderAccessService.DefaultsKey.bookmarkFormatVersion),
            1
        )
        XCTAssertNotNil(defaults.data(forKey: FolderAccessService.DefaultsKey.bookmarkData))
    }

    func testSimplifiedChineseCatalogIsEmbeddedAndFormatsDynamicCopy() throws {
        let localizationPath = try XCTUnwrap(
            Bundle.main.path(forResource: "zh-Hans", ofType: "lproj")
        )
        let bundle = try XCTUnwrap(Bundle(path: localizationPath))

        XCTAssertEqual(
            bundle.localizedString(forKey: "Choose a Markdown Folder", value: nil, table: nil),
            "选择 Markdown 文件夹"
        )
        let format = bundle.localizedString(
            forKey: "attachment.maximum_count.format",
            value: nil,
            table: nil
        )
        XCTAssertEqual(String(format: format, locale: Locale(identifier: "zh-Hans"), 8), "每条记录最多添加 8 个附件。")
    }

    func testPendingQueueRoundTripsISO8601Dates() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent(".mudsnote"),
            withIntermediateDirectories: true
        )

        let pending = PendingWrite(
            id: UUID(uuidString: "B7586F89-FD45-4E9B-BF3F-2FEC138D9A28")!,
            createdAt: Date(timeIntervalSince1970: 1_717_747_920),
            targetRelativePath: "Inbox.md",
            markdownBlock: "\n## 2024-06-07 12:12\n\nRecover me\n\n",
            attachments: []
        )
        let firstQueue = PendingWriteQueue(root: root)
        try await firstQueue.load()
        try await firstQueue.enqueue(pending)

        let restoredQueue = PendingWriteQueue(root: root)
        try await restoredQueue.load()
        let restoredCount = await restoredQueue.pendingCount()
        XCTAssertEqual(restoredCount, 1)
    }

    func testPendingWriteIsIdempotentAcrossReplay() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)

        let pending = PendingWrite(
            id: UUID(uuidString: "1E989C6A-2AAE-47C5-A8E7-4C7D854CB2D8")!,
            createdAt: Date(timeIntervalSince1970: 1_717_747_920),
            targetRelativePath: "Inbox.md",
            markdownBlock: "\n## 2024-06-07 12:12\n\nWrite once\n\n",
            attachments: []
        )
        let store = MarkdownFileStore()
        await store.configure(root: root)

        try await store.performPendingWrite(pending)
        try await store.performPendingWrite(pending)

        let markdown = try String(contentsOf: root.appendingPathComponent("Inbox.md"), encoding: .utf8)
        XCTAssertEqual(markdown.components(separatedBy: "Write once").count - 1, 1)
        XCTAssertFalse(markdown.contains("mudsnote-write:"))
    }

    func testReplayPreservesIrrecoverableItemAndContinuesWithRemainingQueue() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let failed = PendingWrite(
            id: UUID(uuidString: "5D63BD41-8CB9-4607-A719-83A5EF1A37A7")!,
            createdAt: Date(timeIntervalSince1970: 1_754_640_000),
            targetRelativePath: "Projects/Conflicted.md",
            markdownBlock: "Preserve this capture",
            attachments: []
        )
        let healthy = PendingWrite(
            id: UUID(uuidString: "6489F8E9-2702-44CB-AF81-AEC7D549D2CD")!,
            createdAt: Date(timeIntervalSince1970: 1_754_640_001),
            targetRelativePath: "Projects/Healthy.md",
            markdownBlock: "Replay this capture",
            attachments: []
        )
        let queue = PendingWriteQueue(root: root)
        try await queue.load()
        try await queue.enqueue(failed)
        try await queue.enqueue(healthy)
        var replayedIDs: [UUID] = []

        let result = try await queue.replay { item in
            if item.id == failed.id {
                throw PendingWriteValidationError.invalidMarkdown
            }
            replayedIDs.append(item.id)
        }

        XCTAssertEqual(result.replayedCount, 1)
        XCTAssertEqual(replayedIDs, [healthy.id])
        XCTAssertEqual(result.preservedFailureFilenames.count, 1)
        let preservedURL = root
            .appendingPathComponent(".mudsnote", isDirectory: true)
            .appendingPathComponent(try XCTUnwrap(result.preservedFailureFilenames.first))
        let preserved = try JSONDecoder.pendingWrites.decode(
            [PendingWrite].self,
            from: Data(contentsOf: preservedURL)
        )
        XCTAssertEqual(preserved, [failed])
        let remainingCount = await queue.pendingCount()
        XCTAssertEqual(remainingCount, 0)
    }

    func testReplayKeepsTransientFailureInActiveQueue() async throws {
        enum TransientReplayError: Error {
            case unavailable
        }

        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let pending = PendingWrite(
            id: UUID(),
            createdAt: .now,
            targetRelativePath: "Projects/Retry.md",
            markdownBlock: "Retry later",
            attachments: []
        )
        let queue = PendingWriteQueue(root: root)
        try await queue.load()
        try await queue.enqueue(pending)

        await XCTAssertThrowsErrorAsync(
            try await queue.replay { _ in throw TransientReplayError.unavailable }
        ) { error in
            XCTAssertTrue(error is TransientReplayError)
        }

        let remainingCount = await queue.pendingCount()
        XCTAssertEqual(remainingCount, 1)
        let recoveryFiles = try FileManager.default.contentsOfDirectory(
            atPath: root.appendingPathComponent(".mudsnote", isDirectory: true).path
        )
        XCTAssertFalse(recoveryFiles.contains { $0.hasPrefix("queue-failed-") })
    }

    func testAblationBatchedReplayCollapsesQueuePersistenceToOneWrite() async throws {
        let legacyRoot = try temporaryRoot()
        let optimizedRoot = try temporaryRoot()
        defer {
            try? FileManager.default.removeItem(at: legacyRoot)
            try? FileManager.default.removeItem(at: optimizedRoot)
        }
        try FolderInitializer.initialize(legacyRoot)
        try FolderInitializer.initialize(optimizedRoot)
        let legacyCounter = LockedCounter()
        let optimizedCounter = LockedCounter()
        let legacyQueue = PendingWriteQueue(
            root: legacyRoot,
            replayPersistenceMode: .afterEachItem,
            persistenceObserver: { _ in legacyCounter.increment() }
        )
        let optimizedQueue = PendingWriteQueue(
            root: optimizedRoot,
            replayPersistenceMode: .afterBatch,
            persistenceObserver: { _ in optimizedCounter.increment() }
        )
        try await legacyQueue.load()
        try await optimizedQueue.load()

        let itemCount = 20
        for index in 0..<itemCount {
            let id = UUID()
            let item = PendingWrite(
                id: id,
                createdAt: Date(timeIntervalSince1970: TimeInterval(index)),
                targetRelativePath: "Ablation-\(index).md",
                markdownBlock: String(repeating: "x", count: 4_096),
                attachments: []
            )
            try await legacyQueue.enqueue(item)
            try await optimizedQueue.enqueue(item)
        }
        legacyCounter.reset()
        optimizedCounter.reset()

        _ = try await legacyQueue.replay { _ in }
        _ = try await optimizedQueue.replay { _ in }

        XCTAssertEqual(legacyCounter.value, itemCount)
        XCTAssertEqual(optimizedCounter.value, 1)
        let legacyRemainingCount = await legacyQueue.pendingCount()
        let optimizedRemainingCount = await optimizedQueue.pendingCount()
        XCTAssertEqual(legacyRemainingCount, 0)
        XCTAssertEqual(optimizedRemainingCount, 0)
    }

    func testBatchedReplayCommitsProgressBeforeReturningTransientFailure() async throws {
        enum TransientReplayError: Error {
            case unavailable
        }

        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let queue = PendingWriteQueue(root: root)
        try await queue.load()
        let completed = PendingWrite(
            id: UUID(),
            createdAt: .now,
            targetRelativePath: "Completed.md",
            markdownBlock: "Completed",
            attachments: []
        )
        let retry = PendingWrite(
            id: UUID(),
            createdAt: .now,
            targetRelativePath: "Retry.md",
            markdownBlock: "Retry",
            attachments: []
        )
        try await queue.enqueue(completed)
        try await queue.enqueue(retry)

        await XCTAssertThrowsErrorAsync(
            try await queue.replay { item in
                if item.id == retry.id {
                    throw TransientReplayError.unavailable
                }
            }
        ) { error in
            XCTAssertTrue(error is TransientReplayError)
        }

        let remaining = await queue.allItems()
        XCTAssertEqual(remaining.map(\.id), [retry.id])
        let restoredQueue = PendingWriteQueue(root: root)
        try await restoredQueue.load()
        let restored = await restoredQueue.allItems()
        XCTAssertEqual(restored.map(\.id), [retry.id])
    }

    func testBatchedReplayPreservesConcurrentlyEnqueuedItems() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let replayQueue = PendingWriteQueue(root: root)
        let externalQueue = PendingWriteQueue(root: root)
        try await replayQueue.load()
        try await externalQueue.load()
        let replayed = PendingWrite(
            id: UUID(),
            createdAt: .now,
            targetRelativePath: "Replayed.md",
            markdownBlock: "Replayed",
            attachments: []
        )
        let concurrentlyEnqueued = PendingWrite(
            id: UUID(),
            createdAt: .now,
            targetRelativePath: "New.md",
            markdownBlock: "New",
            attachments: []
        )
        try await replayQueue.enqueue(replayed)

        _ = try await replayQueue.replay { _ in
            try await externalQueue.enqueue(concurrentlyEnqueued)
        }

        let verificationQueue = PendingWriteQueue(root: root)
        try await verificationQueue.load()
        let remaining = await verificationQueue.allItems()
        XCTAssertEqual(remaining.map(\.id), [concurrentlyEnqueued.id])
    }

    func testConcurrentQueueInstancesMergeInsteadOfClobberingPendingWrites() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let firstQueue = PendingWriteQueue(root: root)
        let secondQueue = PendingWriteQueue(root: root)
        try await firstQueue.load()
        try await secondQueue.load()

        let first = PendingWrite(
            id: UUID(),
            createdAt: .now,
            targetRelativePath: "Inbox.md",
            markdownBlock: "First",
            attachments: []
        )
        let second = PendingWrite(
            id: UUID(),
            createdAt: .now,
            targetRelativePath: "Inbox.md",
            markdownBlock: "Second",
            attachments: []
        )
        try await firstQueue.enqueue(first)
        try await secondQueue.enqueue(second)

        let verificationQueue = PendingWriteQueue(root: root)
        try await verificationQueue.load()
        let pendingCount = await verificationQueue.pendingCount()
        XCTAssertEqual(pendingCount, 2)
    }

    func testIntentCaptureWriterUsesDurableQueueAndCleansUpAfterSuccess() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)

        try await IntentCaptureWriter.write(
            CaptureDraft(body: "Captured from Shortcuts", target: .folder(nil)),
            root: root
        )

        let createdNotes = try FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: nil
        ).filter {
            $0.pathExtension == "md"
        }
        XCTAssertEqual(createdNotes.count, 1)
        XCTAssertTrue(
            try String(contentsOf: createdNotes[0], encoding: .utf8)
                .contains("Captured from Shortcuts")
        )
        let queue = PendingWriteQueue(root: root)
        try await queue.load()
        let pendingCount = await queue.pendingCount()
        XCTAssertEqual(pendingCount, 0)
    }

    func testLibrarySnapshotUsesOneExactInventoryBeyondRecentLimit() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)

        let projects = root.appendingPathComponent("Projects", isDirectory: true)
        try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)
        for index in 0..<30 {
            try "# Note \(index)\n".write(
                to: projects.appendingPathComponent("note-\(index).md"),
                atomically: true,
                encoding: .utf8
            )
        }
        try Data([0x01]).write(
            to: root.appendingPathComponent("Attachments/image.png"),
            options: .atomic
        )
        try "# Conflict\n".write(
            to: projects.appendingPathComponent("note conflicted copy.md"),
            atomically: true,
            encoding: .utf8
        )

        let store = MarkdownFileStore()
        await store.configure(root: root)
        let snapshot = try await store.loadLibrarySnapshot()

        XCTAssertEqual(snapshot.summary.allNotesCount, 31)
        XCTAssertEqual(snapshot.summary.attachmentCount, 1)
        XCTAssertEqual(snapshot.attachments.count, 1)
        XCTAssertEqual(snapshot.attachments.first?.relativePath, "Attachments/image.png")
        XCTAssertEqual(snapshot.attachments.first?.kind, .image)
        XCTAssertEqual(snapshot.allFiles.count, 31)
        XCTAssertEqual(snapshot.recentFiles.count, 24)
        XCTAssertEqual(snapshot.conflictWarnings, ["Projects/note conflicted copy.md"])
    }

    func testAttachmentInventoryLinksFilesBackToOrdinaryNotes() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let attachments = root.appendingPathComponent("Attachments", isDirectory: true)
        try Data([0x01, 0x02]).write(to: attachments.appendingPathComponent("photo.png"))
        try Data([0x03, 0x04]).write(to: attachments.appendingPathComponent("voice.m4a"))
        try Data("document".utf8).write(to: attachments.appendingPathComponent("brief.txt"))
        try "# Project Brief\n\n![Photo](Attachments/photo.png)\n\n[Brief](Attachments/brief.txt)\n".write(
            to: root.appendingPathComponent("Project Brief.md"),
            atomically: true,
            encoding: .utf8
        )
        try "# Inbox\n\n## 2026-07-15 09:00\n\nVoice memo\n\n[Audio](Attachments/voice.m4a)\n".write(
            to: root.appendingPathComponent("Inbox.md"),
            atomically: true,
            encoding: .utf8
        )

        let store = MarkdownFileStore()
        await store.configure(root: root)
        var snapshot = try await store.loadLibrarySnapshot()

        let photo = try XCTUnwrap(snapshot.attachments.first {
            $0.relativePath == "Attachments/photo.png"
        })
        XCTAssertEqual(photo.kind, .image)
        XCTAssertEqual(photo.owners.map(\.title), ["Project Brief"])
        XCTAssertEqual(photo.owners.map(\.destination), [.file("Project Brief.md")])
        let thumbnailData = try await store.loadAttachmentThumbnailData(
            relativePath: photo.relativePath
        )
        XCTAssertEqual(thumbnailData, Data([0x01, 0x02]))

        let voice = try XCTUnwrap(snapshot.attachments.first {
            $0.relativePath == "Attachments/voice.m4a"
        })
        XCTAssertEqual(voice.kind, .audio)
        XCTAssertEqual(voice.owners.map(\.destination), [.file("Inbox.md")])

        try "# Inbox\n\n## 2026-07-15 09:00\n\nVoice memo without attachment\n".write(
            to: root.appendingPathComponent("Inbox.md"),
            atomically: true,
            encoding: .utf8
        )
        snapshot = try await store.loadInboxDeltaSnapshot()
        XCTAssertTrue(
            snapshot.attachments.first {
                $0.relativePath == "Attachments/voice.m4a"
            }?.owners.isEmpty == true
        )
    }

    func testLibrarySnapshotBuildsNestedFolderTreeAndKeepsEmptyFolders() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)

        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("Projects/Launch", isDirectory: true),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("Archive/Empty", isDirectory: true),
            withIntermediateDirectories: true
        )
        try "# Plan\n".write(
            to: root.appendingPathComponent("Projects/Plan.md"),
            atomically: true,
            encoding: .utf8
        )
        try "# Brief\n".write(
            to: root.appendingPathComponent("Projects/Launch/Brief.md"),
            atomically: true,
            encoding: .utf8
        )

        let store = MarkdownFileStore()
        await store.configure(root: root)
        let snapshot = try await store.loadLibrarySnapshot()

        XCTAssertEqual(snapshot.folders.map(\.name), ["Archive", "Projects"])
        let archive = try XCTUnwrap(snapshot.folders.first { $0.name == "Archive" })
        XCTAssertEqual(archive.totalNoteCount, 0)
        XCTAssertEqual(archive.children.map(\.name), ["Empty"])
        let projects = try XCTUnwrap(snapshot.folders.first { $0.name == "Projects" })
        XCTAssertEqual(projects.directNoteCount, 1)
        XCTAssertEqual(projects.totalNoteCount, 2)
        XCTAssertEqual(projects.children.map(\.relativePath), ["Projects/Launch"])
        XCTAssertFalse(snapshot.folders.contains { $0.name == "Attachments" })
        XCTAssertFalse(snapshot.folders.contains { $0.name == "Daily" })
    }

    func testFolderTreeRejectsHiddenAndSystemPathsAndBuildsMissingAncestors() {
        let files = [
            RecentMarkdownFile(
                id: "Work/Deep/Note.md",
                relativePath: "Work/Deep/Note.md",
                title: "Note",
                modifiedAt: .distantPast
            ),
            RecentMarkdownFile(
                id: ".private/Secret.md",
                relativePath: ".private/Secret.md",
                title: "Secret",
                modifiedAt: .distantPast
            ),
        ]

        let folders = LibraryFolderNode.makeTree(
            directoryPaths: ["Attachments/2026", "Daily/2026", ".mudsnote/cache"],
            files: files
        )

        XCTAssertEqual(folders.map(\.relativePath), ["Daily", "Work"])
        XCTAssertEqual(folders.first?.children.map(\.relativePath), ["Daily/2026"])
        XCTAssertEqual(folders.last?.children.map(\.relativePath), ["Work/Deep"])
        XCTAssertEqual(folders.last?.totalNoteCount, 1)
    }

    func testInboxNamedFoldersRemainOrdinaryFolders() {
        let names = ["Inbox", "000-inbox", "000 Inbox", "收件箱", "Inbox Archive"]
        let folders = LibraryFolderNode.makeTree(directoryPaths: names, files: [])

        XCTAssertEqual(Set(folders.map(\.relativePath)), Set(names))
    }

    func testMarkdownTrashRestoreAvoidsCollisionAndRefreshesInventory() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let projects = root.appendingPathComponent("Projects", isDirectory: true)
        try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)
        let original = projects.appendingPathComponent("Plan.md")
        try "# Original plan\n".write(to: original, atomically: true, encoding: .utf8)

        let store = MarkdownFileStore()
        await store.configure(root: root)
        try await store.trashMarkdownDocument(
            relativePath: "Projects/Plan.md",
            now: Date(timeIntervalSince1970: 1_700_000_000)
        )

        XCTAssertFalse(FileManager.default.fileExists(atPath: original.path))
        var snapshot = try await store.loadLibrarySnapshot()
        XCTAssertEqual(snapshot.trashedFiles.count, 1)
        XCTAssertEqual(snapshot.summary.recentlyDeletedCount, 1)
        let trashed = try XCTUnwrap(snapshot.trashedFiles.first)
        XCTAssertEqual(trashed.originalRelativePath, "Projects/Plan.md")

        try "# Replacement plan\n".write(to: original, atomically: true, encoding: .utf8)
        let restored = try await store.restoreTrashedMarkdownDocument(id: trashed.id)

        XCTAssertEqual(restored.relativePath, "Projects/Plan 2.md")
        XCTAssertEqual(
            try String(contentsOf: projects.appendingPathComponent("Plan 2.md"), encoding: .utf8),
            "# Original plan\n"
        )
        XCTAssertEqual(try String(contentsOf: original, encoding: .utf8), "# Replacement plan\n")
        snapshot = try await store.loadLibrarySnapshot()
        XCTAssertTrue(snapshot.trashedFiles.isEmpty)
        XCTAssertEqual(snapshot.summary.recentlyDeletedCount, 0)
    }

    func testMarkdownTrashPreservesExistingDailyFolderContentAsOrdinaryNotes() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let note = root.appendingPathComponent("Disposable.md")
        try "# Disposable\n".write(to: note, atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("Daily", isDirectory: true),
            withIntermediateDirectories: true
        )
        let daily = root.appendingPathComponent("Daily/2026-07-30.md")
        let dailyMarkdown = "# 2026-07-30\n\nReal user content.\n"
        try dailyMarkdown.write(to: daily, atomically: true, encoding: .utf8)

        let store = MarkdownFileStore()
        await store.configure(root: root)
        try await store.trashMarkdownDocument(relativePath: "Disposable.md")
        let trashSnapshot = try await store.loadLibrarySnapshot()
        let trashed = try XCTUnwrap(trashSnapshot.trashedFiles.first)
        try await store.permanentlyDeleteTrashedMarkdownDocument(id: trashed.id)

        let snapshot = try await store.loadLibrarySnapshot()
        XCTAssertTrue(snapshot.trashedFiles.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: note.path))
        let inbox = root.appendingPathComponent("Inbox.md")
        try "# Ordinary inbox-named note\n".write(
            to: inbox,
            atomically: true,
            encoding: .utf8
        )
        let trashedInbox = try await store.trashMarkdownDocument(relativePath: "Inbox.md")
        XCTAssertEqual(trashedInbox.originalRelativePath, "Inbox.md")
        XCTAssertFalse(FileManager.default.fileExists(atPath: inbox.path))
        let trashedDaily = try await store.trashMarkdownDocument(
            relativePath: "Daily/2026-07-30.md"
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: daily.path))
        let restoredDaily = try await store.restoreTrashedMarkdownDocument(id: trashedDaily.id)
        XCTAssertEqual(restoredDaily.relativePath, "Daily/2026-07-30.md")
        XCTAssertEqual(try String(contentsOf: daily, encoding: .utf8), dailyMarkdown)
    }

    func testFolderInitializationDoesNotCreateAnyRequiredNoteFolder() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        try FolderInitializer.initialize(root)

        let dailyDirectory = root.appendingPathComponent("Daily", isDirectory: true)
        let inboxDirectory = root.appendingPathComponent("Inbox", isDirectory: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dailyDirectory.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: inboxDirectory.path))
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: root.appendingPathComponent("Inbox.md").path
            )
        )
    }

    func testInboxNamedFoldersDeleteNormallyAndDoNotReappear() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("Inbox", isDirectory: true),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("000-inbox", isDirectory: true),
            withIntermediateDirectories: true
        )
        try "# Numbered inbox\n".write(
            to: root.appendingPathComponent("000-inbox/Note.md"),
            atomically: true,
            encoding: .utf8
        )
        let store = MarkdownFileStore()
        await store.configure(root: root)
        let snapshot = try await store.loadLibrarySnapshot()
        XCTAssertEqual(
            Set(snapshot.folders.map(\.relativePath)),
            ["000-inbox", "Inbox"]
        )

        try await store.trashFolder(relativePath: "000-inbox")
        try await store.trashFolder(relativePath: "Inbox")
        try FolderInitializer.initialize(root)

        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: root.appendingPathComponent("000-inbox").path
            )
        )
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: root.appendingPathComponent("Inbox").path
            )
        )
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: root.appendingPathComponent("Inbox.md").path
            )
        )
    }

    func testCardPreviewPreservesParagraphLineBreaks() {
        let metadata = MarkdownListMetadata.extract(
            from: "# Title\n\nFirst paragraph\nSecond paragraph\nThird paragraph",
            fallbackTitle: "Fallback"
        )

        XCTAssertEqual(
            metadata.preview,
            "First paragraph\nSecond paragraph\nThird paragraph"
        )
    }

    func testBatchRecentlyDeletedLifecyclePrevalidatesRestoresPinsAndDeletes() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        for folder in ["A", "B"] {
            try FileManager.default.createDirectory(
                at: root.appendingPathComponent(folder, isDirectory: true),
                withIntermediateDirectories: true
            )
            try "# \(folder)\n".write(
                to: root.appendingPathComponent("\(folder)/Same.md"),
                atomically: true,
                encoding: .utf8
            )
        }

        let store = MarkdownFileStore()
        await store.configure(root: root)
        try await store.setPinned(true, relativePaths: ["A/Same.md", "B/Same.md"])
        let trashed = try await store.trashMarkdownDocuments(
            relativePaths: ["A/Same.md", "B/Same.md"]
        )
        let missingID = UUID().uuidString.lowercased()

        await XCTAssertThrowsErrorAsync(
            try await store.restoreTrashedMarkdownDocuments(
                ids: [trashed[0].id, missingID]
            )
        ) { error in
            XCTAssertEqual(error as? MarkdownLifecycleError, .noteNotFound)
        }
        var snapshot = try await store.loadLibrarySnapshot()
        XCTAssertEqual(snapshot.trashedFiles.count, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("A/Same.md").path))

        try "# Replacement\n".write(
            to: root.appendingPathComponent("A/Same.md"),
            atomically: true,
            encoding: .utf8
        )
        let restored = try await store.restoreTrashedMarkdownDocuments(ids: trashed.map(\.id))
        XCTAssertEqual(Set(restored.map(\.relativePath)), ["A/Same 2.md", "B/Same.md"])
        snapshot = try await store.loadLibrarySnapshot()
        XCTAssertTrue(snapshot.trashedFiles.isEmpty)
        XCTAssertTrue(snapshot.allFiles.first { $0.relativePath == "A/Same 2.md" }?.isPinned == true)
        XCTAssertTrue(snapshot.allFiles.first { $0.relativePath == "B/Same.md" }?.isPinned == true)

        let retrash = try await store.trashMarkdownDocuments(
            relativePaths: restored.map(\.relativePath)
        )
        await XCTAssertThrowsErrorAsync(
            try await store.permanentlyDeleteTrashedMarkdownDocuments(
                ids: [retrash[0].id, missingID]
            )
        ) { error in
            XCTAssertEqual(error as? MarkdownLifecycleError, .noteNotFound)
        }
        snapshot = try await store.loadLibrarySnapshot()
        XCTAssertEqual(snapshot.trashedFiles.count, 2)

        try await store.permanentlyDeleteTrashedMarkdownDocuments(ids: retrash.map(\.id))
        snapshot = try await store.loadLibrarySnapshot()
        XCTAssertTrue(snapshot.trashedFiles.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("A/Same 2.md").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("B/Same.md").path))
    }

    func testInterruptedBatchPermanentDeleteStagingRecoversOnRefresh() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        try "# Recover me\n".write(
            to: root.appendingPathComponent("Recover.md"),
            atomically: true,
            encoding: .utf8
        )
        let store = MarkdownFileStore()
        await store.configure(root: root)
        let trashed = try await store.trashMarkdownDocument(relativePath: "Recover.md")
        let trashRoot = root.appendingPathComponent(".mudsnote/Trash", isDirectory: true)
        let staging = trashRoot.appendingPathComponent(".delete-interrupted", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
        for suffix in ["md", "json"] {
            let name = "\(trashed.id.lowercased()).\(suffix)"
            try FileManager.default.moveItem(
                at: trashRoot.appendingPathComponent(name),
                to: staging.appendingPathComponent(name)
            )
        }

        let snapshot = try await store.loadLibrarySnapshot()
        XCTAssertEqual(snapshot.trashedFiles.map(\.id), [trashed.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: staging.path))
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: trashRoot.appendingPathComponent("\(trashed.id.lowercased()).md").path
        ))
    }

    func testInterruptedPermanentDeleteDoesNotOverwriteDifferentDestination() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        try "# Recover me\n".write(
            to: root.appendingPathComponent("Recover.md"),
            atomically: true,
            encoding: .utf8
        )
        let store = MarkdownFileStore()
        await store.configure(root: root)
        let trashed = try await store.trashMarkdownDocument(relativePath: "Recover.md")
        let trashRoot = root.appendingPathComponent(".mudsnote/Trash", isDirectory: true)
        let staging = trashRoot.appendingPathComponent(".delete-interrupted", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
        let name = "\(trashed.id.lowercased()).md"
        let destination = trashRoot.appendingPathComponent(name)
        let staged = staging.appendingPathComponent(name)
        try FileManager.default.moveItem(at: destination, to: staged)
        let conflictingData = Data("# Different destination\n".utf8)
        try conflictingData.write(to: destination)
        let stagedData = try Data(contentsOf: staged)

        await XCTAssertThrowsErrorAsync(try await store.loadLibrarySnapshot()) { error in
            XCTAssertEqual(error as? MarkdownLifecycleError, .invalidTrashMetadata)
        }
        XCTAssertEqual(try Data(contentsOf: destination), conflictingData)
        XCTAssertEqual(try Data(contentsOf: staged), stagedData)
        XCTAssertTrue(FileManager.default.fileExists(atPath: staging.path))
    }

    func testFolderCreateRenameAndMoveNoteAvoidCollisions() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let store = MarkdownFileStore()
        await store.configure(root: root)

        let projects = try await store.createFolder(named: "Projects")
        let duplicate = try await store.createFolder(named: "Projects")
        let nested = try await store.createFolder(
            named: "Launch",
            parentRelativePath: projects.relativePath
        )
        XCTAssertEqual(projects.relativePath, "Projects")
        XCTAssertEqual(duplicate.relativePath, "Projects 2")
        XCTAssertEqual(nested.relativePath, "Projects/Launch")

        let rootNote = root.appendingPathComponent("Plan.md")
        let existing = root.appendingPathComponent("Projects/Launch/Plan.md")
        try "# Root plan\n".write(to: rootNote, atomically: true, encoding: .utf8)
        try "# Existing plan\n".write(to: existing, atomically: true, encoding: .utf8)
        let moved = try await store.moveMarkdownDocument(
            relativePath: "Plan.md",
            toFolder: nested.relativePath
        )
        XCTAssertEqual(moved.relativePath, "Projects/Launch/Plan 2.md")

        let trashed = try await store.trashMarkdownDocument(
            relativePath: "Projects/Launch/Plan 2.md"
        )
        let renamed = try await store.renameFolder(
            relativePath: "Projects",
            to: "Active"
        )
        XCTAssertEqual(renamed, "Active")
        let restored = try await store.restoreTrashedMarkdownDocument(id: trashed.id)
        XCTAssertEqual(restored.relativePath, "Active/Launch/Plan 2.md")
    }

    func testFolderDeleteMovesMarkdownToTrashAndPreservesUnsupportedFiles() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let store = MarkdownFileStore()
        await store.configure(root: root)

        let archive = root.appendingPathComponent("Archive/Sub", isDirectory: true)
        try FileManager.default.createDirectory(at: archive, withIntermediateDirectories: true)
        try "# One\n".write(
            to: root.appendingPathComponent("Archive/One.md"),
            atomically: true,
            encoding: .utf8
        )
        try "# Two\n".write(
            to: archive.appendingPathComponent("Two.md"),
            atomically: true,
            encoding: .utf8
        )
        try await store.trashFolder(relativePath: "Archive")

        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Archive").path))
        var snapshot = try await store.loadLibrarySnapshot()
        XCTAssertEqual(snapshot.trashedFiles.count, 2)
        let nested = try XCTUnwrap(snapshot.trashedFiles.first { $0.originalRelativePath.hasSuffix("Sub/Two.md") })
        _ = try await store.restoreTrashedMarkdownDocument(id: nested.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("Archive/Sub/Two.md").path))

        let protected = root.appendingPathComponent("Protected", isDirectory: true)
        try FileManager.default.createDirectory(at: protected, withIntermediateDirectories: true)
        try "# Keep\n".write(
            to: protected.appendingPathComponent("Keep.md"),
            atomically: true,
            encoding: .utf8
        )
        try Data([0x01]).write(to: protected.appendingPathComponent("keep.bin"))
        await XCTAssertThrowsErrorAsync(
            try await store.trashFolder(relativePath: "Protected")
        ) { error in
            XCTAssertEqual(error as? MarkdownLifecycleError, .folderContainsUnsupportedItems)
        }
        snapshot = try await store.loadLibrarySnapshot()
        XCTAssertTrue(snapshot.allFiles.contains { $0.relativePath == "Protected/Keep.md" })
        XCTAssertTrue(FileManager.default.fileExists(atPath: protected.appendingPathComponent("keep.bin").path))
    }

    func testFolderMoveRewritesPinnedAndRecentlyDeletedPaths() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("Archive/Sub", isDirectory: true),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("Projects", isDirectory: true),
            withIntermediateDirectories: true
        )
        try "# Active\n".write(
            to: root.appendingPathComponent("Archive/Sub/Active.md"),
            atomically: true,
            encoding: .utf8
        )
        try "# Deleted\n".write(
            to: root.appendingPathComponent("Archive/Sub/Deleted.md"),
            atomically: true,
            encoding: .utf8
        )

        let store = MarkdownFileStore()
        await store.configure(root: root)
        try await store.setPinned(true, relativePath: "Archive/Sub/Active.md")
        let trashed = try await store.trashMarkdownDocument(
            relativePath: "Archive/Sub/Deleted.md"
        )

        let moved = try await store.moveFolder(
            relativePath: "Archive",
            toParent: "Projects"
        )
        XCTAssertEqual(moved, "Projects/Archive")
        var snapshot = try await store.loadLibrarySnapshot()
        XCTAssertTrue(
            snapshot.allFiles.first { $0.relativePath == "Projects/Archive/Sub/Active.md" }?.isPinned == true
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Archive").path))

        let restored = try await store.restoreTrashedMarkdownDocument(id: trashed.id)
        XCTAssertEqual(restored.relativePath, "Projects/Archive/Sub/Deleted.md")
        snapshot = try await store.loadLibrarySnapshot()
        XCTAssertTrue(snapshot.allFiles.contains { $0.relativePath == restored.relativePath })

        await XCTAssertThrowsErrorAsync(
            try await store.moveFolder(
                relativePath: "Projects",
                toParent: "Projects/Archive/Sub"
            )
        ) { error in
            XCTAssertEqual(error as? MarkdownLifecycleError, .invalidFolder)
        }
    }

    func testFolderOperationsRejectReservedPathsAndInvalidNames() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let store = MarkdownFileStore()
        await store.configure(root: root)

        await XCTAssertThrowsErrorAsync(
            try await store.createFolder(named: "../Escape")
        ) { error in
            XCTAssertEqual(error as? MarkdownLifecycleError, .invalidFolderName)
        }
        await XCTAssertThrowsErrorAsync(
            try await store.createFolder(named: "Nested", parentRelativePath: "Attachments")
        ) { error in
            XCTAssertEqual(error as? MarkdownLifecycleError, .invalidFolder)
        }
        _ = try await store.createFolder(named: "Daily")
        try "# Existing content\n".write(
            to: root.appendingPathComponent("Daily/Existing.md"),
            atomically: true,
            encoding: .utf8
        )
        _ = try await store.renameFolder(relativePath: "Daily", to: "Renamed")
        XCTAssertEqual(
            try String(contentsOf: root.appendingPathComponent("Renamed/Existing.md"), encoding: .utf8),
            "# Existing content\n"
        )
    }

    func testPinnedNoteSurvivesMoveFolderRenameTrashAndRestore() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let old = root.appendingPathComponent("Old.md")
        let newer = root.appendingPathComponent("Newer.md")
        try "# Old pinned\n".write(to: old, atomically: true, encoding: .utf8)
        try "# Newer\n".write(to: newer, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 1_600_000_000)],
            ofItemAtPath: old.path
        )

        let store = MarkdownFileStore()
        await store.configure(root: root)
        try await store.setPinned(true, relativePath: "Old.md")
        var snapshot = try await store.loadLibrarySnapshot()
        XCTAssertEqual(snapshot.allFiles.first?.relativePath, "Old.md")
        XCTAssertTrue(snapshot.allFiles.first?.isPinned == true)

        let folder = try await store.createFolder(named: "Archive")
        let moved = try await store.moveMarkdownDocument(
            relativePath: "Old.md",
            toFolder: folder.relativePath
        )
        snapshot = try await store.loadLibrarySnapshot()
        XCTAssertTrue(snapshot.allFiles.first { $0.relativePath == moved.relativePath }?.isPinned == true)

        let renamed = try await store.renameFolder(relativePath: "Archive", to: "Filed")
        let renamedPath = "\(renamed)/Old.md"
        snapshot = try await store.loadLibrarySnapshot()
        XCTAssertTrue(snapshot.allFiles.first { $0.relativePath == renamedPath }?.isPinned == true)

        let trashed = try await store.trashMarkdownDocument(relativePath: renamedPath)
        snapshot = try await store.loadLibrarySnapshot()
        XCTAssertFalse(snapshot.allFiles.contains { $0.isPinned })
        let restored = try await store.restoreTrashedMarkdownDocument(id: trashed.id)
        snapshot = try await store.loadLibrarySnapshot()
        XCTAssertEqual(restored.relativePath, renamedPath)
        XCTAssertTrue(snapshot.allFiles.first { $0.relativePath == renamedPath }?.isPinned == true)

        try await store.setPinned(false, relativePath: renamedPath)
        snapshot = try await store.loadLibrarySnapshot()
        XCTAssertFalse(snapshot.allFiles.first { $0.relativePath == renamedPath }?.isPinned == true)
        XCTAssertEqual(
            try String(contentsOf: root.appendingPathComponent(renamedPath), encoding: .utf8),
            "# Old pinned\n"
        )
    }

    func testRenameNoteAvoidsCollisionsPreservesContentAndPinState() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("Projects", isDirectory: true),
            withIntermediateDirectories: true
        )
        let markdown = "# Plan\n\nPortable body\n"
        try markdown.write(
            to: root.appendingPathComponent("Projects/Plan.md"),
            atomically: true,
            encoding: .utf8
        )
        try "# Existing\n".write(
            to: root.appendingPathComponent("Projects/Roadmap.md"),
            atomically: true,
            encoding: .utf8
        )

        let store = MarkdownFileStore()
        await store.configure(root: root)
        try await store.setPinned(true, relativePath: "Projects/Plan.md")
        let renamed = try await store.renameMarkdownDocument(
            relativePath: "Projects/Plan.md",
            to: "Roadmap"
        )

        XCTAssertEqual(renamed.relativePath, "Projects/Roadmap 2.md")
        XCTAssertEqual(
            try String(
                contentsOf: root.appendingPathComponent(renamed.relativePath),
                encoding: .utf8
            ),
            markdown
        )
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: root.appendingPathComponent("Projects/Plan.md").path
        ))
        var snapshot = try await store.loadLibrarySnapshot()
        XCTAssertTrue(snapshot.allFiles.first {
            $0.relativePath == renamed.relativePath
        }?.isPinned == true)

        let final = try await store.renameMarkdownDocument(
            relativePath: renamed.relativePath,
            to: "Final.md"
        )
        XCTAssertEqual(final.relativePath, "Projects/Final.md")
        snapshot = try await store.loadLibrarySnapshot()
        XCTAssertTrue(snapshot.allFiles.first {
            $0.relativePath == final.relativePath
        }?.isPinned == true)

        await XCTAssertThrowsErrorAsync(
            try await store.renameMarkdownDocument(
                relativePath: final.relativePath,
                to: "../Escape"
            )
        ) { error in
            XCTAssertEqual(error as? MarkdownLifecycleError, .invalidNoteName)
        }
        try "# Ordinary inbox name\n".write(
            to: root.appendingPathComponent("Inbox.md"),
            atomically: true,
            encoding: .utf8
        )
        let renamedInbox = try await store.renameMarkdownDocument(
            relativePath: "Inbox.md",
            to: "Renamed"
        )
        XCTAssertEqual(renamedInbox.relativePath, "Renamed.md")
    }

    func testDuplicateNotePreservesMarkdownWithoutCopyingPinState() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("Projects", isDirectory: true),
            withIntermediateDirectories: true
        )
        let markdown = "# Plan\n\n[Brief](Attachments/shared.txt)\n"
        try markdown.write(
            to: root.appendingPathComponent("Projects/Plan.md"),
            atomically: true,
            encoding: .utf8
        )
        try Data("shared".utf8).write(to: root.appendingPathComponent("Attachments/shared.txt"))

        let store = MarkdownFileStore()
        await store.configure(root: root)
        try await store.setPinned(true, relativePath: "Projects/Plan.md")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let first = try await store.duplicateMarkdownDocument(
            relativePath: "Projects/Plan.md",
            now: now
        )
        let second = try await store.duplicateMarkdownDocument(
            relativePath: "Projects/Plan.md",
            now: now.addingTimeInterval(1)
        )

        XCTAssertEqual(first.relativePath, "Projects/Plan Copy.md")
        XCTAssertEqual(second.relativePath, "Projects/Plan Copy 2.md")
        XCTAssertEqual(
            try String(contentsOf: root.appendingPathComponent(first.relativePath), encoding: .utf8),
            markdown
        )
        let snapshot = try await store.loadLibrarySnapshot()
        XCTAssertTrue(snapshot.allFiles.first { $0.relativePath == "Projects/Plan.md" }?.isPinned == true)
        XCTAssertFalse(snapshot.allFiles.first { $0.relativePath == first.relativePath }?.isPinned == true)
        XCTAssertFalse(snapshot.allFiles.first { $0.relativePath == second.relativePath }?.isPinned == true)
        XCTAssertEqual(
            try Data(contentsOf: root.appendingPathComponent("Attachments/shared.txt")),
            Data("shared".utf8)
        )
    }

    func testConflictCopyRecoveryAvoidsOverwriteAndPreservesPinAndContent() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("Projects", isDirectory: true),
            withIntermediateDirectories: true
        )
        try "# Original\n".write(
            to: root.appendingPathComponent("Projects/Plan.md"),
            atomically: true,
            encoding: .utf8
        )
        let conflictMarkdown = "# Conflict version\n\nKeep every edit.\n"
        try conflictMarkdown.write(
            to: root.appendingPathComponent("Projects/Plan conflicted copy.md"),
            atomically: true,
            encoding: .utf8
        )
        try "# Ordinary note\n".write(
            to: root.appendingPathComponent("Projects/Conflict Resolution.md"),
            atomically: true,
            encoding: .utf8
        )
        try Data("not markdown".utf8).write(
            to: root.appendingPathComponent("Projects/file conflicted copy.txt")
        )

        let store = MarkdownFileStore()
        await store.configure(root: root)
        try await store.setPinned(true, relativePath: "Projects/Plan conflicted copy.md")
        var snapshot = try await store.loadLibrarySnapshot()
        XCTAssertEqual(snapshot.conflictWarnings, ["Projects/Plan conflicted copy.md"])

        let recovered = try await store.keepConflictCopy(
            relativePath: "Projects/Plan conflicted copy.md"
        )

        XCTAssertEqual(recovered.relativePath, "Projects/Plan 2.md")
        XCTAssertEqual(
            try String(contentsOf: root.appendingPathComponent(recovered.relativePath), encoding: .utf8),
            conflictMarkdown
        )
        XCTAssertEqual(
            try String(contentsOf: root.appendingPathComponent("Projects/Plan.md"), encoding: .utf8),
            "# Original\n"
        )
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: root.appendingPathComponent("Projects/Plan conflicted copy.md").path
            )
        )
        snapshot = try await store.loadLibrarySnapshot()
        XCTAssertTrue(snapshot.conflictWarnings.isEmpty)
        XCTAssertTrue(snapshot.allFiles.first { $0.relativePath == recovered.relativePath }?.isPinned == true)
    }

    func testBatchNoteLifecycleMovesPinsAndRejectsProtectedSelectionAtomically() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        for folder in ["A", "B", "Archive"] {
            try FileManager.default.createDirectory(
                at: root.appendingPathComponent(folder, isDirectory: true),
                withIntermediateDirectories: true
            )
        }
        try "# First\n".write(
            to: root.appendingPathComponent("A/Same.md"),
            atomically: true,
            encoding: .utf8
        )
        try "# Second\n".write(
            to: root.appendingPathComponent("B/Same.md"),
            atomically: true,
            encoding: .utf8
        )
        let store = MarkdownFileStore()
        await store.configure(root: root)
        let originalPaths = ["A/Same.md", "B/Same.md"]
        try await store.setPinned(true, relativePaths: originalPaths)
        let moved = try await store.moveMarkdownDocuments(
            relativePaths: originalPaths,
            toFolder: "Archive"
        )
        let movedPaths = moved.map(\.relativePath)
        XCTAssertEqual(Set(movedPaths), Set(["Archive/Same.md", "Archive/Same 2.md"]))

        var snapshot = try await store.loadLibrarySnapshot()
        XCTAssertTrue(
            snapshot.allFiles.filter { movedPaths.contains($0.relativePath) }
                .allSatisfy(\.isPinned)
        )
        await XCTAssertThrowsErrorAsync(
            try await store.trashMarkdownDocuments(
                relativePaths: [movedPaths[0], "Inbox.md"]
            )
        ) { error in
            XCTAssertEqual(error as? MarkdownLifecycleError, .protectedNote)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(movedPaths[0]).path))
        snapshot = try await store.loadLibrarySnapshot()
        XCTAssertTrue(snapshot.trashedFiles.isEmpty)

        try await store.setPinned(false, relativePaths: movedPaths)
        let trashed = try await store.trashMarkdownDocuments(relativePaths: movedPaths)
        XCTAssertEqual(trashed.count, 2)
        snapshot = try await store.loadLibrarySnapshot()
        XCTAssertEqual(snapshot.trashedFiles.count, 2)
        XCTAssertFalse(snapshot.allFiles.contains { movedPaths.contains($0.relativePath) })
    }

    func testDamagedPinMetadataDoesNotBlockLibrary() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("Projects", isDirectory: true),
            withIntermediateDirectories: true
        )
        try "# Project\n".write(
            to: root.appendingPathComponent("Projects/Launch.md"),
            atomically: true,
            encoding: .utf8
        )
        try Data("not-json".utf8).write(to: root.appendingPathComponent(".mudsnote/pins.json"))

        let store = MarkdownFileStore()
        await store.configure(root: root)
        let snapshot = try await store.loadLibrarySnapshot()

        XCTAssertFalse(snapshot.allFiles.contains { $0.isPinned })
        let project = try XCTUnwrap(snapshot.allFiles.first { $0.relativePath == "Projects/Launch.md" })
        try await store.setPinned(true, relativePath: project.relativePath)
        XCTAssertNoThrow(
            try JSONDecoder().decode(
                [String].self,
                from: Data(contentsOf: root.appendingPathComponent(".mudsnote/pins.json"))
            )
        )
    }

    func testFullTextSearchTreatsInboxNamedFileAsOrdinaryNote() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let project = root.appendingPathComponent("Projects/Launch.md")
        try FileManager.default.createDirectory(
            at: project.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try "# Launch\n\nCommercial architecture roadmap\n".write(
            to: project,
            atomically: true,
            encoding: .utf8
        )
        let inbox = root.appendingPathComponent("Inbox.md")
        try "# Inbox\n\nUnique inbox thought\n\n#strategy\n".write(
            to: inbox,
            atomically: true,
            encoding: .utf8
        )

        let store = MarkdownFileStore()
        await store.configure(root: root)
        _ = try await store.loadLibrarySnapshot()

        let fileResults = try await store.search(query: "commercial architecture")
        XCTAssertEqual(fileResults.map(\.location), ["Projects/Launch.md"])
        if case .file = try XCTUnwrap(fileResults.first).destination {
            // Expected file-level result.
        } else {
            XCTFail("Expected a file search result")
        }

        let inboxNamedFileResults = try await store.search(query: "unique strategy")
        XCTAssertEqual(inboxNamedFileResults.count, 1)
        XCTAssertEqual(inboxNamedFileResults.first?.location, "Inbox.md")
        if case .file(let file) = try XCTUnwrap(inboxNamedFileResults.first).destination {
            XCTAssertEqual(file.relativePath, "Inbox.md")
        } else {
            XCTFail("Expected an ordinary file search result")
        }

        let memoQueryInNotes = try await store.search(
            query: "unique strategy",
            scope: .notes
        )
        let fileQueryInNotes = try await store.search(
            query: "commercial architecture",
            scope: .notes
        )
        XCTAssertEqual(memoQueryInNotes.map(\.location), ["Inbox.md"])
        XCTAssertEqual(fileQueryInNotes.map(\.location), ["Projects/Launch.md"])
    }

    func testAttachmentReferenceSearchParserIgnoresCodeAndTraversal() {
        let markdown = """
        ![Receipt](Attachments/receipt%202026.png)
        [Scan](Attachments/report.pdf)
        ![[Attachments/handwriting.jpg]]
        ![Duplicate](Attachments/receipt%202026.png)
        [Outside](../Secrets/private.pdf)
        ```markdown
        ![Example](Attachments/not-real.png)
        ```
        """

        XCTAssertEqual(
            MarkdownAttachmentSearch.relativePaths(in: markdown),
            [
                "Attachments/receipt 2026.png",
                "Attachments/report.pdf",
                "Attachments/handwriting.jpg",
            ]
        )
    }

    func testFindInNoteAttachmentMatchesOnlyReferencedDocumentsInBlockOrder() {
        let blocks = MarkdownRenderBlock.parse("""
        # Trip

        ![Receipt](Attachments/receipt.png)

        [Scan](Attachments/report.pdf)
        """)
        let matches = NoteFindIndex.attachmentMatches(
            in: blocks,
            documents: [
                AttachmentSearchDocument(
                    relativePath: "Attachments/report.pdf",
                    text: "The ORBITAL total is 428. ORBITAL is approved."
                ),
                AttachmentSearchDocument(
                    relativePath: "Attachments/receipt.png",
                    text: "ORBITAL receipt"
                ),
                AttachmentSearchDocument(
                    relativePath: "Attachments/unreferenced.png",
                    text: "ORBITAL must not appear"
                ),
            ],
            query: "orbital"
        )

        XCTAssertEqual(matches.map(\.relativePath), [
            "Attachments/receipt.png",
            "Attachments/report.pdf",
            "Attachments/report.pdf",
        ])
        XCTAssertEqual(matches.map(\.occurrence), [0, 0, 1])
        XCTAssertTrue(matches.allSatisfy { $0.context.localizedCaseInsensitiveContains("orbital") })
    }

    func testAttachmentOCRSearchCombinesNoteMetadataAndCachedRecognizedText() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let attachment = root.appendingPathComponent("Attachments/receipt.png")
        try Data([0x01]).write(to: attachment, options: .atomic)
        try "# Quarterly Review\n\n![Receipt](Attachments/receipt.png)\n".write(
            to: root.appendingPathComponent("Quarterly Review.md"),
            atomically: true,
            encoding: .utf8
        )
        let recognizer = StubAttachmentTextRecognizer(text: "Project Orbital invoice total 428")
        let cacheURL = root.appendingPathComponent(".test-cache/attachment-text.json")
        let index = AttachmentTextIndex(recognizer: recognizer, cacheURL: cacheURL)
        let store = MarkdownFileStore(attachmentTextIndex: index)
        await store.configure(root: root)
        _ = try await store.loadLibrarySnapshot()

        let combined = try await store.search(query: "quarterly orbital")
        XCTAssertEqual(combined.count, 1)
        XCTAssertEqual(
            combined.first?.location,
            "Quarterly Review.md · receipt.png"
        )
        XCTAssertEqual(combined.first?.context, "Project Orbital invoice total 428")
        _ = try await store.search(query: "orbital")
        let cachedCallCount = await recognizer.callCount()
        XCTAssertEqual(cachedCallCount, 1)

        let restoredRecognizer = StubAttachmentTextRecognizer(
            text: "Project Orbital invoice total 428"
        )
        let restoredIndex = AttachmentTextIndex(
            recognizer: restoredRecognizer,
            cacheURL: cacheURL
        )
        let restoredStore = MarkdownFileStore(attachmentTextIndex: restoredIndex)
        await restoredStore.configure(root: root)
        _ = try await restoredStore.loadLibrarySnapshot()
        let restoredResults = try await restoredStore.search(query: "orbital")
        XCTAssertEqual(restoredResults.count, 1)
        let restoredCacheCallCount = await restoredRecognizer.callCount()
        XCTAssertEqual(restoredCacheCallCount, 0)

        try Data([0x01, 0x02]).write(to: attachment, options: .atomic)
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(5)],
            ofItemAtPath: attachment.path
        )
        _ = try await restoredStore.search(query: "orbital")
        let invalidatedCallCount = await restoredRecognizer.callCount()
        XCTAssertEqual(invalidatedCallCount, 1)
    }

    func testVisionRecognizerReadsLargePrintedAttachmentText() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("ocr.png")
        let image = UIGraphicsImageRenderer(size: CGSize(width: 1_400, height: 420)).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1_400, height: 420))
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 112, weight: .bold),
                .foregroundColor: UIColor.black,
            ]
            NSString(string: "ORBITAL 428").draw(
                at: CGPoint(x: 80, y: 120),
                withAttributes: attributes
            )
        }
        try XCTUnwrap(image.pngData()).write(to: url, options: .atomic)

        let text = try await VisionAttachmentTextRecognizer().recognizeText(at: url)

        XCTAssertTrue(text.localizedCaseInsensitiveContains("ORBITAL"))
        XCTAssertTrue(text.contains("428"))

        let pdfURL = root.appendingPathComponent("scan.pdf")
        let pdfBounds = CGRect(x: 0, y: 0, width: 1_200, height: 500)
        let pdfData = UIGraphicsPDFRenderer(bounds: pdfBounds).pdfData { renderer in
            renderer.beginPage()
            UIColor.white.setFill()
            renderer.cgContext.fill(pdfBounds)
            NSString(string: "NEBULA 731").draw(
                at: CGPoint(x: 80, y: 150),
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 104, weight: .bold),
                    .foregroundColor: UIColor.black,
                ]
            )
        }
        try pdfData.write(to: pdfURL, options: .atomic)

        let pdfText = try await VisionAttachmentTextRecognizer().recognizeText(at: pdfURL)

        XCTAssertTrue(pdfText.localizedCaseInsensitiveContains("NEBULA"))
        XCTAssertTrue(pdfText.contains("731"))
    }

    func testSearchHighlightingMatchesMultipleTermsWithoutCaseOrDiacriticSensitivity() {
        let text = "Résumé restore RESTORE"
        let matches = SearchHighlighting.ranges(
            in: text,
            query: "resume restore"
        ).map { String(text[$0]) }

        XCTAssertEqual(matches, ["Résumé", "restore", "RESTORE"])
    }

    @MainActor
    func testAppModelPublishesCompletedSearchIdentity() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        try "# Scoped result\nNeedle body".write(
            to: root.appendingPathComponent("Scoped.md"),
            atomically: true,
            encoding: .utf8
        )
        let store = MarkdownFileStore()
        await store.configure(root: root)
        _ = try await store.loadLibrarySnapshot()
        let model = AppModel(bootstrapImmediately: false, fileStore: store)

        await model.searchLibrary(query: "  needle  ", scope: .notes)

        XCTAssertEqual(model.completedSearchQuery, "needle")
        XCTAssertEqual(model.completedSearchScope, .notes)
        XCTAssertFalse(model.isSearching)
        XCTAssertEqual(model.searchResults.map(\.location), ["Scoped.md"])

        model.clearSearch()
        XCTAssertEqual(model.completedSearchQuery, "")
        XCTAssertEqual(model.completedSearchScope, .all)
        XCTAssertTrue(model.searchResults.isEmpty)
    }

    func testAttachmentPreviewCopiesAuthorizedFileAndRejectsTraversal() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let attachment = root.appendingPathComponent("Attachments/preview.png")
        let bytes = Data([0x89, 0x50, 0x4E, 0x47])
        try bytes.write(to: attachment, options: .atomic)
        let store = MarkdownFileStore()
        await store.configure(root: root)

        let preview = try await store.prepareAttachmentPreview(
            relativePath: "Attachments/preview.png"
        )
        XCTAssertEqual(try Data(contentsOf: preview.url), bytes)
        XCTAssertEqual(preview.relativePath, "Attachments/preview.png")
        XCTAssertTrue(preview.url.path.hasPrefix(FileManager.default.temporaryDirectory.path))
        XCTAssertFalse(preview.isPDF)

        do {
            _ = try await store.prepareAttachmentPreview(relativePath: "../outside.png")
            XCTFail("Path traversal should be rejected")
        } catch {
            XCTAssertEqual(error as? AttachmentPreviewError, .invalidPath)
        }
    }

    func testPDFPreviewMarkupCommitsAtomicallyAndRejectsExternalChanges() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let attachment = root.appendingPathComponent("Attachments/scan.pdf")
        let original = Data("%PDF-1.7 original".utf8)
        try original.write(to: attachment, options: .atomic)
        let store = MarkdownFileStore()
        await store.configure(root: root)

        let preview = try await store.prepareAttachmentPreview(
            relativePath: "Attachments/scan.pdf"
        )
        XCTAssertTrue(preview.isPDF)
        let unchanged = try await store.commitEditedAttachmentPreview(
            preview,
            editedURL: preview.url
        )
        XCTAssertFalse(unchanged)
        let edited = Data("%PDF-1.7 annotated".utf8)
        try edited.write(to: preview.url, options: .atomic)
        let committed = try await store.commitEditedAttachmentPreview(
            preview,
            editedURL: preview.url
        )
        XCTAssertTrue(committed)
        XCTAssertEqual(try Data(contentsOf: attachment), edited)

        let stalePreview = try await store.prepareAttachmentPreview(
            relativePath: "Attachments/scan.pdf"
        )
        let external = Data("%PDF-1.7 external".utf8)
        try external.write(to: attachment, options: .atomic)
        try Data("%PDF-1.7 stale markup".utf8).write(
            to: stalePreview.url,
            options: .atomic
        )
        do {
            _ = try await store.commitEditedAttachmentPreview(
                stalePreview,
                editedURL: stalePreview.url
            )
            XCTFail("External attachment edits must not be overwritten")
        } catch {
            XCTAssertEqual(error as? AttachmentPreviewError, .changedExternally)
        }
        XCTAssertEqual(try Data(contentsOf: attachment), external)
    }

    func testMarkdownDocumentLoadsInsideAuthorizedLibraryAndRejectsTraversal() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let documentURL = root.appendingPathComponent("Projects/Launch.md")
        try FileManager.default.createDirectory(
            at: documentURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try "# Launch\n\nCommercial-ready reader\n".write(
            to: documentURL,
            atomically: true,
            encoding: .utf8
        )
        let expectedModifiedAt = Date(timeIntervalSince1970: 1_717_777_777)
        var resourceValues = URLResourceValues()
        resourceValues.contentModificationDate = expectedModifiedAt
        var mutableDocumentURL = documentURL
        try mutableDocumentURL.setResourceValues(resourceValues)
        let store = MarkdownFileStore()
        await store.configure(root: root)

        let document = try await store.loadMarkdownDocument(relativePath: "Projects/Launch.md")
        XCTAssertEqual(document.title, "Launch")
        XCTAssertEqual(document.relativePath, "Projects/Launch.md")
        XCTAssertTrue(document.markdown.contains("Commercial-ready reader"))
        XCTAssertEqual(try XCTUnwrap(document.modifiedAt).timeIntervalSince1970,
                       expectedModifiedAt.timeIntervalSince1970,
                       accuracy: 1)

        do {
            _ = try await store.loadMarkdownDocument(relativePath: "../outside.md")
            XCTFail("Path traversal should be rejected")
        } catch {
            XCTAssertEqual(error as? MarkdownDocumentError, .invalidPath)
        }
    }

    func testMarkdownDocumentSaveRejectsExternalOverwrite() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("Projects", isDirectory: true),
            withIntermediateDirectories: true
        )
        let documentURL = root.appendingPathComponent("Projects/editable.md")
        try "# Original\n".write(to: documentURL, atomically: true, encoding: .utf8)
        let store = MarkdownFileStore()
        await store.configure(root: root)
        let original = try await store.loadMarkdownDocument(relativePath: "Projects/editable.md")

        let saved = try await store.saveMarkdownDocument(
            relativePath: original.relativePath,
            markdown: "# Updated\n",
            expectedMarkdown: original.markdown
        )
        XCTAssertEqual(saved.markdown, "# Updated\n")
        XCTAssertEqual(try String(contentsOf: documentURL, encoding: .utf8), "# Updated\n")
        let actualModifiedAt = try documentURL.resourceValues(
            forKeys: [.contentModificationDateKey]
        ).contentModificationDate
        XCTAssertEqual(saved.modifiedAt, actualModifiedAt)

        try "# External change\n".write(to: documentURL, atomically: true, encoding: .utf8)
        await XCTAssertThrowsErrorAsync(
            try await store.saveMarkdownDocument(
                relativePath: original.relativePath,
                markdown: "# Stale edit\n",
                expectedMarkdown: saved.markdown
            )
        ) { error in
            XCTAssertEqual(error as? MarkdownDocumentError, .changedExternally)
        }
        XCTAssertEqual(try String(contentsOf: documentURL, encoding: .utf8), "# External change\n")
    }

    @MainActor
    func testConflictRecoveryKeepsOriginalAndContinuesSavingToCopy() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let directory = root.appendingPathComponent("Projects", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let originalURL = directory.appendingPathComponent("Plan.md")
        let existingCopyURL = directory.appendingPathComponent("Plan Copy.md")
        try "# Original\n".write(to: originalURL, atomically: true, encoding: .utf8)
        try "# Earlier copy\n".write(to: existingCopyURL, atomically: true, encoding: .utf8)
        let store = MarkdownFileStore()
        await store.configure(root: root)
        let original = try await store.loadMarkdownDocument(relativePath: "Projects/Plan.md")
        let suiteName = "MudsnoteCompanionTests.conflict-copy.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = AppModel(
            bootstrapImmediately: false,
            folderAccess: FolderAccessService(defaults: defaults),
            fileStore: store,
            restoreDraftImmediately: false,
            defaults: defaults
        )
        model.selectedDocument = original
        let external = "# External version\n\nKeep this change.\n"
        try external.write(to: originalURL, atomically: true, encoding: .utf8)
        let draft = "# My edits\n\n![Image](../Attachments/image.png)\n"
        var conflicts = 0
        let failed = await model.saveDocument(
            original,
            markdown: draft,
            expectedMarkdown: original.markdown,
            onConflict: { conflicts += 1 }
        )
        XCTAssertNil(failed)
        // Continuing to edit must retain the original baseline and reject another overwrite.
        let continuedDraft = draft + "\nOne more thought.\n"
        let retried = await model.saveDocument(
            original,
            markdown: continuedDraft,
            expectedMarkdown: original.markdown,
            onConflict: { conflicts += 1 }
        )
        XCTAssertNil(retried)
        XCTAssertEqual(conflicts, 2)
        XCTAssertEqual(model.selectedDocument, original)

        let savedCopy = await model.saveDocumentCopy(
            relativePath: original.relativePath,
            markdown: continuedDraft
        )
        let copy = try XCTUnwrap(savedCopy)
        XCTAssertEqual(copy.relativePath, "Projects/Plan Copy 2.md")
        XCTAssertEqual(copy.markdown, continuedDraft)
        XCTAssertFalse(copy.isNew)
        XCTAssertEqual(
            root.appendingPathComponent(copy.relativePath).deletingLastPathComponent(),
            originalURL.deletingLastPathComponent()
        )
        let revisedCopy = continuedDraft + "\nWritten after recovery.\n"
        let savedAgain = await model.saveDocument(
            copy,
            markdown: revisedCopy,
            expectedMarkdown: copy.markdown
        )
        XCTAssertEqual(savedAgain?.relativePath, copy.relativePath)
        XCTAssertEqual(try String(contentsOf: originalURL, encoding: .utf8), external)
        XCTAssertEqual(try String(contentsOf: existingCopyURL, encoding: .utf8), "# Earlier copy\n")
        XCTAssertEqual(
            try String(contentsOf: root.appendingPathComponent(copy.relativePath), encoding: .utf8),
            revisedCopy
        )
    }

    @MainActor
    func testMissingFileSaveIsNotAConflictAndFailedCopyKeepsCurrentDocument() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let directory = root.appendingPathComponent("Projects", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try "# Original\n".write(
            to: directory.appendingPathComponent("Plan.md"), atomically: true, encoding: .utf8
        )
        let store = MarkdownFileStore()
        await store.configure(root: root)
        let original = try await store.loadMarkdownDocument(relativePath: "Projects/Plan.md")
        let suiteName = "MudsnoteCompanionTests.copy-failure.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = AppModel(
            bootstrapImmediately: false,
            folderAccess: FolderAccessService(defaults: defaults),
            fileStore: store,
            restoreDraftImmediately: false,
            defaults: defaults
        )
        model.selectedDocument = original
        try FileManager.default.removeItem(at: directory)
        var isConflict = false
        let result = await model.saveDocument(
            original,
            markdown: "# Unsaved edits\n",
            expectedMarkdown: original.markdown,
            onConflict: { isConflict = true }
        )
        XCTAssertNil(result)
        XCTAssertFalse(isConflict)
        let copy = await model.saveDocumentCopy(
            relativePath: original.relativePath,
            markdown: "# Unsaved edits\n"
        )
        XCTAssertNil(copy)
        XCTAssertEqual(model.selectedDocument, original)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }

    func testMarkdownDocumentAttachmentInsertRemoveCollisionAndConflictRollback() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let documentURL = root.appendingPathComponent("Projects/Photos.md")
        try FileManager.default.createDirectory(
            at: documentURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try "# Photos\n".write(to: documentURL, atomically: true, encoding: .utf8)
        let image = try CaptureAttachment.validatedImage(
            data: try XCTUnwrap(Data(base64Encoded: Self.onePixelPNG))
        )
        let store = MarkdownFileStore()
        await store.configure(root: root)
        let original = try await store.loadMarkdownDocument(relativePath: "Projects/Photos.md")
        let now = try XCTUnwrap(Calendar.current.date(from: DateComponents(
            year: 2026,
            month: 7,
            day: 13,
            hour: 12
        )))

        let first = try await store.attachToMarkdownDocument(
            relativePath: original.relativePath,
            markdown: original.markdown,
            expectedMarkdown: original.markdown,
            attachment: image,
            now: now
        )
        let second = try await store.attachToMarkdownDocument(
            relativePath: first.relativePath,
            markdown: first.markdown,
            expectedMarkdown: first.markdown,
            attachment: image,
            now: now
        )
        XCTAssertTrue(first.markdown.contains("![Image](../Attachments/2026/07/IMG-20260713-120000.png)"))
        XCTAssertTrue(second.markdown.contains("![Image](../Attachments/2026/07/IMG-20260713-120000-2.png)"))

        let attachmentFolder = root.appendingPathComponent("Attachments/2026/07")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: attachmentFolder.path).count, 2)
        let removed = try await store.removeAttachmentFromMarkdownDocument(
            relativePath: second.relativePath,
            markdown: second.markdown,
            expectedMarkdown: second.markdown,
            attachmentLine: "![Image](../Attachments/2026/07/IMG-20260713-120000.png)"
        )
        XCTAssertFalse(removed.markdown.contains("IMG-20260713-120000.png"))
        XCTAssertTrue(removed.markdown.contains("IMG-20260713-120000-2.png"))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: attachmentFolder.path).count, 2)
        await XCTAssertThrowsErrorAsync(
            try await store.attachToMarkdownDocument(
                relativePath: removed.relativePath,
                markdown: removed.markdown,
                expectedMarkdown: second.markdown,
                attachment: image,
                now: now
            )
        ) { error in
            XCTAssertEqual(error as? MarkdownDocumentError, .changedExternally)
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: attachmentFolder.path).count, 2)
    }

    func testAttachingToNewDocumentPreservesNewDocumentLifecycle() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let store = MarkdownFileStore()
        await store.configure(root: root)
        let document = try await store.createMarkdownDocument()
        let attachment = try CaptureAttachment.validatedImage(
            data: try XCTUnwrap(Data(base64Encoded: Self.onePixelPNG))
        )

        let updated = try await store.attachToMarkdownDocument(
            relativePath: document.relativePath,
            markdown: "# Attachment note\n",
            expectedMarkdown: document.markdown,
            attachment: attachment,
            preservingNewState: document.isNew,
            now: Date(timeIntervalSince1970: 1_754_640_000)
        )

        XCTAssertTrue(updated.isNew)
        let finalized = try await store.finalizeNewMarkdownDocument(
            relativePath: updated.relativePath,
            markdown: updated.markdown,
            expectedMarkdown: updated.markdown
        )
        XCTAssertEqual(finalized.relativePath, "Attachment note.md")
    }

    func testMarkdownDocumentStoresPortableRecordedAudioAttachment() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let documentURL = root.appendingPathComponent("Projects/Meeting.md")
        try FileManager.default.createDirectory(
            at: documentURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try "# Meeting\n".write(to: documentURL, atomically: true, encoding: .utf8)
        let audioData = Data([0x00, 0x01, 0x02, 0x03])
        let audio = try CaptureAttachment.validatedAudio(data: audioData)
        let store = MarkdownFileStore()
        await store.configure(root: root)
        let original = try await store.loadMarkdownDocument(relativePath: "Projects/Meeting.md")
        let now = try XCTUnwrap(Calendar.current.date(from: DateComponents(
            year: 2026,
            month: 7,
            day: 13,
            hour: 19,
            minute: 30
        )))

        let updated = try await store.attachToMarkdownDocument(
            relativePath: original.relativePath,
            markdown: original.markdown,
            expectedMarkdown: original.markdown,
            attachment: audio,
            now: now
        )

        let relativePath = "Attachments/2026/07/audio-20260713-193000.m4a"
        XCTAssertTrue(updated.markdown.contains("[Audio](../\(relativePath))"))
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent(relativePath)), audioData)
        let snapshot = try await store.loadLibrarySnapshot()
        XCTAssertEqual(snapshot.attachments.first { $0.relativePath == relativePath }?.kind, .audio)
        XCTAssertTrue(snapshot.allFiles.first { $0.relativePath == original.relativePath }?.hasAttachments == true)
    }

    func testRecordedAudioTranscriptPersistsAsEditableSearchableMarkdown() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let documentURL = root.appendingPathComponent("Meeting.md")
        try "# Meeting\n".write(to: documentURL, atomically: true, encoding: .utf8)
        let store = MarkdownFileStore()
        await store.configure(root: root)
        let original = try await store.loadMarkdownDocument(relativePath: "Meeting.md")
        let attached = try await store.attachToMarkdownDocument(
            relativePath: original.relativePath,
            markdown: original.markdown,
            expectedMarkdown: original.markdown,
            attachment: try CaptureAttachment.validatedAudio(data: Data([0x01, 0x02]))
        )
        let transcript = MarkdownAudioTranscript.appending(
            "Project ORBITAL is approved.",
            to: attached.markdown
        )
        let saved = try await store.saveMarkdownDocument(
            relativePath: attached.relativePath,
            markdown: transcript,
            expectedMarkdown: attached.markdown
        )

        XCTAssertTrue(saved.markdown.contains("[Audio](Attachments/"))
        XCTAssertTrue(saved.markdown.contains("### Audio transcription"))
        XCTAssertTrue(saved.markdown.contains("Project ORBITAL is approved."))
        XCTAssertEqual(
            MarkdownAudioTranscript.appending("  \n", to: saved.markdown),
            saved.markdown
        )
        let results = try await store.search(query: "orbital")
        XCTAssertEqual(results.map(\.location), ["Meeting.md"])
    }

    func testMarkdownDocumentStoresPortableGenericFileAttachment() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let documentURL = root.appendingPathComponent("Projects/Files.md")
        try FileManager.default.createDirectory(
            at: documentURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try "# Files\n".write(to: documentURL, atomically: true, encoding: .utf8)
        let attachment = try CaptureAttachment.validatedFile(
            data: Data("portable pdf".utf8),
            suggestedName: "Launch Brief.pdf"
        )
        let store = MarkdownFileStore()
        await store.configure(root: root)
        let original = try await store.loadMarkdownDocument(relativePath: "Projects/Files.md")
        let now = try XCTUnwrap(Calendar.current.date(from: DateComponents(
            year: 2026,
            month: 7,
            day: 13,
            hour: 12
        )))

        let updated = try await store.attachToMarkdownDocument(
            relativePath: original.relativePath,
            markdown: original.markdown,
            expectedMarkdown: original.markdown,
            attachment: attachment,
            now: now
        )

        let relativePath = "Attachments/2026/07/Launch Brief-20260713-120000.pdf"
        let encodedLinkPath = "../Attachments/2026/07/Launch%20Brief-20260713-120000.pdf"
        XCTAssertTrue(updated.markdown.contains("[Launch Brief-20260713-120000.pdf](\(encodedLinkPath))"))
        XCTAssertEqual(
            try Data(contentsOf: root.appendingPathComponent(relativePath)),
            Data("portable pdf".utf8)
        )
        XCTAssertEqual(MarkdownAttachmentLine("[Brief](\(encodedLinkPath))")?.kind, .file)
    }

    func testAttachmentRenameMovesFileAndProtectsSharedReferences() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("Projects", isDirectory: true),
            withIntermediateDirectories: true
        )
        try "# Files\n".write(
            to: root.appendingPathComponent("Projects/Files.md"),
            atomically: true,
            encoding: .utf8
        )
        let attachment = try CaptureAttachment.validatedFile(
            data: Data("portable pdf".utf8),
            suggestedName: "Launch Brief.pdf"
        )
        let store = MarkdownFileStore()
        await store.configure(root: root)
        let original = try await store.loadMarkdownDocument(relativePath: "Projects/Files.md")
        let now = try XCTUnwrap(Calendar.current.date(from: DateComponents(
            year: 2026,
            month: 7,
            day: 13,
            hour: 12
        )))
        let attached = try await store.attachToMarkdownDocument(
            relativePath: original.relativePath,
            markdown: original.markdown,
            expectedMarkdown: original.markdown,
            attachment: attachment,
            now: now
        )
        let oldPath = "Attachments/2026/07/Launch Brief-20260713-120000.pdf"
        let oldEncodedLink = "../Attachments/2026/07/Launch%20Brief-20260713-120000.pdf"
        let oldLine = "[Launch Brief-20260713-120000.pdf](\(oldEncodedLink))"

        let renamed = try await store.renameAttachmentInMarkdownDocument(
            relativePath: attached.relativePath,
            markdown: attached.markdown,
            expectedMarkdown: attached.markdown,
            attachmentLine: oldLine,
            attachmentRelativePath: oldPath,
            to: "Investor Brief.pdf"
        )
        let newPath = "Attachments/2026/07/Investor Brief.pdf"
        let newEncodedLink = "../Attachments/2026/07/Investor%20Brief.pdf"
        XCTAssertTrue(renamed.markdown.contains("[Investor Brief.pdf](\(newEncodedLink))"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(oldPath).path))
        XCTAssertEqual(
            try Data(contentsOf: root.appendingPathComponent(newPath)),
            Data("portable pdf".utf8)
        )

        try "[Shared](\(newEncodedLink))\n".write(
            to: root.appendingPathComponent("Projects/Shared.md"),
            atomically: true,
            encoding: .utf8
        )
        await XCTAssertThrowsErrorAsync(
            try await store.renameAttachmentInMarkdownDocument(
                relativePath: renamed.relativePath,
                markdown: renamed.markdown,
                expectedMarkdown: renamed.markdown,
                attachmentLine: "[Investor Brief.pdf](\(newEncodedLink))",
                attachmentRelativePath: newPath,
                to: "Unsafe Rename"
            )
        ) { error in
            XCTAssertEqual(error as? MarkdownDocumentError, .attachmentReferencedElsewhere)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(newPath).path))
    }

    func testInboxMemoEditRejectsStaleBody() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let inbox = root.appendingPathComponent("Inbox.md")
        try """
        # Inbox

        ## 2026-07-13 10:00

        Original memo

        """.write(to: inbox, atomically: true, encoding: .utf8)
        let store = MarkdownFileStore()
        await store.configure(root: root)
        let memo = try XCTUnwrap(InboxParser.parse(try String(contentsOf: inbox, encoding: .utf8)).first)

        try await store.applyInboxMutation(
            .replaceBody(memoID: memo.id, expectedBody: memo.body, newBody: "Edited memo")
        )
        XCTAssertTrue(try String(contentsOf: inbox, encoding: .utf8).contains("Edited memo"))

        await XCTAssertThrowsErrorAsync(
            try await store.applyInboxMutation(
                .replaceBody(memoID: memo.id, expectedBody: memo.body, newBody: "Stale overwrite")
            )
        ) { error in
            XCTAssertEqual(error as? InboxMutationError, .memoChanged)
        }
    }

    func testAuthorizedLibraryPathRejectsAbsoluteAndEscapingReferences() {
        let root = URL(fileURLWithPath: "/tmp/MudsnoteLibrary", isDirectory: true)

        XCTAssertEqual(
            AuthorizedLibraryPath.resolve("Attachments/2026/image.png", within: root)?.path,
            "/tmp/MudsnoteLibrary/Attachments/2026/image.png"
        )
        XCTAssertNil(AuthorizedLibraryPath.resolve("../private.txt", within: root))
        XCTAssertNil(AuthorizedLibraryPath.resolve("/etc/passwd", within: root))
        XCTAssertNil(
            AuthorizedLibraryPath.resolve(
                "Daily/2026-07-12.md",
                within: root,
                constrainedTo: "Attachments"
            )
        )
    }

    func testAuthorizedLibraryPathRejectsSymlinkEscape() throws {
        let root = try temporaryRoot()
        let outside = try temporaryRoot()
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: outside)
        }
        let link = root.appendingPathComponent("LinkedOutside", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)

        XCTAssertNil(
            AuthorizedLibraryPath.resolve("LinkedOutside/private.md", within: root)
        )
    }

    func testLibraryRefreshIncludesNewOrdinaryNotes() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)

        let store = MarkdownFileStore()
        await store.configure(root: root)
        let baseline = try await store.loadLibrarySnapshot()
        let projects = root.appendingPathComponent("Projects", isDirectory: true)
        try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)
        try "# Added externally\n".write(
            to: projects.appendingPathComponent("external.md"),
            atomically: true,
            encoding: .utf8
        )
        let delta = try await store.loadInboxDeltaSnapshot()
        XCTAssertEqual(delta.summary.allNotesCount, baseline.summary.allNotesCount + 1)
        XCTAssertEqual(delta.summary.inboxCount, 0)
        XCTAssertTrue(delta.inboxItems.isEmpty)
        XCTAssertTrue(delta.recentFiles.contains { $0.relativePath == "Projects/external.md" })

        let refreshed = try await store.loadLibrarySnapshot()
        XCTAssertEqual(refreshed.summary.allNotesCount, baseline.summary.allNotesCount + 1)
        XCTAssertTrue(refreshed.recentFiles.contains { $0.relativePath == "Projects/external.md" })
    }

    func testInboxMutationRereadsDiskAndPreservesExternalAppend() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let inbox = root.appendingPathComponent("Inbox.md")
        let original = """
        # Inbox

        ## 2026-07-11 09:00

        Original memo

        <!-- mudsnote-write:1e989c6a-2aae-47c5-a8e7-4c7d854cb2d8 -->

        """
        try original.write(to: inbox, atomically: true, encoding: .utf8)
        let staleMemo = try XCTUnwrap(InboxParser.parse(original).first)

        let externalAppend = """
        ## 2026-07-11 09:01

        Added outside the app

        """
        try (original + externalAppend).write(to: inbox, atomically: true, encoding: .utf8)

        let store = MarkdownFileStore()
        await store.configure(root: root)
        try await store.applyInboxMutation(.addTag(memoID: staleMemo.id, tag: "review"))

        let updated = try String(contentsOf: inbox, encoding: .utf8)
        let memos = InboxParser.parse(updated)
        XCTAssertEqual(memos.count, 2)
        XCTAssertTrue(memos.contains { $0.body.contains("Added outside the app") })
        let originalMemo = try XCTUnwrap(memos.first { $0.body.contains("Original memo") })
        XCTAssertEqual(originalMemo.tags, ["#review"])
        XCTAssertFalse(originalMemo.body.contains("#review"))
        XCTAssertEqual(
            originalMemo.writeMarker,
            "<!-- mudsnote-write:1e989c6a-2aae-47c5-a8e7-4c7d854cb2d8 -->"
        )
    }

    func testLibraryInventoryLoadsAllEntriesWhilePagingContent() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let archive = root.appendingPathComponent("Archive", isDirectory: true)
        try FileManager.default.createDirectory(at: archive, withIntermediateDirectories: true)
        for index in 0..<95 {
            try "# Paged \(index)\n".write(
                to: archive.appendingPathComponent("note-\(index).md"),
                atomically: true,
                encoding: .utf8
            )
        }
        let laterFolder = root.appendingPathComponent("ZZZ Later", isDirectory: true)
        try FileManager.default.createDirectory(
            at: laterFolder,
            withIntermediateDirectories: true
        )
        try "# Attachment metadata, not a note\n".write(
            to: root.appendingPathComponent("Attachments/manual.md"),
            atomically: true,
            encoding: .utf8
        )
        let store = MarkdownFileStore()
        await store.configure(root: root)

        var snapshot = try await store.loadLibrarySnapshot()
        XCTAssertEqual(snapshot.allFiles.count, 95)
        XCTAssertEqual(snapshot.allFiles.filter(\.isContentLoaded).count, 40)
        XCTAssertTrue(snapshot.hasMoreFiles)
        XCTAssertTrue(
            snapshot.folders.contains { $0.relativePath == "ZZZ Later" },
            "The sidebar directory tree must be complete before note pagination finishes"
        )
        while snapshot.hasMoreFiles {
            snapshot = try await store.loadNextLibraryPage()
        }

        XCTAssertEqual(snapshot.allFiles.count, 95)
        XCTAssertTrue(snapshot.allFiles.allSatisfy(\.isContentLoaded))
        XCTAssertFalse(snapshot.allFiles.contains { $0.relativePath == "Attachments/manual.md" })
        XCTAssertEqual(snapshot.summary.attachmentCount, 1)
    }

    func testListCacheInvalidatesSameSizeSameDateReplacement() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let noteURL = root.appendingPathComponent("Replace.md")
        try "# Old\n".write(to: noteURL, atomically: true, encoding: .utf8)
        let originalDate = try XCTUnwrap(
            noteURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        )
        let store = MarkdownFileStore()
        await store.configure(root: root)
        var snapshot = try await store.loadLibrarySnapshot()
        XCTAssertEqual(snapshot.allFiles.first { $0.relativePath == "Replace.md" }?.title, "Old")

        try "# New\n".write(to: noteURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.modificationDate: originalDate],
            ofItemAtPath: noteURL.path
        )
        snapshot = try await store.loadLibrarySnapshot()

        XCTAssertEqual(snapshot.allFiles.first { $0.relativePath == "Replace.md" }?.title, "New")
    }

    func testPerformanceLargeLibrarySnapshot() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)

        let archive = root.appendingPathComponent("Archive", isDirectory: true)
        try FileManager.default.createDirectory(at: archive, withIntermediateDirectories: true)
        for index in 0..<1_000 {
            try "# Performance Note \(index)\n\nBody \(index)\n".write(
                to: archive.appendingPathComponent("note-\(index).md"),
                atomically: true,
                encoding: .utf8
            )
        }

        let store = MarkdownFileStore()
        await store.configure(root: root)
        measureAsync {
            var snapshot = try await store.loadLibrarySnapshot()
            XCTAssertEqual(snapshot.allFiles.count, 1_000)
            XCTAssertEqual(snapshot.allFiles.filter(\.isContentLoaded).count, 40)
            while snapshot.hasMoreFiles {
                snapshot = try await store.loadNextLibraryPage()
            }
            XCTAssertEqual(snapshot.summary.allNotesCount, 1_000)
            XCTAssertEqual(snapshot.recentFiles.count, 24)
        }
    }

    func testPerformanceLibraryRefreshAfterAddingOrdinaryNote() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)

        let archive = root.appendingPathComponent("Archive", isDirectory: true)
        try FileManager.default.createDirectory(at: archive, withIntermediateDirectories: true)
        for index in 0..<1_000 {
            try "# Performance Note \(index)\n\nBody \(index)\n".write(
                to: archive.appendingPathComponent("note-\(index).md"),
                atomically: true,
                encoding: .utf8
            )
        }

        let store = MarkdownFileStore()
        await store.configure(root: root)
        var inventory = try await store.loadLibrarySnapshot()
        while inventory.hasMoreFiles {
            inventory = try await store.loadNextLibraryPage()
        }
        let inbox = root.appendingPathComponent("Inbox.md")
        try "# Performance note with ordinary inbox name\n".write(
            to: inbox,
            atomically: true,
            encoding: .utf8
        )

        measureAsync {
            let snapshot = try await store.loadInboxDeltaSnapshot()
            XCTAssertEqual(snapshot.summary.allNotesCount, 1_001)
            XCTAssertEqual(snapshot.recentFiles.first?.relativePath, "Inbox.md")
        }
    }

    func testMarkdownListMetadataExtractsHeadingPreviewAndAttachments() {
        let metadata = MarkdownListMetadata.extract(
            from: """
            ---
            tags: [release, 发布]
            ---

            # Launch Plan

            ![Cover](Attachments/cover.png)
            - [x] **Ship** the iPhone build
            - [ ] Publish the release notes
            Follow up with the release notes.
            #release #发布 #Release
            `#inline-code`
            ```swift
            #ignored-code
            ```
            """,
            fallbackTitle: "Fallback"
        )

        XCTAssertEqual(metadata.title, "Launch Plan")
        XCTAssertEqual(
            metadata.preview,
            "Ship the iPhone build\nPublish the release notes\nFollow up with the release notes."
        )
        XCTAssertTrue(metadata.hasAttachments)
        XCTAssertEqual(metadata.galleryImagePath, "Attachments/cover.png")
        XCTAssertEqual(
            metadata.galleryChecklistItems,
            [
                MarkdownGalleryChecklistItem(text: "Ship the iPhone build", isChecked: true),
                MarkdownGalleryChecklistItem(text: "Publish the release notes", isChecked: false),
            ]
        )
        XCTAssertTrue(metadata.hasChecklist)
        XCTAssertTrue(metadata.hasUncheckedChecklist)
        XCTAssertEqual(Set(metadata.tags), Set(["#release", "#发布"]))
        let unchecked = MarkdownListMetadata.extract(
            from: "- [ ] Follow up",
            fallbackTitle: "Task"
        )
        XCTAssertTrue(unchecked.hasChecklist)
        XCTAssertTrue(unchecked.hasUncheckedChecklist)
        XCTAssertEqual(
            MarkdownListMetadata.extract(from: "Plain body", fallbackTitle: "File Name").title,
            "File Name"
        )
    }

    func testLibrarySnapshotIndexesTagsFromOrdinaryMarkdownNotes() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("Projects", isDirectory: true),
            withIntermediateDirectories: true
        )
        try "---\ntags: [project, 发布]\n---\n\n# Tagged Plan\n\nShip it. #project #发布\n".write(
            to: root.appendingPathComponent("Projects/Tagged Plan.md"),
            atomically: true,
            encoding: .utf8
        )

        let store = MarkdownFileStore()
        await store.configure(root: root)
        let snapshot = try await store.loadLibrarySnapshot()
        let file = try XCTUnwrap(
            snapshot.allFiles.first { $0.relativePath == "Projects/Tagged Plan.md" }
        )
        XCTAssertEqual(Set(file.tags), Set(["#project", "#发布"]))
    }

    func testMarkdownTableInsertionAndRenderedBlockParsing() throws {
        let edit = try XCTUnwrap(MarkdownTableEditing.insertionEdit(
            in: "Intro",
            selection: NSRange(location: 5, length: 0)
        ))
        let updated = ("Intro" as NSString).replacingCharacters(
            in: edit.range,
            with: edit.replacement
        )
        XCTAssertEqual(
            updated,
            "Intro\n| Column 1 | Column 2 |\n| --- | --- |\n|  |  |"
        )
        XCTAssertEqual(
            edit.selection.location,
            (updated as NSString).range(of: "|  |  |").location + 2
        )
        XCTAssertEqual(
            MarkdownRenderBlock.parse("# Plan\n\n| Owner | Status |\n| :--- | ---: |\n| Donald | Ready |\n\nDone"),
            [
                .line("# Plan"),
                .table(headers: ["Owner", "Status"], rows: [["Donald", "Ready"]]),
                .line("Done")
            ]
        )
    }

    func testRenderedBlockParsingPreservesCodeAndBlockStyles() {
        XCTAssertEqual(
            MarkdownRenderBlock.parse("""
            # Release

            - [x] Shipped
            - [ ] Verify device
            - Bullet
              - Nested bullet
            1. Ordered
            > Quoted
            ---

            ```swift
            let enabled = true
            print(enabled)
            ```
            """),
            [
                .line("# Release"),
                .line("- [x] Shipped"),
                .line("- [ ] Verify device"),
                .line("- Bullet"),
                .line("  - Nested bullet"),
                .line("1. Ordered"),
                .line("> Quoted"),
                .line("---"),
                .code(language: "swift", content: "let enabled = true\nprint(enabled)"),
            ]
        )
        XCTAssertEqual(
            MarkdownLineStyle("- [x] Shipped"),
            .task(isChecked: true, text: "Shipped", indentation: 0)
        )
        XCTAssertEqual(
            MarkdownLineStyle("  - [ ] Verify device"),
            .task(isChecked: false, text: "Verify device", indentation: 1)
        )
        XCTAssertEqual(
            MarkdownLineStyle("- Bullet"),
            .unordered(text: "Bullet", indentation: 0)
        )
        XCTAssertEqual(
            MarkdownLineStyle("  - Nested bullet"),
            .unordered(text: "Nested bullet", indentation: 1)
        )
        XCTAssertEqual(
            MarkdownLineStyle("12. Ordered"),
            .ordered(marker: "12.", text: "Ordered", indentation: 0)
        )
        XCTAssertEqual(MarkdownLineStyle("> Quoted"), .quote("Quoted"))
        XCTAssertEqual(MarkdownLineStyle("---"), .thematicBreak)
        XCTAssertEqual(NoteFindIndex.visibleText(for: "- [ ] Verify device"), "Verify device")
    }

    func testMarkdownHeadingsRemainPresentationOnlyAndSelectionCrossesListParagraphs() {
        let blocks: [MarkdownRenderBlock] = [
            .line("# Plan"),
            .line("Overview"),
            .line("1. Ship the app"),
            .line("2. Verify the app")
        ]

        XCTAssertEqual(MarkdownHeading("# Plan"), MarkdownHeading(level: 1, title: "Plan"))
        XCTAssertNil(MarkdownHeading("#tag"))
        XCTAssertEqual(
            MarkdownSelectionProjection.attributedText(from: blocks).string,
            "Plan\nOverview\n1. Ship the app\n2. Verify the app\n"
        )
    }

    func testInlineMarkdownFormattingTogglesInsteadOfNestingMarkers() throws {
        let wrapped = try XCTUnwrap(MarkdownInlineEditing.toggleEdit(
            in: "Ship it",
            selection: NSRange(location: 0, length: 4),
            prefix: "~~",
            suffix: "~~",
            placeholder: "strikethrough"
        ))
        XCTAssertEqual(wrapped.range, NSRange(location: 0, length: 4))
        XCTAssertEqual(wrapped.replacement, "~~Ship~~")
        XCTAssertEqual(wrapped.selection, NSRange(location: 2, length: 4))

        let unwrappedContent = try XCTUnwrap(MarkdownInlineEditing.toggleEdit(
            in: "~~Ship~~ it",
            selection: NSRange(location: 2, length: 4),
            prefix: "~~",
            suffix: "~~",
            placeholder: "strikethrough"
        ))
        XCTAssertEqual(unwrappedContent.range, NSRange(location: 0, length: 8))
        XCTAssertEqual(unwrappedContent.replacement, "Ship")
        XCTAssertEqual(unwrappedContent.selection, NSRange(location: 0, length: 4))

        let unwrappedMarkers = try XCTUnwrap(MarkdownInlineEditing.toggleEdit(
            in: "~~Ship~~ it",
            selection: NSRange(location: 0, length: 8),
            prefix: "~~",
            suffix: "~~",
            placeholder: "strikethrough"
        ))
        XCTAssertEqual(unwrappedMarkers.replacement, "Ship")
        XCTAssertEqual(unwrappedMarkers.selection, NSRange(location: 0, length: 4))

        let placeholder = try XCTUnwrap(MarkdownInlineEditing.toggleEdit(
            in: "",
            selection: NSRange(location: 0, length: 0),
            prefix: "**",
            suffix: "**",
            placeholder: "bold"
        ))
        XCTAssertEqual(placeholder.replacement, "**bold**")
        XCTAssertEqual(placeholder.selection, NSRange(location: 2, length: 4))

        let underline = try XCTUnwrap(MarkdownInlineEditing.toggleEdit(
            in: "Important",
            selection: NSRange(location: 0, length: 9),
            prefix: "<u>",
            suffix: "</u>",
            placeholder: "underline"
        ))
        XCTAssertEqual(underline.replacement, "<u>Important</u>")
        XCTAssertEqual(underline.selection, NSRange(location: 3, length: 9))

        let highlight = try XCTUnwrap(MarkdownInlineEditing.toggleEdit(
            in: "Notice",
            selection: NSRange(location: 0, length: 6),
            prefix: "<mark>",
            suffix: "</mark>",
            placeholder: "highlight"
        ))
        XCTAssertEqual(highlight.replacement, "<mark>Notice</mark>")
        XCTAssertEqual(highlight.selection, NSRange(location: 6, length: 6))

        let unhighlight = try XCTUnwrap(MarkdownInlineEditing.toggleEdit(
            in: "<mark>Notice</mark>",
            selection: NSRange(location: 6, length: 6),
            prefix: "<mark>",
            suffix: "</mark>",
            placeholder: "highlight"
        ))
        XCTAssertEqual(unhighlight.replacement, "Notice")
        XCTAssertEqual(unhighlight.selection, NSRange(location: 0, length: 6))
    }

    func testInlineHTMLFormattingRendersAndIndexesWithoutLeakingMarkers() {
        let rendered = NSAttributedString(
            MarkdownInlineRendering.attributedText(
                for: "**Bold** and <u>underlined</u> plus <mark>highlighted</mark> with [Link](https://example.com)"
            )
        )
        XCTAssertEqual(rendered.string, "Bold and underlined plus highlighted with Link")
        let underlinedRange = (rendered.string as NSString).range(of: "underlined")
        XCTAssertEqual(
            rendered.attribute(
                .underlineStyle,
                at: underlinedRange.location,
                effectiveRange: nil
            ) as? Int,
            NSUnderlineStyle.single.rawValue
        )
        let highlightedRange = (rendered.string as NSString).range(of: "highlighted")
        XCTAssertNotNil(
            rendered.attribute(
                .backgroundColor,
                at: highlightedRange.location,
                effectiveRange: nil
            ) as? UIColor
        )
        XCTAssertEqual(
            NoteFindIndex.visibleText(for: "Find <u>important</u> and <mark>urgent</mark> text"),
            "Find important and urgent text"
        )

        let metadata = MarkdownListMetadata.extract(
            from: "<mark>Important title</mark>\n\nKeep <u>this preview</u> <mark>clean</mark>",
            fallbackTitle: "Fallback"
        )
        XCTAssertEqual(metadata.title, "Fallback")
        XCTAssertEqual(metadata.preview, "Important title\nKeep this preview clean")
    }

    func testRenderedMarkdownDetectsActionableContentWithoutOverridingExplicitLinks() throws {
        let rendered = NSAttributedString(
            MarkdownInlineRendering.attributedText(
                for: "Email support@example.com, call +1 (415) 555-0123, visit 1 Apple Park Way, Cupertino, CA 95014, or use [Help](https://muds.top/help)."
            )
        )
        let source = rendered.string as NSString
        let emailRange = source.range(of: "support@example.com")
        let phoneRange = source.range(of: "+1 (415) 555-0123")
        let addressRange = source.range(of: "1 Apple Park Way, Cupertino, CA 95014")
        let helpRange = source.range(of: "Help")

        let emailURL = try XCTUnwrap(
            rendered.attribute(.link, at: emailRange.location, effectiveRange: nil) as? URL
        )
        XCTAssertEqual(emailURL.absoluteString, "mailto:support@example.com")
        XCTAssertEqual(
            rendered.attribute(.underlineStyle, at: emailRange.location, effectiveRange: nil) as? Int,
            NSUnderlineStyle.single.rawValue
        )

        let phoneURL = try XCTUnwrap(
            rendered.attribute(.link, at: phoneRange.location, effectiveRange: nil) as? URL
        )
        XCTAssertEqual(phoneURL.absoluteString, "tel:+14155550123")
        XCTAssertEqual(
            rendered.attribute(.underlineStyle, at: phoneRange.location, effectiveRange: nil) as? Int,
            NSUnderlineStyle.single.rawValue
        )

        let addressURL = try XCTUnwrap(
            rendered.attribute(.link, at: addressRange.location, effectiveRange: nil) as? URL
        )
        XCTAssertEqual(addressURL.host, "maps.apple.com")
        XCTAssertEqual(
            URLComponents(url: addressURL, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "q" })?.value,
            "1 Apple Park Way, Cupertino, CA 95014"
        )

        let explicitURL = try XCTUnwrap(
            rendered.attribute(.link, at: helpRange.location, effectiveRange: nil) as? URL
        )
        XCTAssertEqual(explicitURL.absoluteString, "https://muds.top/help")
    }

    func testMarkdownLinkEditingAddsUpdatesAndRemovesPortableLinks() throws {
        let selectedDraft = try XCTUnwrap(MarkdownLinkEditing.draft(
            in: "Read Mudsnote today",
            selection: NSRange(location: 5, length: 8)
        ))
        XCTAssertEqual(selectedDraft.label, "Mudsnote")
        XCTAssertFalse(selectedDraft.isExisting)

        let inserted = try XCTUnwrap(MarkdownLinkEditing.insertionEdit(
            for: selectedDraft,
            label: selectedDraft.label,
            destination: "muds.top/docs (ios)"
        ))
        XCTAssertEqual(
            inserted.replacement,
            "[Mudsnote](https://muds.top/docs%20%28ios%29)"
        )
        XCTAssertEqual(inserted.selection, NSRange(location: 6, length: 8))

        let existingMarkdown = "Read [Mudsnote](https://muds.top) today"
        let existingDraft = try XCTUnwrap(MarkdownLinkEditing.draft(
            in: existingMarkdown,
            selection: NSRange(location: 9, length: 0)
        ))
        XCTAssertTrue(existingDraft.isExisting)
        XCTAssertEqual(existingDraft.label, "Mudsnote")
        XCTAssertEqual(existingDraft.destination, "https://muds.top")

        let updated = try XCTUnwrap(MarkdownLinkEditing.insertionEdit(
            for: existingDraft,
            label: "Mudsnote Docs",
            destination: "https://muds.top/docs"
        ))
        XCTAssertEqual(updated.range, existingDraft.range)
        XCTAssertEqual(updated.replacement, "[Mudsnote Docs](https://muds.top/docs)")

        let removed = try XCTUnwrap(MarkdownLinkEditing.removalEdit(for: existingDraft))
        XCTAssertEqual(removed.range, existingDraft.range)
        XCTAssertEqual(removed.replacement, "Mudsnote")
        XCTAssertEqual(removed.selection, NSRange(location: 5, length: 8))

        XCTAssertEqual(
            MarkdownLinkEditing.normalizedDestination("hello@example.com"),
            "mailto:hello@example.com"
        )
        XCTAssertNil(MarkdownLinkEditing.normalizedDestination("   "))
    }

    func testBacklinksIgnoreExamplesAndResolveEncodedRelativePaths() {
        let markdown = """
        ---
        example: [ignore](../Ignored.md)
        ---
        [Target](../目标%20笔记.md#heading) [Again](../目标%20笔记.md)
        ![Image](../Image.md)
        `[Code](../Code.md)`
        ```md
        [Example](../Example.md)
        ```
        [Outside](../../Outside.md) [Remote](https://example.com/a.md)
        """
        XCTAssertEqual(MarkdownNoteLink.destinations(in: markdown, from: "Folder/Source.md"), ["目标 笔记.md"])
    }

    func testBacklinksRefreshAfterReferenceChangesAndExcludeSelf() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        try "[Self](./Target.md)".write(to: root.appendingPathComponent("Target.md"), atomically: true, encoding: .utf8)
        let referrer = root.appendingPathComponent("Source.md")
        try "[Target](./Target.md) [Again](./Target.md)".write(to: referrer, atomically: true, encoding: .utf8)
        let store = MarkdownFileStore()
        await store.configure(root: root)
        let first = try await store.backlinks(to: "Target.md")
        XCTAssertEqual(first.map(\.relativePath), ["Source.md"])
        try "No reference".write(to: referrer, atomically: true, encoding: .utf8)
        let second = try await store.backlinks(to: "Target.md")
        XCTAssertTrue(second.isEmpty)
    }

    func testMarkdownNoteLinksArePortableRelativeAndTraversalSafe() throws {
        XCTAssertEqual(
            MarkdownNoteLink.relativeDestination(
                from: "Inbox.md",
                to: "Projects/UI Lifecycle.md"
            ),
            "./Projects/UI%20Lifecycle.md"
        )
        XCTAssertEqual(
            MarkdownNoteLink.relativeDestination(
                from: "Projects/Current.md",
                to: "Projects/Next.md"
            ),
            "./Next.md"
        )
        XCTAssertEqual(
            MarkdownNoteLink.relativeDestination(
                from: "Projects/Current.md",
                to: "Reference/设计规范.md"
            ),
            "../Reference/%E8%AE%BE%E8%AE%A1%E8%A7%84%E8%8C%83.md"
        )
        XCTAssertEqual(
            MarkdownNoteLink.resolvedRelativePath(
                for: "../Reference/%E8%AE%BE%E8%AE%A1%E8%A7%84%E8%8C%83.md#section",
                from: "Projects/Current.md"
            ),
            "Reference/设计规范.md"
        )
        XCTAssertNil(MarkdownNoteLink.relativeDestination(
            from: "Projects/Current.md",
            to: "Projects/Current.md"
        ))
        XCTAssertNil(MarkdownNoteLink.resolvedRelativePath(
            for: "../Outside.md",
            from: "Inbox.md"
        ))
        XCTAssertNil(MarkdownNoteLink.resolvedRelativePath(
            for: "https://example.com/Note.md",
            from: "Inbox.md"
        ))

        let rendered = MarkdownInlineRendering.attributedText(
            for: "See [UI Lifecycle](Projects/UI%20Lifecycle.md)"
        )
        XCTAssertEqual(
            rendered.runs.compactMap(\.link).first?.relativeString,
            "Projects/UI%20Lifecycle.md"
        )
        XCTAssertNil(MarkdownAttachmentLine(
            "[UI Lifecycle](./Projects/UI%20Lifecycle.md)"
        ))
        XCTAssertNil(MarkdownAttachmentLine(
            "[Website](https://example.com)"
        ))
        XCTAssertEqual(
            MarkdownAttachmentLine("[Scan](Attachments/Scanned%20Document.pdf)")?.kind,
            .file
        )
        XCTAssertEqual(
            MarkdownAttachmentLine("[Video](Attachments/Launch%20Clip.mp4)")?.kind,
            .video
        )
        XCTAssertEqual(LibraryAttachment.Kind(fileExtension: "m4v"), .video)
    }

    func testNoteLinksSurviveRenameSingleMoveFolderRenameAndBatchMove() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let projects = root.appendingPathComponent("Projects", isDirectory: true)
        let reference = root.appendingPathComponent("Reference", isDirectory: true)
        try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: reference, withIntermediateDirectories: true)
        try "# Source\n\n[Target](./Target.md)\n\n[Web](https://example.com)\n".write(
            to: projects.appendingPathComponent("Source.md"),
            atomically: true,
            encoding: .utf8
        )
        try "# Target\n\n[Other](../Reference/Other.md)\n".write(
            to: projects.appendingPathComponent("Target.md"),
            atomically: true,
            encoding: .utf8
        )
        try "# Other\n\n[Target](../Projects/Target.md)\n".write(
            to: reference.appendingPathComponent("Other.md"),
            atomically: true,
            encoding: .utf8
        )
        let store = MarkdownFileStore()
        await store.configure(root: root)

        let renamed = try await store.renameMarkdownDocument(
            relativePath: "Projects/Target.md",
            to: "Renamed"
        )
        XCTAssertEqual(renamed.relativePath, "Projects/Renamed.md")
        XCTAssertTrue(try String(
            contentsOf: projects.appendingPathComponent("Source.md"),
            encoding: .utf8
        ).contains("[Target](./Renamed.md)"))
        XCTAssertTrue(try String(
            contentsOf: reference.appendingPathComponent("Other.md"),
            encoding: .utf8
        ).contains("[Target](../Projects/Renamed.md)"))

        let moved = try await store.moveMarkdownDocument(
            relativePath: renamed.relativePath,
            toFolder: "Reference"
        )
        XCTAssertEqual(moved.relativePath, "Reference/Renamed.md")
        XCTAssertTrue(try String(
            contentsOf: projects.appendingPathComponent("Source.md"),
            encoding: .utf8
        ).contains("[Target](../Reference/Renamed.md)"))
        XCTAssertTrue(try String(
            contentsOf: reference.appendingPathComponent("Renamed.md"),
            encoding: .utf8
        ).contains("[Other](./Other.md)"))
        XCTAssertTrue(try String(
            contentsOf: projects.appendingPathComponent("Source.md"),
            encoding: .utf8
        ).contains("[Web](https://example.com)"))

        let renamedFolder = try await store.renameFolder(
            relativePath: "Reference",
            to: "Knowledge"
        )
        XCTAssertEqual(renamedFolder, "Knowledge")
        XCTAssertTrue(try String(
            contentsOf: projects.appendingPathComponent("Source.md"),
            encoding: .utf8
        ).contains("[Target](../Knowledge/Renamed.md)"))

        let batchMoved = try await store.moveMarkdownDocuments(
            relativePaths: ["Knowledge/Renamed.md", "Knowledge/Other.md"],
            toFolder: "Projects"
        )
        XCTAssertEqual(Set(batchMoved.map(\.relativePath)), Set([
            "Projects/Renamed.md",
            "Projects/Other.md",
        ]))
        XCTAssertTrue(try String(
            contentsOf: projects.appendingPathComponent("Source.md"),
            encoding: .utf8
        ).contains("[Target](./Renamed.md)"))
        XCTAssertTrue(try String(
            contentsOf: projects.appendingPathComponent("Renamed.md"),
            encoding: .utf8
        ).contains("[Other](./Other.md)"))
        XCTAssertTrue(try String(
            contentsOf: projects.appendingPathComponent("Other.md"),
            encoding: .utf8
        ).contains("[Target](./Renamed.md)"))
    }

    func testFindInNoteIndexesRenderedMarkdownQuotesAndTableCells() throws {
        let blocks = MarkdownRenderBlock.parse(
            "# Plan\n\n**Restore** this note, then restore it.\n\n> RESTORE quote\n\n| Item | Status |\n| --- | --- |\n| Restore | Ready |\n\n[Backup](Attachments/restore.txt)"
        )
        let matches = NoteFindIndex.matches(in: blocks, query: "restore")

        XCTAssertEqual(matches.count, 4)
        XCTAssertEqual(
            matches.map(\.location),
            [
                NoteFindLocation(blockIndex: 1, cellIndex: nil),
                NoteFindLocation(blockIndex: 1, cellIndex: nil),
                NoteFindLocation(blockIndex: 2, cellIndex: nil),
                NoteFindLocation(blockIndex: 3, cellIndex: 2)
            ]
        )
        XCTAssertEqual(matches.map(\.occurrence), [0, 1, 0, 0])
        XCTAssertEqual(NoteFindIndex.visibleText(for: "**Restore** this"), "Restore this")
        XCTAssertTrue(NoteFindIndex.matches(in: blocks, query: "   ").isEmpty)

        let highlighted = NoteFindIndex.highlightedText(
            for: "Restore and restore",
            query: "restore",
            location: NoteFindLocation(blockIndex: 0, cellIndex: nil),
            activeMatch: NoteFindMatch(
                location: NoteFindLocation(blockIndex: 0, cellIndex: nil),
                occurrence: 1
            )
        )
        let rendered = NSAttributedString(highlighted)
        XCTAssertNotNil(rendered.attribute(.backgroundColor, at: 0, effectiveRange: nil))
        XCTAssertEqual(
            rendered.attribute(.backgroundColor, at: 12, effectiveRange: nil) as? UIColor,
            UIColor.systemOrange
        )
    }

    func testMarkdownParagraphStylesAreNativeAndIdempotent() throws {
        let source = "Intro\n## Existing\n#tag stays\n"
        let existingRange = (source as NSString).range(of: "## Existing")
        let titleEdit = try XCTUnwrap(MarkdownParagraphEditing.styleEdit(
            in: source,
            selection: existingRange,
            style: .title
        ))
        let titled = (source as NSString).replacingCharacters(
            in: titleEdit.range,
            with: titleEdit.replacement
        )
        XCTAssertEqual(titled, "Intro\n# Existing\n#tag stays\n")

        let repeatedTitleEdit = try XCTUnwrap(MarkdownParagraphEditing.styleEdit(
            in: titled,
            selection: (titled as NSString).range(of: "# Existing"),
            style: .title
        ))
        XCTAssertEqual(repeatedTitleEdit.replacement, "# Existing\n")

        let bodyEdit = try XCTUnwrap(MarkdownParagraphEditing.styleEdit(
            in: titled,
            selection: (titled as NSString).range(of: "# Existing"),
            style: .body
        ))
        XCTAssertEqual(bodyEdit.replacement, "Existing\n")

        let multiple = "First\n### Second\n\n"
        let headingEdit = try XCTUnwrap(MarkdownParagraphEditing.styleEdit(
            in: multiple,
            selection: NSRange(location: 0, length: (multiple as NSString).length),
            style: .heading
        ))
        XCTAssertEqual(headingEdit.replacement, "## First\n## Second\n\n")

        let tagEdit = try XCTUnwrap(MarkdownParagraphEditing.styleEdit(
            in: "#tag stays",
            selection: NSRange(location: 0, length: 10),
            style: .body
        ))
        XCTAssertEqual(tagEdit.replacement, "#tag stays")
    }

    func testScannedDocumentCreatesPortableMultiPagePDF() throws {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 500))
        let first = renderer.image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 300, height: 500))
            UIColor.black.setFill()
            context.fill(CGRect(x: 30, y: 40, width: 240, height: 20))
        }
        let data = try ScannedDocumentPDF.data(for: [first, first])
        XCTAssertTrue(data.starts(with: Data("%PDF".utf8)))
        let provider = try XCTUnwrap(CGDataProvider(data: data as CFData))
        XCTAssertEqual(try XCTUnwrap(CGPDFDocument(provider)).numberOfPages, 2)
        XCTAssertThrowsError(try ScannedDocumentPDF.data(for: []))
        XCTAssertThrowsError(try ScannedDocumentPDF.data(for: [UIImage()])) { error in
            XCTAssertEqual(error as? ScannedDocumentPDF.Error, .invalidPage)
        }
    }

    @MainActor
    func testQuickCaptureAcceptsScannedDocumentAsPortableFile() async throws {
        let model = AppModel(
            bootstrapImmediately: false,
            restoreDraftImmediately: false
        )
        let page = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 500)).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 300, height: 500))
            UIColor.black.setFill()
            context.fill(CGRect(x: 30, y: 40, width: 240, height: 20))
        }

        let errorMessage = await model.attachScannedDocument([page, page])

        XCTAssertNil(errorMessage)
        XCTAssertTrue(model.draft.canSend)
        XCTAssertEqual(model.draft.attachments.count, 1)
        guard case .file(let data, let fileExtension, let baseName) = model.draft.attachments[0] else {
            return XCTFail("The scan should use the portable file attachment pipeline")
        }
        XCTAssertEqual(fileExtension, "pdf")
        XCTAssertEqual(baseName, "Scanned Document")
        XCTAssertTrue(data.starts(with: Data("%PDF".utf8)))
        let provider = try XCTUnwrap(CGDataProvider(data: data as CFData))
        XCTAssertEqual(try XCTUnwrap(CGPDFDocument(provider)).numberOfPages, 2)

        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let pending = try await MarkdownFileStore().preparePendingWrite(
            for: model.draft,
            root: root,
            now: Date(timeIntervalSince1970: 1_752_384_000)
        )
        XCTAssertEqual(pending.targetRelativePath, "Attachment Note.md")
        XCTAssertEqual(pending.attachments.count, 1)
        XCTAssertTrue(pending.attachments[0].relativePath.contains("/Scanned Document-"))
        XCTAssertTrue(pending.attachments[0].relativePath.hasSuffix(".pdf"))
        XCTAssertTrue(pending.markdownBlock.contains("[Scanned Document-"))
        XCTAssertTrue(pending.markdownBlock.contains("](Attachments/"))
        XCTAssertTrue(MarkdownTagSyntax.tags(in: pending.markdownBlock).contains("#附件"))
    }

    @MainActor
    func testQuickCaptureAcceptsGenericFileAndPreservesPortableName() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let sourceURL = root.appendingPathComponent("Launch Brief.v2.pdf")
        let sourceData = Data("portable quick-capture file".utf8)
        try sourceData.write(to: sourceURL, options: .atomic)
        let model = AppModel(
            bootstrapImmediately: false,
            restoreDraftImmediately: false
        )

        let errorMessage = await model.attachFile(sourceURL)

        XCTAssertNil(errorMessage)
        XCTAssertTrue(model.draft.canSend)
        XCTAssertEqual(model.draft.attachments.count, 1)
        guard case .file(let data, let fileExtension, let baseName) = model.draft.attachments[0] else {
            return XCTFail("The selected document should use the portable file attachment pipeline")
        }
        XCTAssertEqual(data, sourceData)
        XCTAssertEqual(fileExtension, "pdf")
        XCTAssertEqual(baseName, "Launch Brief.v2")
    }

    @MainActor
    func testQuickCaptureRejectsOversizedGenericFileWithoutChangingDraft() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let sourceURL = root.appendingPathComponent("Too Large.zip")
        try Data().write(to: sourceURL, options: .atomic)
        let file = try FileHandle(forWritingTo: sourceURL)
        try file.truncate(
            atOffset: UInt64(CaptureAttachmentPolicy.maximumFileBytes + 1)
        )
        try file.close()
        let model = AppModel(
            bootstrapImmediately: false,
            restoreDraftImmediately: false
        )

        let errorMessage = await model.attachFile(sourceURL)

        XCTAssertEqual(
            errorMessage,
            CaptureAttachmentError.tooLarge(
                maximumBytes: CaptureAttachmentPolicy.maximumFileBytes
            ).localizedDescription
        )
        XCTAssertTrue(model.draft.attachments.isEmpty)
        XCTAssertFalse(model.draft.canSend)
    }

    @MainActor
    func testMarkdownEditorPresentationKeepsSourceWhileRenderingSyntax() throws {
        let markdown = "# Heading\n\n- Bullet\n- [ ] Ship editor\n- [x] Keep Markdown\n\n**Bold** and `code` with [Link](https://example.com)"
        let view = MarkdownRichTextView()
        view.text = markdown

        MarkdownEditorPresentation.apply(to: view, displaysSource: false)
        XCTAssertEqual(view.text, markdown)
        let storage = try XCTUnwrap(view.textStorage)
        let source = markdown as NSString
        let headingMarker = source.range(of: "#")
        let headingText = source.range(of: "Heading")
        let boldText = source.range(of: "Bold")
        let linkText = source.range(of: "Link")
        let markerColor = try XCTUnwrap(storage.attribute(.foregroundColor, at: headingMarker.location, effectiveRange: nil) as? UIColor)
        XCTAssertEqual(markerColor.cgColor.alpha, 0, accuracy: 0.01)
        let headingFont = try XCTUnwrap(storage.attribute(.font, at: headingText.location, effectiveRange: nil) as? UIFont)
        let boldFont = try XCTUnwrap(storage.attribute(.font, at: boldText.location, effectiveRange: nil) as? UIFont)
        XCTAssertGreaterThan(headingFont.pointSize, 20)
        XCTAssertTrue(boldFont.fontDescriptor.symbolicTraits.contains(.traitBold))
        XCTAssertNotNil(storage.attribute(.underlineStyle, at: linkText.location, effectiveRange: nil))
        XCTAssertEqual(view.bulletMarkers.count, 1)
        XCTAssertEqual(view.checklistMarkers.map(\.checked), [false, true])
        let firstMarker = try XCTUnwrap(view.checklistMarkers.first)
        let toggled = try XCTUnwrap(MarkdownEditorPresentation.togglingChecklist(
            in: markdown,
            marker: firstMarker
        ))
        XCTAssertTrue(toggled.contains("- [x] Ship editor"))
        XCTAssertTrue(toggled.contains("- [x] Keep Markdown"))

        MarkdownEditorPresentation.apply(to: view, displaysSource: true)
        XCTAssertEqual(view.text, markdown)
        let sourceMarkerColor = try XCTUnwrap(storage.attribute(.foregroundColor, at: headingMarker.location, effectiveRange: nil) as? UIColor)
        XCTAssertGreaterThan(sourceMarkerColor.cgColor.alpha, 0.9)
        XCTAssertTrue(view.checklistMarkers.isEmpty)
        XCTAssertTrue(view.bulletMarkers.isEmpty)
    }

    @MainActor
    func testMarkdownEditorPresentationDefersWhileInputMethodHasMarkedText() throws {
        final class MarkedTextView: UITextView {
            var simulatedMarkedTextRange: UITextRange?

            override var markedTextRange: UITextRange? {
                simulatedMarkedTextRange
            }
        }

        let view = MarkedTextView()
        view.text = "draft"
        let start = try XCTUnwrap(view.position(from: view.beginningOfDocument, offset: 0))
        let end = try XCTUnwrap(view.position(from: start, offset: 5))
        view.simulatedMarkedTextRange = try XCTUnwrap(view.textRange(from: start, to: end))
        let sentinelFont = UIFont.systemFont(ofSize: 11, weight: .black)
        view.textStorage.setAttributes(
            [.font: sentinelFont, .foregroundColor: UIColor.systemPink],
            range: NSRange(location: 0, length: 5)
        )

        MarkdownEditorPresentation.apply(to: view, displaysSource: false)

        XCTAssertEqual(view.textStorage.attribute(.font, at: 0, effectiveRange: nil) as? UIFont, sentinelFont)
        XCTAssertEqual(
            view.textStorage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor,
            UIColor.systemPink
        )
    }

    func testMarkdownListsContinueWithNativeReturnSemantics() {
        XCTAssertEqual(
            MarkdownListEditing.returnEdit(
                in: "- Ship",
                selection: NSRange(location: 6, length: 0)
            ),
            MarkdownListEdit(
                range: NSRange(location: 6, length: 0),
                replacement: "\n- ",
                selection: NSRange(location: 9, length: 0)
            )
        )
        XCTAssertEqual(
            MarkdownListEditing.returnEdit(
                in: "  7) Review",
                selection: NSRange(location: 11, length: 0)
            )?.replacement,
            "\n  8) "
        )
        XCTAssertEqual(
            MarkdownListEditing.returnEdit(
                in: "- [x] Complete",
                selection: NSRange(location: 14, length: 0)
            )?.replacement,
            "\n- [ ] "
        )
    }

    func testListToolbarInsertsMarkersAtAnEmptyCaret() {
        XCTAssertEqual(
            MarkdownListEditing.prefixEdit(
                in: "Before\n\nAfter",
                selection: NSRange(location: 7, length: 0),
                prefix: "- "
            ),
            MarkdownListEdit(
                range: NSRange(location: 7, length: 1),
                replacement: "- \n",
                selection: NSRange(location: 9, length: 0)
            )
        )
        XCTAssertEqual(
            MarkdownListEditing.orderedEdit(
                in: "",
                selection: NSRange(location: 0, length: 0)
            ),
            MarkdownListEdit(
                range: NSRange(location: 0, length: 0),
                replacement: "1. ",
                selection: NSRange(location: 3, length: 0)
            )
        )
    }

    @MainActor
    func testNewListMarkersRenderImmediatelyAsRichEditorGlyphs() throws {
        let edit = try XCTUnwrap(
            MarkdownListEditing.prefixEdit(
                in: "",
                selection: NSRange(location: 0, length: 0),
                prefix: "- "
            )
        )
        let view = MarkdownRichTextView()
        view.text = edit.replacement
        view.selectedRange = edit.selection

        MarkdownEditorPresentation.apply(to: view, displaysSource: false)

        XCTAssertEqual(view.text, "- ")
        XCTAssertEqual(view.selectedRange, NSRange(location: 2, length: 0))
        XCTAssertEqual(view.bulletMarkers.map(\.range), [NSRange(location: 0, length: 2)])
    }

    func testReturnOnEmptyMarkdownListItemExitsList() {
        for markdown in ["- ", "- [ ] ", "12. "] {
            let length = (markdown as NSString).length
            XCTAssertEqual(
                MarkdownListEditing.returnEdit(
                    in: markdown,
                    selection: NSRange(location: length, length: 0)
                ),
                MarkdownListEdit(
                    range: NSRange(location: 0, length: length),
                    replacement: "",
                    selection: NSRange(location: 0, length: 0)
                )
            )
        }
    }

    func testBackspaceAtMarkdownListContentStartRemovesFormatting() {
        let markdown = "Intro\n- [ ] Item"
        XCTAssertEqual(
            MarkdownListEditing.backspaceEdit(
                in: markdown,
                deletionRange: NSRange(location: 11, length: 1)
            ),
            MarkdownListEdit(
                range: NSRange(location: 6, length: 6),
                replacement: "",
                selection: NSRange(location: 6, length: 0)
            )
        )
        XCTAssertNil(
            MarkdownListEditing.backspaceEdit(
                in: markdown,
                deletionRange: NSRange(location: 12, length: 1)
            )
        )
    }

    func testMarkdownListIndentationChangesOnlySelectedListLines() throws {
        let markdown = "- One\n1. Two\nBody"
        let indented = try XCTUnwrap(
            MarkdownListEditing.indentationEdit(
                in: markdown,
                selection: NSRange(location: 0, length: 12),
                direction: .increase
            )
        )
        XCTAssertEqual(indented.range, NSRange(location: 0, length: 13))
        XCTAssertEqual(indented.replacement, "  - One\n  1. Two\n")
        XCTAssertEqual(indented.selection, NSRange(location: 0, length: 17))

        let nested = indented.replacement + "Body"
        let outdented = try XCTUnwrap(
            MarkdownListEditing.indentationEdit(
                in: nested,
                selection: indented.selection,
                direction: .decrease
            )
        )
        XCTAssertEqual(outdented.replacement, "- One\n1. Two\n")
        XCTAssertNil(
            MarkdownListEditing.indentationEdit(
                in: markdown,
                selection: NSRange(location: 0, length: 12),
                direction: .decrease
            )
        )
    }

    func testLibrarySnapshotPublishesAndRefreshesListMetadata() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let noteURL = root.appendingPathComponent("Projects/Plan.md")
        try FileManager.default.createDirectory(
            at: noteURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try "# First Title\nInitial preview".write(to: noteURL, atomically: true, encoding: .utf8)

        let store = MarkdownFileStore()
        await store.configure(root: root)
        var snapshot = try await store.loadLibrarySnapshot()
        var note = try XCTUnwrap(snapshot.allFiles.first { $0.relativePath == "Projects/Plan.md" })
        XCTAssertEqual(note.title, "First Title")
        XCTAssertEqual(note.preview, "Initial preview")
        XCTAssertFalse(note.hasAttachments)

        try "# Updated Title\nUpdated preview\n![Photo](Attachments/photo.jpg)".write(
            to: noteURL,
            atomically: true,
            encoding: .utf8
        )
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(2)],
            ofItemAtPath: noteURL.path
        )
        snapshot = try await store.loadLibrarySnapshot()
        note = try XCTUnwrap(snapshot.allFiles.first { $0.relativePath == "Projects/Plan.md" })
        XCTAssertEqual(note.title, "Updated Title")
        XCTAssertEqual(note.preview, "Updated preview")
        XCTAssertTrue(note.hasAttachments)
        XCTAssertNotEqual(note.createdAt, .distantPast)
    }

    func testNoteListPresentationSortsAndBuildsDateSections() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-07-13T12:00:00Z"))
        let yesterday = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: now))
        let lastWeek = try XCTUnwrap(calendar.date(byAdding: .day, value: -5, to: now))
        let files = [
            RecentMarkdownFile(id: "B.md", relativePath: "B.md", title: "Beta", modifiedAt: yesterday),
            RecentMarkdownFile(id: "A.md", relativePath: "A.md", title: "Alpha", modifiedAt: now),
            RecentMarkdownFile(id: "C.md", relativePath: "C.md", title: "Charlie", modifiedAt: lastWeek),
        ]

        XCTAssertEqual(NoteListPresentation.sorted(files, by: .title).map(\.title), ["Alpha", "Beta", "Charlie"])
        XCTAssertEqual(
            NoteListPresentation.sorted(files, by: .title, direction: .reversed).map(\.title),
            ["Charlie", "Beta", "Alpha"]
        )
        XCTAssertEqual(
            NoteListPresentation.sorted(files, by: .modified, direction: .reversed).map(\.title),
            ["Charlie", "Beta", "Alpha"]
        )
        let sections = NoteListPresentation.sections(
            for: files,
            sortedBy: .modified,
            groupByDate: true,
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(sections.map(\.id), ["today", "yesterday", "previous-7"])
        XCTAssertEqual(sections.flatMap(\.files).map(\.title), ["Alpha", "Beta", "Charlie"])
        let reversedSections = NoteListPresentation.sections(
            for: files,
            sortedBy: .modified,
            direction: .reversed,
            groupByDate: true,
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(reversedSections.map(\.id), ["previous-7", "yesterday", "today"])
        XCTAssertEqual(reversedSections.flatMap(\.files).map(\.title), ["Charlie", "Beta", "Alpha"])
        XCTAssertEqual(
            NoteListPresentation.sections(for: files, sortedBy: .title, groupByDate: true).count,
            1
        )
    }

    func testNoteListPageWindowRevealsNotesInBoundedPages() {
        let ordinaryLibrary = Array(0..<300)
        XCTAssertEqual(
            NoteListPageWindow().visibleItems(from: ordinaryLibrary),
            ordinaryLibrary,
            "Libraries with at most 300 notes must show every entry immediately"
        )

        let notes = Array(0..<650)
        var window = NoteListPageWindow()

        XCTAssertEqual(window.visibleItems(from: notes), Array(0..<300))
        XCTAssertTrue(window.hasMore(totalCount: notes.count))

        window.revealNext(totalCount: notes.count)
        XCTAssertEqual(window.visibleItems(from: notes), Array(0..<600))

        window.revealNext(totalCount: notes.count)
        XCTAssertEqual(window.visibleItems(from: notes), notes)
        XCTAssertFalse(window.hasMore(totalCount: notes.count))

        window.reset()
        XCTAssertEqual(window.visibleItems(from: notes), Array(0..<300))
    }

    func testLibraryFileScopeFiltersSearchResultsAndDerivesNewNoteFolder() {
        let project = RecentMarkdownFile(
            id: "Projects/Plan.md",
            relativePath: "Projects/Plan.md",
            title: "Plan",
            modifiedAt: .now
        )
        let daily = RecentMarkdownFile(
            id: "Daily/2026-07-17.md",
            relativePath: "Daily/2026-07-17.md",
            title: "2026-07-17",
            modifiedAt: .now
        )
        let projectResult = MarkdownSearchResult(
            id: "file:\(project.relativePath)",
            title: project.title,
            context: "Launch plan",
            location: project.relativePath,
            score: 1,
            modifiedAt: project.modifiedAt,
            destination: .file(project)
        )
        let dailyResult = MarkdownSearchResult(
            id: "file:\(daily.relativePath)",
            title: daily.title,
            context: "Daily plan",
            location: daily.relativePath,
            score: 1,
            modifiedAt: daily.modifiedAt,
            destination: .file(daily)
        )
        let memo = MemoBlock(id: "memo", dateText: "10:00", body: "Inbox plan", tags: [])
        let memoResult = MarkdownSearchResult(
            id: "memo:memo",
            title: "Inbox plan",
            context: "Inbox plan",
            location: "Inbox",
            score: 1,
            modifiedAt: .now,
            destination: .memo(memo)
        )

        XCTAssertTrue(LibraryFileScope.all.contains(projectResult))
        XCTAssertTrue(LibraryFileScope.all.contains(memoResult))
        XCTAssertTrue(LibraryFileScope.pathPrefix("Daily/").contains(dailyResult))
        XCTAssertFalse(LibraryFileScope.pathPrefix("Daily/").contains(projectResult))
        XCTAssertFalse(LibraryFileScope.pathPrefix("Daily/").contains(memoResult))
        XCTAssertNil(LibraryFileScope.all.newNoteFolder)
        XCTAssertEqual(LibraryFileScope.pathPrefix("/Daily/").newNoteFolder, "Daily")
    }

    func testPerformanceMaximumAttachmentDraftPreparation() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)

        let store = MarkdownFileStore()
        await store.configure(root: root)
        let attachmentData = Data(count: 4 * 1_024 * 1_024)
        let draft = CaptureDraft(
            body: "Maximum attachment performance fixture",
            attachments: (0..<CaptureAttachmentPolicy.maximumAttachmentCount).map { _ in
                .audio(data: attachmentData, preferredExtension: "m4a")
            }
        )

        measureAsync(timeout: 20) {
            let pending = try await store.preparePendingWrite(for: draft, root: root)
            XCTAssertEqual(pending.attachments.count, CaptureAttachmentPolicy.maximumAttachmentCount)
        }
    }

    private func measureAsync(
        timeout: TimeInterval = 10,
        operation: @escaping () async throws -> Void
    ) {
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTClockMetric(), XCTMemoryMetric()], options: options) {
            let completed = DispatchSemaphore(value: 0)
            var operationError: Error?
            Task {
                do {
                    try await operation()
                } catch {
                    operationError = error
                }
                completed.signal()
            }
            let waitResult = completed.wait(timeout: .now() + timeout)
            XCTAssertEqual(waitResult, .success, "Asynchronous performance iteration timed out")
            if let operationError {
                XCTFail("Performance fixture failed: \(operationError)")
            }
        }
    }

    private func XCTAssertThrowsErrorAsync<T>(
        _ expression: @autoclosure () async throws -> T,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ errorHandler: (Error) -> Void
    ) async {
        do {
            _ = try await expression()
            XCTFail("Expected expression to throw", file: file, line: line)
        } catch {
            errorHandler(error)
        }
    }

    func testMacOSMudsnoteConflictCopyRecognitionAndRecoveryStem() {
        XCTAssertTrue(MarkdownFileStore.isConflictCopyPath("Work/Plan (Mudsnote Conflict).md"))
        XCTAssertTrue(MarkdownFileStore.isConflictCopyPath("Plan (Mudsnote Conflict 2).md"))
        XCTAssertEqual(
            MarkdownFileStore.recoveredConflictStem("Plan (Mudsnote Conflict)"),
            "Plan"
        )
        XCTAssertEqual(
            MarkdownFileStore.recoveredConflictStem("Plan (Mudsnote Conflict 2)"),
            "Plan"
        )
    }

    func testHomeTimelineEntryDateUsesCreatedBasisWhenSortedByCreated() {
        let created = Date(timeIntervalSince1970: 1_700_000_000)
        let modified = Date(timeIntervalSince1970: 1_800_000_000)
        let file = RecentMarkdownFile(
            id: "note.md",
            relativePath: "note.md",
            title: "Note",
            modifiedAt: modified,
            createdAt: created
        )
        let entry = HomeTimelineEntry.file(file)
        XCTAssertEqual(entry.date(for: NoteDateBasis.created), created)
        XCTAssertEqual(entry.date(for: NoteDateBasis.modified), modified)
    }

    func testSharedContractYAMLTagInteropAndInlineHexExclusion() throws {
        let added = try XCTUnwrap(MarkdownTagSyntax.adding("design", to: "# Title\n\nBody\n"))
        XCTAssertTrue(added.contains("  - design\n"))
        XCTAssertFalse(added.contains("  - #design"))

        let legacyMarkdown = "---\ntags:\n  - #legacy\n  - modern\n---\n\n# Note\n"
        XCTAssertEqual(MarkdownTagSyntax.tags(in: legacyMarkdown), ["#legacy", "#modern"])

        let hexAndNumeric = "Color #ff00aa and issue #123 with #valid-tag."
        let extracted = MarkdownTagSyntax.extractingInlineTags(from: hexAndNumeric)
        XCTAssertEqual(extracted.tags, ["#valid-tag"])
        XCTAssertTrue(extracted.body.contains("#ff00aa"))
        XCTAssertTrue(extracted.body.contains("#123"))
    }

    func testSubfolderNoteUsesRelativeAttachmentLinkAndPreviewNormalizesIt() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let projects = root.appendingPathComponent("Projects/Sub", isDirectory: true)
        try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)
        let noteURL = projects.appendingPathComponent("Design.md")
        let initialMarkdown = "# Design\n\nInitial body.\n"
        try initialMarkdown.write(to: noteURL, atomically: true, encoding: .utf8)

        let store = MarkdownFileStore()
        await store.configure(root: root)
        let pngData = try XCTUnwrap(Data(base64Encoded: Self.onePixelPNG))
        let updated = try await store.attachToMarkdownDocument(
            relativePath: "Projects/Sub/Design.md",
            markdown: initialMarkdown,
            expectedMarkdown: initialMarkdown,
            attachment: try CaptureAttachment.validatedImage(data: pngData, suggestedExtension: "png"),
            now: Date(timeIntervalSince1970: 1_752_393_600)
        )

        XCTAssertTrue(updated.markdown.contains("![Image](../../Attachments/"))
        let parsedAttachment = MarkdownRenderBlock.parse(updated.markdown)
            .compactMap { block -> MarkdownAttachmentLine? in
                guard case .line(let line) = block else { return nil }
                return MarkdownAttachmentLine(line)
            }
            .first
        let line = try XCTUnwrap(parsedAttachment)
        XCTAssertTrue(line.path.hasPrefix("Attachments/"))

        let preview = try await store.prepareAttachmentPreview(relativePath: "../../\(line.path)")
        XCTAssertEqual(preview.relativePath, line.path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: preview.url.path))
    }

    func testQuickCapturePreservesTruncatedFirstLineAndWritesYAMLFrontMatterTags() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let store = MarkdownFileStore()
        await store.configure(root: root)

        let longURLFirstLine = "https://example.com/articles/deep-dive-into-cross-platform-markdown-sync-contracts-2026"
        let draft = CaptureDraft(
            body: "\(longURLFirstLine)\nFollow-up notes.",
            tags: "#research #sync",
            target: .folder(nil)
        )
        let created = try await store.createCapturedMarkdown(from: draft, root: root)
        let saved = try String(
            contentsOf: root.appendingPathComponent(created.relativePath),
            encoding: .utf8
        )
        XCTAssertTrue(saved.contains("  - research"))
        XCTAssertTrue(saved.contains("  - sync"))
        XCTAssertTrue(saved.contains(longURLFirstLine))
        XCTAssertTrue(saved.contains("Follow-up notes."))
    }

    @MainActor
    func testNotePDFExporterStripsYAMLFrontMatter() throws {
        let markdown = """
        ---
        tags:
          - secret-yaml-marker
        ---

        # Quarterly Plan

        Visible paragraph content.
        """
        let exported = try NotePDFExporter.export(
            title: "Quarterly Plan",
            markdown: markdown,
            modifiedAt: Date(timeIntervalSince1970: 1_750_000_000)
        )
        defer { try? FileManager.default.removeItem(at: exported.url) }
        let pdf = try XCTUnwrap(PDFDocument(url: exported.url))
        let text = pdf.string ?? ""
        XCTAssertTrue(text.contains("Quarterly Plan"))
        XCTAssertTrue(text.contains("Visible paragraph content."))
        XCTAssertFalse(text.contains("secret-yaml-marker"))
    }

    func testCaptureFolderPreferencesResetsDefaultBackToRoot() throws {
        let suiteName = "mudsnote.ios.prefs.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("Projects", isDirectory: true),
            withIntermediateDirectories: true
        )
        let prefs = CaptureFolderPreferences(defaults: defaults)
        prefs.setDefaultFolder("Projects", libraryRoot: root)
        XCTAssertEqual(prefs.resolveDefaultFolder(libraryRoot: root), "Projects")

        prefs.setDefaultFolder(nil, libraryRoot: root)
        XCTAssertNil(prefs.resolveDefaultFolder(libraryRoot: root))
    }

    func testPendingWriteQueueSerializesConcurrentReplaysWithoutDuplicateExecution() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let queue = PendingWriteQueue(root: root)
        try await queue.load()

        let item = PendingWrite(
            id: UUID(),
            createdAt: .now,
            targetRelativePath: "Concurrent.md",
            markdownBlock: "Body",
            attachments: []
        )
        try await queue.enqueue(item)

        let counter = LockedCounter()
        async let first = queue.replay { _ in
            try await Task.sleep(for: .milliseconds(40))
            counter.increment()
        }
        async let second = queue.replay { _ in
            try await Task.sleep(for: .milliseconds(40))
            counter.increment()
        }
        let (r1, r2) = try await (first, second)
        XCTAssertEqual(counter.value, 1)
        XCTAssertEqual(r1.replayedCount + r2.replayedCount, 1)
    }

    func testMarkdownNoteLinkRewritingSkipsFrontMatterCodeAndEscapedLinks() {
        let markdown = """
        ---
        ref: "[Old](./Old.md)"
        ---

        Real link: [Target](./Old.md)
        Inline code: `[Code](./Old.md)`
        Escaped: \\[Escaped](./Old.md)

        ```markdown
        [Fenced](./Old.md)
        ```
        """
        let rewritten = MarkdownNoteLink.rewritingLinks(
            in: markdown,
            sourceBefore: "Source.md",
            sourceAfter: "Source.md",
            movedTargetBefore: "Old.md",
            movedTargetAfter: "New.md"
        )
        XCTAssertTrue(rewritten.contains(#"ref: "[Old](./Old.md)""#))
        XCTAssertTrue(rewritten.contains("Real link: [Target](./New.md)"))
        XCTAssertTrue(rewritten.contains("Inline code: `[Code](./Old.md)`"))
        XCTAssertTrue(rewritten.contains(#"Escaped: \[Escaped](./Old.md)"#))
        XCTAssertTrue(rewritten.contains("[Fenced](./Old.md)"))
    }

    func testTagSelectionFilterCyclesCaseInsensitively() {
        var filter = TagSelectionFilter()
        filter.cycle("#Work")
        XCTAssertEqual(filter.state(for: "#work"), .included)
        filter.cycle("#work")
        XCTAssertEqual(filter.state(for: "#WORK"), .excluded)
        XCTAssertTrue(filter.included.isEmpty)
        filter.cycle("#WORK")
        XCTAssertEqual(filter.state(for: "#Work"), .inactive)
        XCTAssertTrue(filter.isEmpty)
    }

    @MainActor
    func testMarkdownEditorPresentationPreservesSnakeCaseUnderscores() {
        let textView = MarkdownRichTextView()
        textView.text = "Use my_variable_name and _italic_ text."
        MarkdownEditorPresentation.apply(to: textView, displaysSource: false)

        let nsText = textView.textStorage.string as NSString
        let snakeRange = nsText.range(of: "variable")
        let snakeFont = textView.textStorage.attribute(.font, at: snakeRange.location, effectiveRange: nil) as? UIFont
        XCTAssertFalse(snakeFont?.fontDescriptor.symbolicTraits.contains(.traitItalic) ?? false)

        let italicRange = nsText.range(of: "italic")
        let italicFont = textView.textStorage.attribute(.font, at: italicRange.location, effectiveRange: nil) as? UIFont
        XCTAssertTrue(italicFont?.fontDescriptor.symbolicTraits.contains(.traitItalic) ?? false)
    }

    func testParseWithRangesTracksAccurateUTF16OffsetsWithCRLF() {
        let markdown = "First line\r\nSecond line\r\nThird line"
        let blocks = MarkdownRenderBlock.parseWithRanges(markdown)
        XCTAssertEqual(blocks.count, 3)
        let ns = markdown as NSString
        XCTAssertEqual(ns.substring(with: blocks[0].range), "First line")
        XCTAssertEqual(ns.substring(with: blocks[1].range), "Second line")
        XCTAssertEqual(ns.substring(with: blocks[2].range), "Third line")
    }

    func testNestedAttachmentsFolderIsExcludedAndVideoPreviewLimitIs50MB() {
        let tree = LibraryFolderNode.makeTree(
            directoryPaths: ["Projects", "Projects/Attachments", "Projects/Specs", "Attachments"],
            files: []
        )
        let allPaths = tree.map(\.relativePath) + tree.flatMap(\.children).map(\.relativePath)
        XCTAssertEqual(allPaths, ["Projects", "Projects/Specs"])
        XCTAssertEqual(
            CaptureAttachmentPolicy.maximumPreviewBytes(forPathExtension: "mov"),
            CaptureAttachmentPolicy.maximumVideoBytes
        )
        XCTAssertEqual(
            CaptureAttachmentPolicy.maximumPreviewBytes(forPathExtension: "pdf"),
            CaptureAttachmentPolicy.maximumFileBytes
        )
    }

    func testNoteCardDisplayTextDeduplicatesMatchingFirstLine() {
        XCTAssertEqual(
            NoteCardDisplayText.deduplicatedPreview(title: "Plan", preview: "Plan."),
            ""
        )
        XCTAssertEqual(
            NoteCardDisplayText.deduplicatedPreview(title: "今天复盘", preview: "今天复盘。\n补充第二行内容"),
            "补充第二行内容"
        )
        XCTAssertEqual(
            NoteCardDisplayText.deduplicatedPreview(
                title: "UI Lifecycle",
                preview: "Restore this note end to end."
            ),
            "Restore this note end to end."
        )
    }

    func testMarkdownChecklistToggleFlipsTargetItemWhileSkippingCodeFences() {
        let source = """
        ---
        tags: [work]
        ---

        # Sprint

        ```markdown
        - [ ] Ignored inside fence
        ```

        - [ ] First real task
        - [x] **Second** task
        """
        let toggledFirst = MarkdownChecklistToggle.toggling(itemAt: 0, in: source)
        XCTAssertNotNil(toggledFirst)
        XCTAssertTrue(toggledFirst?.contains("- [ ] Ignored inside fence") == true)
        XCTAssertTrue(toggledFirst?.contains("- [x] First real task") == true)
        XCTAssertTrue(toggledFirst?.contains("- [x] **Second** task") == true)

        let toggledSecond = MarkdownChecklistToggle.toggling(itemAt: 1, in: source)
        XCTAssertTrue(toggledSecond?.contains("- [ ] First real task") == true)
        XCTAssertTrue(toggledSecond?.contains("- [ ] **Second** task") == true)
        XCTAssertNil(MarkdownChecklistToggle.toggling(itemAt: 2, in: source))
    }

    func testDailyReviewSelectorSkipsTodayAndPrioritizesOnThisDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 10))!
        let todayFile = RecentMarkdownFile(
            id: "today.md",
            relativePath: "today.md",
            title: "Today",
            modifiedAt: now,
            createdAt: now
        )
        XCTAssertNil(DailyReviewSelector.pick(from: [todayFile], now: now, calendar: calendar))

        let lastWeek = calendar.date(byAdding: .day, value: -10, to: now)!
        let lastYearSameDay = calendar.date(from: DateComponents(year: 2025, month: 12, day: 13, hour: 9))!
        let weekFile = RecentMarkdownFile(
            id: "week.md",
            relativePath: "week.md",
            title: "Last Week",
            modifiedAt: lastWeek,
            createdAt: lastWeek
        )
        let anniversaryFile = RecentMarkdownFile(
            id: "anniversary.md",
            relativePath: "anniversary.md",
            title: "Last Year",
            modifiedAt: lastYearSameDay,
            createdAt: lastYearSameDay
        )

        let pick = DailyReviewSelector.pick(
            from: [todayFile, weekFile, anniversaryFile],
            now: now,
            calendar: calendar,
            shuffleOffset: 0
        )
        XCTAssertEqual(pick?.file.id, "anniversary.md")
        XCTAssertEqual(pick?.isOnThisDay, true)

        let shuffled = DailyReviewSelector.pick(
            from: [todayFile, weekFile, anniversaryFile],
            now: now,
            calendar: calendar,
            shuffleOffset: 1
        )
        XCTAssertNotNil(shuffled)
        XCTAssertNotEqual(shuffled?.file.id, "today.md")
    }

    func testReaderPresentationPolicyRemembersDetentAndExpandsLongNotes() {
        XCTAssertEqual(
            ReaderPresentationPolicy.initialDetent(
                isEditing: false,
                isNew: false,
                contentLength: 200,
                forcesFull: false
            ),
            .medium
        )
        XCTAssertEqual(
            ReaderPresentationPolicy.initialDetent(
                isEditing: false,
                isNew: false,
                contentLength: 1500,
                forcesFull: false
            ),
            .large
        )
        XCTAssertEqual(
            ReaderPresentationPolicy.detentAfterFinishingEdit(previousDetent: .large),
            .large
        )
        XCTAssertEqual(
            ReaderPresentationPolicy.detentAfterFinishingEdit(previousDetent: .medium),
            .medium
        )
    }

    @MainActor
    func testAppModelBatchTaggingAndLegacyMemoConversion() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        try "# Note One\n\nBody one.\n".write(
            to: root.appendingPathComponent("Note One.md"),
            atomically: true,
            encoding: .utf8
        )
        try "# Inbox\n\n## 2026-12-01 09:30\n\nLegacy inbox memo body\n".write(
            to: root.appendingPathComponent("Inbox.md"),
            atomically: true,
            encoding: .utf8
        )

        let suiteName = "MudsnoteBatchAndMemoTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let access = FolderAccessService(defaults: defaults)
        try access.persistFolder(root)
        let model = AppModel(
            bootstrapImmediately: false,
            folderAccess: access,
            restoreDraftImmediately: false,
            defaults: defaults
        )
        await model.bootstrap()

        guard let noteOne = model.libraryFiles.first(where: { $0.relativePath == "Note One.md" }) else {
            return XCTFail("Expected Note One.md in library")
        }
        let tagged = await model.addTag("#focus", toFiles: [noteOne])
        XCTAssertTrue(tagged)
        let updatedOne = model.libraryFiles.first(where: { $0.relativePath == "Note One.md" })
        XCTAssertEqual(updatedOne?.tags, ["#focus"])

        let legacyCount = await model.refreshLegacyInboxMemoCount()
        XCTAssertEqual(legacyCount, 1)
        let convertedCount = await model.convertAllInboxMemosToNotes()
        XCTAssertEqual(convertedCount, 1)
        let remainingLegacy = await model.refreshLegacyInboxMemoCount()
        XCTAssertEqual(remainingLegacy, 0)
        XCTAssertTrue(
            model.libraryFiles.contains(where: {
                $0.relativePath != "Inbox.md"
                    && ($0.preview.contains("Legacy inbox memo body")
                        || $0.title.contains("Legacy inbox memo body"))
            })
        )
    }

    func testRewritingLinksRelocatesAttachmentsAcrossFolderDepths() {
        let markdown = """
        # Plan

        ![Hero](../Attachments/2026/hero%20photo.png)
        [Spec](../Attachments/2026/spec.pdf "PDF")
        [Remote](https://example.com/a.png)

        ```markdown
        ![Code](../Attachments/2026/code.png)
        ```
        """
        let deeper = MarkdownNoteLink.rewritingLinks(
            in: markdown,
            sourceBefore: "Work/Plan.md",
            sourceAfter: "Work/Sub/Plan.md",
            movedPaths: ["Work/Plan.md": "Work/Sub/Plan.md"]
        )
        XCTAssertTrue(deeper.contains("![Hero](../../Attachments/2026/hero%20photo.png)"))
        XCTAssertTrue(deeper.contains(#"[Spec](../../Attachments/2026/spec.pdf "PDF")"#))
        XCTAssertTrue(deeper.contains("[Remote](https://example.com/a.png)"))
        XCTAssertTrue(deeper.contains("![Code](../Attachments/2026/code.png)"))

        let atRoot = MarkdownNoteLink.rewritingLinks(
            in: deeper,
            sourceBefore: "Work/Sub/Plan.md",
            sourceAfter: "Plan.md",
            movedPaths: ["Work/Sub/Plan.md": "Plan.md"]
        )
        XCTAssertTrue(atRoot.contains("![Hero](Attachments/2026/hero%20photo.png)"))
        XCTAssertTrue(atRoot.contains(#"[Spec](Attachments/2026/spec.pdf "PDF")"#))
    }

    func testPreparePendingWriteInSubfolderUsesRelativeAttachmentsAndFrontMatterTags() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        let subfolder = root.appendingPathComponent("Work/Sub", isDirectory: true)
        try FileManager.default.createDirectory(at: subfolder, withIntermediateDirectories: true)

        let png = try XCTUnwrap(Data(base64Encoded: Self.onePixelPNG))
        let draft = CaptureDraft(
            body: "Pending Parity Note\n\nBody text",
            tags: "#roadmap #ios",
            target: .folder("Work/Sub"),
            attachments: [.image(data: png, preferredExtension: "png")]
        )
        let store = MarkdownFileStore()
        await store.configure(root: root)
        let pending = try await store.preparePendingWrite(
            for: draft,
            root: root,
            now: Date(timeIntervalSince1970: 1_752_384_000)
        )

        XCTAssertEqual(pending.targetRelativePath, "Work/Sub/Pending Parity Note.md")
        XCTAssertTrue(pending.markdownBlock.hasPrefix("---\n"))
        XCTAssertTrue(pending.markdownBlock.contains("](../../Attachments/"))
        XCTAssertEqual(
            Set(MarkdownTagSyntax.tags(in: pending.markdownBlock)),
            Set(["#roadmap", "#ios", "#图片"])
        )
    }

    func testLoadPinnedPathsPrefersNewerVaultMetadataManifestAndSavePreservesFolderMetadata() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        try "# Alpha\n".write(to: root.appendingPathComponent("Alpha.md"), atomically: true, encoding: .utf8)
        try "# Beta\n".write(to: root.appendingPathComponent("Beta.md"), atomically: true, encoding: .utf8)

        let olderPins = try JSONEncoder().encode(["Alpha.md"])
        let pinsURL = root.appendingPathComponent(".mudsnote/pins.json")
        try olderPins.write(to: pinsURL, options: .atomic)
        let pastDate = Date().addingTimeInterval(-120)
        try FileManager.default.setAttributes([.modificationDate: pastDate], ofItemAtPath: pinsURL.path)

        let newerManifest = VaultMetadataManifest(
            updatedAt: Date(),
            pinnedRelativePaths: ["Beta.md"],
            folderOrder: ["Projects", "Areas"],
            folderIcons: ["Projects": "hammer"]
        )
        try VaultMetadataManifest.save(newerManifest, in: root)

        let store = MarkdownFileStore()
        await store.configure(root: root)
        let snapshot = try await store.loadLibrarySnapshot()
        XCTAssertEqual(snapshot.allFiles.filter(\.isPinned).map(\.relativePath), ["Beta.md"])

        try await store.setPinned(true, relativePath: "Alpha.md")
        let updatedManifest = try XCTUnwrap(VaultMetadataManifest.load(in: root))
        XCTAssertEqual(Set(updatedManifest.pinnedRelativePaths), Set(["Alpha.md", "Beta.md"]))
        XCTAssertEqual(updatedManifest.folderOrder, ["Projects", "Areas"])
        XCTAssertEqual(updatedManifest.folderIcons["Projects"], "hammer")
    }

    func testMarkdownTitleBodyProjectionPreservesTrailingNewlinesAndEmptyTitleSlot() {
        let initial = MarkdownTitleBodyProjection("# Hello\n\nLine 1")
        XCTAssertEqual(initial.title, "Hello")
        XCTAssertEqual(initial.body, "Line 1")

        let afterReturn = initial.replacing(title: initial.title, body: "Line 1\n\n")
        let reparsed = MarkdownTitleBodyProjection(afterReturn)
        XCTAssertEqual(reparsed.title, "Hello")
        XCTAssertEqual(reparsed.body, "Line 1\n\n")

        let clearedTitleMarkdown = reparsed.replacing(title: "", body: reparsed.body)
        let clearedProjection = MarkdownTitleBodyProjection(clearedTitleMarkdown)
        XCTAssertEqual(clearedProjection.title, "")
        XCTAssertEqual(clearedProjection.body, "Line 1\n\n")
    }

    func testMarkdownExtensionParitySupportsDotMarkdownNotes() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        try "# Long Extension\n\nSee [Other](./Other.markdown)\n".write(
            to: root.appendingPathComponent("Primary.markdown"),
            atomically: true,
            encoding: .utf8
        )
        try "# Other\n\nBody\n".write(
            to: root.appendingPathComponent("Other.markdown"),
            atomically: true,
            encoding: .utf8
        )

        let store = MarkdownFileStore()
        await store.configure(root: root)
        let snapshot = try await store.loadLibrarySnapshot()
        XCTAssertEqual(
            Set(snapshot.allFiles.map(\.relativePath)),
            Set(["Primary.markdown", "Other.markdown"])
        )
        XCTAssertEqual(
            MarkdownNoteLink.destinations(in: "See [Other](./Other.markdown)", from: "Primary.markdown"),
            ["Other.markdown"]
        )
        let loaded = try await store.loadMarkdownDocument(relativePath: "Primary.markdown")
        XCTAssertTrue(loaded.markdown.contains("Long Extension"))
        try await store.setPinned(true, relativePath: "Primary.markdown")
        let renamed = try await store.renameMarkdownDocument(relativePath: "Primary.markdown", to: "Renamed")
        XCTAssertEqual(renamed.relativePath, "Renamed.markdown")
    }

    func testTagSelectionFilterExcludeOnlyMatchesUntaggedNotes() {
        var filter = TagSelectionFilter()
        XCTAssertFalse(filter.matches(tags: []))

        filter.cycle("#archive") // included
        filter.cycle("#archive") // excluded
        XCTAssertEqual(filter.state(for: "#archive"), .excluded)
        XCTAssertTrue(filter.matches(tags: []))
        XCTAssertTrue(filter.matches(tags: ["#work"]))
        XCTAssertFalse(filter.matches(tags: ["#archive"]))
    }

    @MainActor
    func testMarkdownEditorPresentationSupportsAlternateChecklistsMasksFencedCodeAndSkipsImages() {
        let markdown = """
        * [ ] Star item
        + [x] Plus item
        ![Photo](Attachments/2026/a.png)

        ```swift
        // # Not a heading
        let a = **not bold**
        - [ ] not checklist
        ```
        """
        let checklists = MarkdownEditorPresentation.checklists(in: markdown)
        XCTAssertEqual(checklists.count, 2)
        XCTAssertFalse(checklists[0].checked)
        XCTAssertTrue(checklists[1].checked)

        let textView = MarkdownRichTextView()
        textView.text = markdown
        MarkdownEditorPresentation.apply(to: textView, displaysSource: false)

        let nsText = textView.textStorage.string as NSString
        let photoRange = nsText.range(of: "Photo")
        let photoColor = textView.textStorage.attribute(.foregroundColor, at: photoRange.location, effectiveRange: nil) as? UIColor
        XCTAssertNotEqual(photoColor, MudsnoteColors.linkAccentUIColor)

        let fencedBoldRange = nsText.range(of: "**not bold**")
        let openingAsteriskColor = textView.textStorage.attribute(.foregroundColor, at: fencedBoldRange.location, effectiveRange: nil) as? UIColor
        XCTAssertNotEqual(openingAsteriskColor, UIColor.clear)
    }

    func testSearchFindsShortCJKTermsAndPrunesDeletedNotesFromSQLiteFTS() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FolderInitializer.initialize(root)
        try "# 茶记\n\n今日泡龙井设计稿。\n".write(
            to: root.appendingPathComponent("Tea.md"),
            atomically: true,
            encoding: .utf8
        )
        let store = MarkdownFileStore()
        await store.configure(root: root)
        _ = try await store.loadLibrarySnapshot()

        let oneCharHits = try await store.search(query: "茶")
        XCTAssertEqual(oneCharHits.map(\.id), ["file:Tea.md"])
        let twoCharHits = try await store.search(query: "设计")
        XCTAssertEqual(twoCharHits.map(\.id), ["file:Tea.md"])

        try await store.trashMarkdownDocument(relativePath: "Tea.md")
        let afterTrash = try await store.search(query: "设计")
        XCTAssertTrue(afterTrash.isEmpty)
    }

    private func temporaryRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MudsnoteCompanionTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private static let onePixelPNG =
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
}

private final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    func increment() {
        lock.lock()
        count += 1
        lock.unlock()
    }

    func reset() {
        lock.lock()
        count = 0
        lock.unlock()
    }
}

private final class DirectoryWriteFilePresenterProbe: NSObject, NSFilePresenter,
    @unchecked Sendable
{
    let presentedItemURL: URL?
    let presentedItemOperationQueue: OperationQueue
    private let counter = LockedCounter()

    init(url: URL) {
        presentedItemURL = url
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        presentedItemOperationQueue = queue
    }

    var relinquishCount: Int {
        counter.value
    }

    func relinquishPresentedItem(toWriter writer: @escaping ((() -> Void)?) -> Void) {
        counter.increment()
        writer({})
    }
}

private actor StubAttachmentTextRecognizer: AttachmentTextRecognizing {
    private let text: String
    private var calls = 0

    init(text: String) {
        self.text = text
    }

    func recognizeText(at url: URL) async throws -> String {
        calls += 1
        return text
    }

    func callCount() -> Int { calls }
}
