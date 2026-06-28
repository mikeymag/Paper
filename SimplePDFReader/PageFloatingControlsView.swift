//
//  PageFloatingControlsView.swift
//  SimplePDFReader
//

import SwiftUI

struct PageFloatingControlsView: View {
    let currentPageNumber: Int
    let totalPageCount: Int
    let jumpToPage: (Int) -> Void
    let jumpToBottomPage: () -> Void

    @State private var isHovered: Bool = false
    @State private var isEditingPageNumber: Bool = false
    @State private var pageInputText: String = ""

    @FocusState private var isPageInputFocused: Bool

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Rectangle()
                .fill(Color.clear)
                .contentShape(Rectangle())

            if isHovered || isEditingPageNumber {
                pageIndicatorView
                    .padding(.trailing, 18)
                    .padding(.bottom, 18)

                bottomJumpView
                    .padding(.trailing, 28)
                    .padding(.bottom, 64)
            }
        }
        .frame(width: 190, height: 140)
        .onHover { hovering in
            isHovered = hovering
        }
        .zIndex(10)
    }

    private var pageIndicatorView: some View {
        HStack(spacing: 4) {
            if isEditingPageNumber {
                TextField("", text: $pageInputText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14, weight: .medium, design: .default))
                    .frame(width: 42)
                    .multilineTextAlignment(.center)
                    .focused($isPageInputFocused)
                    .onSubmit {
                        confirmPageJump()
                    }
                    .onChange(of: isPageInputFocused) { _, focused in
                        if !focused && isEditingPageNumber {
                            cancelPageEditing()
                        }
                    }
            } else {
                Text("\(currentPageNumber)")
                    .font(.system(size: 14, weight: .medium, design: .default))
                    .foregroundColor(.primary)
                    .padding(.horizontal, 3)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        beginPageEditing()
                    }
            }

            Text("/")
                .font(.system(size: 14, weight: .medium, design: .default))
                .foregroundColor(.primary)

            Text("\(totalPageCount)")
                .font(.system(size: 14, weight: .medium, design: .default))
                .foregroundColor(.primary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.gray.opacity(0.22))
        )
    }

    private var bottomJumpView: some View {
        Button {
            jumpToBottomPage()
        } label: {
            Image(systemName: "arrow.down.to.line")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(Color.gray.opacity(0.62))
                .frame(width: 29, height: 29)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func beginPageEditing() {
        pageInputText = ""
        isEditingPageNumber = true

        DispatchQueue.main.async {
            isPageInputFocused = true
        }
    }

    private func cancelPageEditing() {
        isEditingPageNumber = false
        pageInputText = ""
    }

    private func confirmPageJump() {
        let trimmed = pageInputText.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let targetPage = Int(trimmed),
              targetPage >= 1,
              targetPage <= totalPageCount else {
            cancelPageEditing()
            return
        }

        jumpToPage(targetPage)

        isEditingPageNumber = false
        pageInputText = ""
        isPageInputFocused = false
    }
}
