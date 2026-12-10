//
//  ReaderSidebarView.swift
//  Paper
//

import SwiftUI
import UniformTypeIdentifiers
import AppKit

enum ReaderSidebarMode: Equatable {
    case bookmarks
    case favorites
}

enum ReaderFavoriteKind: CaseIterable {
    case pages, regions
    var title: String { self == .pages ? "页面收藏" : "套索收藏" }
}

struct PDFBookmarkItem: Identifiable {
    let id = UUID()
    let numberPath: [Int]
    let title: String
    let pageNumber: Int
    let level: Int

    var displayNumber: String {
        numberPath.map(String.init).joined(separator: ".") + "."
    }
}

struct PDFPageFavorite: Identifiable, Equatable, Codable {
    let id: UUID
    var pageNumber: Int
    var title: String

    init(id: UUID = UUID(), pageNumber: Int, title: String) {
        self.id = id
        self.pageNumber = pageNumber
        self.title = title
    }
}

private struct FavoriteDeleteMenuState {
    let favoriteID: UUID
    let location: CGPoint
}

struct ReaderSidebarView: View {
    @Binding var selectedMode: ReaderSidebarMode
    @Binding var selectedFavoriteKind: ReaderFavoriteKind
    @ObservedObject var regionLibrary: RegionFavoriteLibrary
    let documentURL: URL?
    let bookmarks: [PDFBookmarkItem]
    @Binding var favorites: [PDFPageFavorite]
    let currentPageNumber: Int
    let totalPageCount: Int
    let dismissEditingSignal: Int
    let onFavoritesChanged: () -> Void
    let jumpToPage: (Int) -> Void

    @State private var editingFavoriteID: UUID?
    @State private var editingFavoriteTitle = ""
    @State private var draggingFavoriteID: UUID?
    @State private var deleteMenuState: FavoriteDeleteMenuState?
    @FocusState private var focusedFavoriteID: UUID?

    var body: some View {
        VStack(spacing: 0) {
            modeSelector

            Divider()

            if selectedMode == .bookmarks {
                bookmarkList
            } else {
                VStack(spacing: 0) {
                    ForEach(ReaderFavoriteKind.allCases, id: \.self) { kind in
                        Button {
                            finishFavoriteRename()
                            deleteMenuState = nil
                            selectedFavoriteKind = kind
                        } label: {
                            HStack {
                                Text(kind.title).font(.system(size: 13, weight: selectedFavoriteKind == kind ? .medium : .regular))
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, minHeight: 29)
                            .background(selectedFavoriteKind == kind ? Color.gray.opacity(0.16) : Color.clear)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    Divider()
                }
                if selectedFavoriteKind == .pages { favoriteList }
                else { RegionFavoritesView(library: regionLibrary, documentURL: documentURL, dismissSignal: dismissEditingSignal) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.gray.opacity(0.08))
        .onChange(of: dismissEditingSignal) { _, _ in
            deleteMenuState = nil
            finishFavoriteRename()
        }
        .onChange(of: focusedFavoriteID) { _, newValue in
            if newValue == nil {
                finishFavoriteRename()
            }
        }
    }

    private var modeSelector: some View {
        HStack(spacing: 0) {
            sidebarModeButton(mode: .bookmarks) {
                BookmarkSidebarIcon()
                    .stroke(selectedMode == .bookmarks ? Color.primary.opacity(0.82) : Color.primary.opacity(0.48), lineWidth: 1.6)
                    .frame(width: 15, height: 18)
            }

            sidebarModeButton(mode: .favorites) {
                FavoriteSidebarIcon()
                    .fill(selectedMode == .favorites ? Color.primary.opacity(0.82) : Color.primary.opacity(0.48))
                    .frame(width: 18, height: 18)
            }
        }
        .frame(height: 34)
    }

    private func sidebarModeButton<Icon: View>(
        mode: ReaderSidebarMode,
        @ViewBuilder icon: () -> Icon
    ) -> some View {
        Button {
            selectedMode = mode
            finishFavoriteRename()
            deleteMenuState = nil
        } label: {
            ZStack {
                Rectangle()
                    .fill(selectedMode == mode ? Color.gray.opacity(0.22) : Color.clear)

                icon()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var bookmarkList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(bookmarks) { bookmark in
                    Button {
                        jumpToPage(bookmark.pageNumber)
                    } label: {
                        HStack(spacing: 5) {
                            Text(bookmark.displayNumber)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(.secondary)

                            Text(bookmark.title)
                                .font(.system(size: 14))
                                .foregroundColor(.primary.opacity(0.82))
                                .lineLimit(1)

                            Spacer(minLength: 0)
                        }
                        .padding(.leading, CGFloat(bookmark.level) * 14 + 10)
                        .padding(.trailing, 8)
                        .frame(height: 30)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 6)
        }
    }

    private var favoriteList: some View {
        VStack(spacing: 0) {
            Button {
                addCurrentPageFavorite()
            } label: {
                HStack {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.primary.opacity(0.65))
                    Spacer()
                }
                .padding(.horizontal, 12)
                .frame(height: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(currentPageNumber < 1 || totalPageCount < 1)

            Divider()

            GeometryReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(favorites) { favorite in
                                favoriteRow(for: favorite)
                                    .zIndex(deleteMenuState?.favoriteID == favorite.id ? 100 : 0)
                                    .onDrag {
                                        draggingFavoriteID = favorite.id
                                        return NSItemProvider(object: favorite.id.uuidString as NSString)
                                    }
                                    .onDrop(
                                        of: [.plainText],
                                        delegate: FavoriteDropDelegate(
                                            target: favorite,
                                            favorites: $favorites,
                                            draggingFavoriteID: $draggingFavoriteID,
                                            onFavoritesChanged: onFavoritesChanged
                                        )
                                    )
                            }
                        }
                        .padding(.top, 6)

                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        finishFavoriteRename()
                        deleteMenuState = nil
                    }
                }
            }
        }
    }

    private func favoriteRow(for favorite: PDFPageFavorite) -> some View {
        HStack(spacing: 7) {
            if editingFavoriteID == favorite.id {
                TextField("", text: $editingFavoriteTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .focused($focusedFavoriteID, equals: favorite.id)
                    .onSubmit {
                        finishFavoriteRename()
                    }
            } else {
                Text(favorite.title)
                    .font(.system(size: 14))
                    .foregroundColor(.primary.opacity(0.82))
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Text("\(favorite.pageNumber)")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 10)
        .frame(height: 31)
        .contentShape(Rectangle())
        .onTapGesture {
            deleteMenuState = nil
            if editingFavoriteID == nil {
                jumpToPage(favorite.pageNumber)
            } else if editingFavoriteID != favorite.id {
                finishFavoriteRename()
                jumpToPage(favorite.pageNumber)
            }
        }
        .onTapGesture(count: 2) {
            deleteMenuState = nil
            beginFavoriteRename(favorite)
        }
        .overlay {
            RightClickCatcher { location in
                finishFavoriteRename()
                deleteMenuState = FavoriteDeleteMenuState(
                    favoriteID: favorite.id,
                    location: location
                )
            }
        }
        .overlay(alignment: .topLeading) {
            if let deleteMenuState,
               deleteMenuState.favoriteID == favorite.id {
                Text("删除")
                    .font(.system(size: 13))
                    .foregroundColor(.primary.opacity(0.82))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .fill(Color(nsColor: .windowBackgroundColor))
                            .shadow(color: .black.opacity(0.14), radius: 5, y: 2)
                    )
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                    .highPriorityGesture(
                        TapGesture().onEnded {
                            deleteFavorite(id: favorite.id)
                        }
                    )
                    .offset(
                        x: deleteMenuState.location.x - 12,
                        y: deleteMenuState.location.y - 4
                    )
                    .zIndex(10)
            }
        }
    }

    private func addCurrentPageFavorite() {
        guard currentPageNumber >= 1,
              currentPageNumber <= totalPageCount else {
            return
        }

        let favorite = PDFPageFavorite(
            pageNumber: currentPageNumber,
            title: "第\(currentPageNumber)页"
        )

        if let insertIndex = favorites.firstIndex(where: { $0.pageNumber > currentPageNumber }) {
            favorites.insert(favorite, at: insertIndex)
        } else {
            favorites.append(favorite)
        }

        beginFavoriteRename(favorite)
        onFavoritesChanged()
    }

    private func beginFavoriteRename(_ favorite: PDFPageFavorite) {
        editingFavoriteID = favorite.id
        editingFavoriteTitle = favorite.title
        focusedFavoriteID = favorite.id
    }

    private func finishFavoriteRename() {
        guard let editingFavoriteID else {
            return
        }

        let trimmedTitle = editingFavoriteTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if let index = favorites.firstIndex(where: { $0.id == editingFavoriteID }),
           !trimmedTitle.isEmpty,
           favorites[index].title != trimmedTitle {
            favorites[index].title = trimmedTitle
            onFavoritesChanged()
        }

        self.editingFavoriteID = nil
        editingFavoriteTitle = ""
        focusedFavoriteID = nil
    }

    private func deleteFavorite(id favoriteID: UUID) {
        favorites.removeAll { $0.id == favoriteID }
        onFavoritesChanged()
        deleteMenuState = nil
        if editingFavoriteID == favoriteID {
            editingFavoriteID = nil
            editingFavoriteTitle = ""
            focusedFavoriteID = nil
        }
    }
}

private struct FavoriteDropDelegate: DropDelegate {
    let target: PDFPageFavorite
    @Binding var favorites: [PDFPageFavorite]
    @Binding var draggingFavoriteID: UUID?
    let onFavoritesChanged: () -> Void

    func dropEntered(info: DropInfo) {
        guard let draggingFavoriteID,
              draggingFavoriteID != target.id,
              let fromIndex = favorites.firstIndex(where: { $0.id == draggingFavoriteID }),
              let toIndex = favorites.firstIndex(where: { $0.id == target.id }) else {
            return
        }

        withAnimation(.easeOut(duration: 0.12)) {
            let moved = favorites.remove(at: fromIndex)
            favorites.insert(moved, at: toIndex)
        }
        onFavoritesChanged()
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingFavoriteID = nil
        return true
    }
}

private struct RightClickCatcher: NSViewRepresentable {
    let onRightClick: (CGPoint) -> Void

    func makeNSView(context: Context) -> RightClickCatchingView {
        let view = RightClickCatchingView()
        view.onRightClick = onRightClick
        return view
    }

    func updateNSView(_ nsView: RightClickCatchingView, context: Context) {
        nsView.onRightClick = onRightClick
    }
}

private final class RightClickCatchingView: NSView {
    var onRightClick: ((CGPoint) -> Void)?

    override func hitTest(_ point: NSPoint) -> NSView? {
        NSApp.currentEvent?.type == .rightMouseDown ? self : nil
    }

    override func rightMouseDown(with event: NSEvent) {
        let location = convert(event.locationInWindow, from: nil)
        onRightClick?(location)
    }
}

private struct BookmarkSidebarIcon: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.18, y: rect.minY + rect.height * 0.08))
        path.addLine(to: CGPoint(x: rect.maxX - rect.width * 0.18, y: rect.minY + rect.height * 0.08))
        path.addLine(to: CGPoint(x: rect.maxX - rect.width * 0.18, y: rect.maxY - rect.height * 0.08))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - rect.height * 0.28))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.18, y: rect.maxY - rect.height * 0.08))
        path.closeSubpath()
        return path
    }
}

private struct FavoriteSidebarIcon: Shape {
    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outerRadius = min(rect.width, rect.height) * 0.48
        let innerRadius = outerRadius * 0.43
        var path = Path()

        for index in 0..<10 {
            let angle = CGFloat(index) * .pi / 5 - .pi / 2
            let radius = index.isMultiple(of: 2) ? outerRadius : innerRadius
            let point = CGPoint(
                x: center.x + cos(angle) * radius,
                y: center.y + sin(angle) * radius
            )
            if index == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }

        path.closeSubpath()
        return path
    }
}
