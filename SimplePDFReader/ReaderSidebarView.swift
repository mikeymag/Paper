//
//  ReaderSidebarView.swift
//  SimplePDFReader
//

import SwiftUI
import UniformTypeIdentifiers

enum ReaderSidebarMode: Equatable {
    case bookmarks
    case favorites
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

struct ReaderSidebarView: View {
    @Binding var selectedMode: ReaderSidebarMode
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
    @FocusState private var focusedFavoriteID: UUID?

    var body: some View {
        VStack(spacing: 0) {
            modeSelector

            Divider()

            if selectedMode == .bookmarks {
                bookmarkList
            } else {
                favoriteList
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.gray.opacity(0.08))
        .onChange(of: dismissEditingSignal) { _, _ in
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

            ZStack(alignment: .topLeading) {
                Rectangle()
                    .fill(Color.white.opacity(0.001))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        finishFavoriteRename()
                    }

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(favorites) { favorite in
                            favoriteRow(for: favorite)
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
            if editingFavoriteID == nil {
                jumpToPage(favorite.pageNumber)
            } else if editingFavoriteID != favorite.id {
                finishFavoriteRename()
                jumpToPage(favorite.pageNumber)
            }
        }
        .onTapGesture(count: 2) {
            beginFavoriteRename(favorite)
        }
        .contextMenu {
            Button("删除") {
                deleteFavorite(favorite)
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

    private func deleteFavorite(_ favorite: PDFPageFavorite) {
        favorites.removeAll { $0.id == favorite.id }
        onFavoritesChanged()
        if editingFavoriteID == favorite.id {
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
