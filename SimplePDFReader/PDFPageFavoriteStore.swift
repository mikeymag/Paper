//
//  PDFPageFavoriteStore.swift
//  SimplePDFReader
//

import Foundation

struct PDFPageFavoriteStore {
    private let defaults: UserDefaults
    private let storageKey = "PDFPageFavorites"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func favorites(for identifier: String, maxPageCount: Int) -> [PDFPageFavorite] {
        guard maxPageCount > 0,
              let storedFavorites = storedFavorites(),
              let data = storedFavorites[identifier],
              let favorites = try? JSONDecoder().decode([PDFPageFavorite].self, from: data) else {
            return []
        }

        return favorites.filter { favorite in
            favorite.pageNumber >= 1 && favorite.pageNumber <= maxPageCount
        }
    }

    func save(favorites: [PDFPageFavorite], for identifier: String, maxPageCount: Int) {
        guard maxPageCount > 0 else {
            return
        }

        let validFavorites = favorites.filter { favorite in
            favorite.pageNumber >= 1 && favorite.pageNumber <= maxPageCount
        }

        var storedFavorites = storedFavorites() ?? [:]
        if validFavorites.isEmpty {
            storedFavorites.removeValue(forKey: identifier)
        } else if let data = try? JSONEncoder().encode(validFavorites) {
            storedFavorites[identifier] = data
        }

        defaults.set(storedFavorites, forKey: storageKey)
    }

    private func storedFavorites() -> [String: Data]? {
        defaults.dictionary(forKey: storageKey) as? [String: Data]
    }
}
