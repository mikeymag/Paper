//
//  ReadingPositionStore.swift
//  SimplePDFReader
//

import Foundation

struct ReadingPositionStore {
    private let defaults: UserDefaults
    private let storageKey = "PDFReadingPositions"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func identifier(for url: URL) -> String {
        url.standardizedFileURL.path
    }

    func pageNumber(for identifier: String, maxPageCount: Int) -> Int? {
        guard maxPageCount > 0,
              let positions = defaults.dictionary(forKey: storageKey) as? [String: Int],
              let savedPageNumber = positions[identifier] else {
            return nil
        }

        return min(max(savedPageNumber, 1), maxPageCount)
    }

    func save(pageNumber: Int, for identifier: String, maxPageCount: Int) {
        guard maxPageCount > 0 else {
            return
        }

        let clampedPageNumber = min(max(pageNumber, 1), maxPageCount)
        var positions = defaults.dictionary(forKey: storageKey) as? [String: Int] ?? [:]
        positions[identifier] = clampedPageNumber
        defaults.set(positions, forKey: storageKey)
    }
}
