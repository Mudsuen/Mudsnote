import SwiftUI

enum ReaderPresentationPolicy {
    static let longNoteAutoExpandThreshold = 1200

    static func detents(isEditing: Bool) -> Set<PresentationDetent> {
        isEditing ? [.large] : [.medium, .large]
    }

    static func initialDetent(
        isEditing: Bool,
        isNew: Bool,
        contentLength: Int,
        forcesFull: Bool
    ) -> PresentationDetent {
        if forcesFull || isEditing || isNew || contentLength >= longNoteAutoExpandThreshold {
            return .large
        }
        return .medium
    }

    static func detentAfterFinishingEdit(
        previousDetent: PresentationDetent
    ) -> PresentationDetent {
        previousDetent
    }
}

struct RootView: View {
    @EnvironmentObject private var appModel: AppModel
    @State private var isFolderImporterPresented = false
    @State private var captureDetent: PresentationDetent = .medium
    @State private var readerDetent: PresentationDetent = .medium
    @State private var readerDetentBeforeEditing: PresentationDetent = .medium
    @State private var isReaderEditing = false

    private var usesFullReaderForUITests: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-ui-testing-full-reader")
        #else
        false
        #endif
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            MudsnoteColors.canvas.ignoresSafeArea()

            Group {
                switch appModel.folderStatus {
                case .loading:
                    ProgressView("Opening Mnote…")
                        .tint(MudsnoteColors.primary)
                        .foregroundStyle(MudsnoteColors.muted)
                case .missing:
                    OnboardingFolderView {
                        isFolderImporterPresented = true
                    }
                case .ready:
                    tabShell
                case .error(let message):
                    FolderErrorView(
                        message: message,
                        chooseFolder: { isFolderImporterPresented = true },
                        forgetFolder: { appModel.forgetFolderAndChooseAgain() }
                    )
                }
            }

            if isHalfReaderPresented {
                MudsnoteColors.panel
                    .frame(height: 72)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .onTapGesture {
                        appModel.selectedMemo = nil
                        appModel.selectedDocument = nil
                    }
                    .accessibilityElement()
                    .accessibilityLabel("Close note")
                    .accessibilityIdentifier("note-reader-background-dismiss")
            }

            if let toast = appModel.statusToast {
                StatusToastView(toast: toast)
                    .padding(.horizontal, MudsnoteSpacing.safeHorizontal)
                    .padding(.bottom, 96)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: toast.id) {
                        try? await Task.sleep(for: .seconds(2))
                        if appModel.statusToast?.id == toast.id {
                            appModel.statusToast = nil
                        }
                    }
            }
        }
        .fileImporter(
            isPresented: $isFolderImporterPresented,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                appModel.selectFolder(url)
            }
        }
        .sheet(isPresented: $appModel.isCapturePresented) {
            CaptureConsoleView(initialRoute: appModel.captureRoute)
                .presentationDetents([.medium, .large], selection: $captureDetent)
                .presentationDragIndicator(.visible)
                .presentationBackground(MudsnoteColors.panel.opacity(0.96))
        }
        .onChange(of: appModel.isCapturePresented) { _, presented in
            if presented {
                captureDetent = .medium
            }
        }
        .sheet(item: $appModel.selectedMemo) { memo in
            MarkdownPreviewView(
                memo: memo,
                startsEditing: appModel.noteOpenMode == .edit,
                requestEditing: expandReaderForEditing,
                editingChanged: updateReaderEditing
            )
                .presentationDetents(readerDetents, selection: $readerDetent)
                .presentationContentInteraction(.scrolls)
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .presentationDragIndicator(.visible)
                .presentationBackground {
                    MudsnoteReaderSheetBackground()
                }
        }
        .sheet(item: $appModel.selectedDocument) { document in
            MarkdownPreviewView(
                document: document,
                startsEditing: appModel.noteOpenMode == .edit,
                requestEditing: expandReaderForEditing,
                editingChanged: updateReaderEditing
            )
                .presentationDetents(readerDetents, selection: $readerDetent)
                .presentationContentInteraction(.scrolls)
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .presentationDragIndicator(.visible)
                .presentationBackground {
                    MudsnoteReaderSheetBackground()
                }
        }
        .onChange(of: appModel.selectedMemo?.id) { _, id in
            if let memo = appModel.selectedMemo, id != nil {
                let initial = ReaderPresentationPolicy.initialDetent(
                    isEditing: appModel.noteOpenMode == .edit,
                    isNew: false,
                    contentLength: memo.body.count,
                    forcesFull: usesFullReaderForUITests
                )
                readerDetent = initial
                readerDetentBeforeEditing = initial
                appModel.isReaderExpanded = readerDetent == .large
            } else {
                appModel.noteOpenMode = .read
                appModel.isReaderExpanded = false
                isReaderEditing = false
                readerDetentBeforeEditing = .medium
            }
        }
        .onChange(of: appModel.selectedDocument?.id) { _, id in
            if let document = appModel.selectedDocument, id != nil {
                let initial = ReaderPresentationPolicy.initialDetent(
                    isEditing: appModel.noteOpenMode == .edit,
                    isNew: document.isNew,
                    contentLength: document.markdown.count,
                    forcesFull: usesFullReaderForUITests
                )
                readerDetent = initial
                readerDetentBeforeEditing = initial
                appModel.isReaderExpanded = readerDetent == .large
            } else {
                appModel.noteOpenMode = .read
                appModel.isReaderExpanded = false
                isReaderEditing = false
                readerDetentBeforeEditing = .medium
            }
        }
        .onChange(of: readerDetent) { _, detent in
            appModel.isReaderExpanded = detent == .large
            if !isReaderEditing {
                readerDetentBeforeEditing = detent
            }
        }
    }

    private var tabShell: some View {
        LibraryHomeView {
            isFolderImporterPresented = true
        }
    }

    private var isHalfReaderPresented: Bool {
        !appModel.isReaderExpanded
            && (appModel.selectedMemo != nil || appModel.selectedDocument != nil)
    }

    private var readerDetents: Set<PresentationDetent> {
        // Select the final height before the sheet starts presenting. Waiting
        // for the editor's onAppear makes UIKit retarget the opening animation.
        ReaderPresentationPolicy.detents(
            isEditing: isReaderEditing || appModel.noteOpenMode == .edit
                || appModel.selectedDocument?.isNew == true
        )
    }

    private func expandReaderForEditing() {
        if !isReaderEditing {
            readerDetentBeforeEditing = readerDetent
        }
        appModel.noteOpenMode = .edit
        readerDetent = .large
        appModel.isReaderExpanded = true
    }

    private func updateReaderEditing(_ isEditing: Bool) {
        let wasEditing = isReaderEditing
        isReaderEditing = isEditing
        if isEditing {
            if !wasEditing {
                readerDetentBeforeEditing = readerDetent
            }
            expandReaderForEditing()
        } else if appModel.selectedMemo != nil || appModel.selectedDocument != nil {
            appModel.noteOpenMode = .read
            let restored = ReaderPresentationPolicy.detentAfterFinishingEdit(
                previousDetent: readerDetentBeforeEditing
            )
            readerDetent = restored
            appModel.isReaderExpanded = restored == .large
        }
    }
}
