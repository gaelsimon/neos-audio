import Foundation

extension SearchViewModel {
    /// Nothing to show because the search failed, which an answer with no items is not.
    var searchFailed: Bool {
        guard !isSearching, filteredServiceSIDs.isEmpty else { return false }
        let targets = targetServiceSIDs
        return failedKeys.contains { key in
            targets.contains(key.sid) && (selectedCategoryFilter == nil || selectedCategoryFilter == key.scid)
        }
    }

    func retrySearch() {
        onQueryChanged(query)
    }
}
