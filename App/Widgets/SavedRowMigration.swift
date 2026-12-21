//
//  SavedRowMigration.swift
//  Touchbar Customizations
//
//  An earlier test build could save the row completely empty, and NSTouchBar then kept
//  showing it empty and ignored the default items (#14). Once, at launch, a saved empty
//  row is removed so the defaults apply. A row emptied on purpose afterwards stays empty.
//

import Foundation

enum SavedRowMigration {

	/// Set once the check has run; never cleared.
	static let doneKey = "savedRowMigrationDone"

	static func run(in store: PreferencesStoring) {
		guard store.object(forKey: doneKey) as? Bool != true else {
			return
		}
		if let items = RowBudget.savedRow(in: store), items.isEmpty {
			store.removeObject(forKey: RowBudget.savedRowKey)
		}
		store.set(true, forKey: doneKey)
	}
}
