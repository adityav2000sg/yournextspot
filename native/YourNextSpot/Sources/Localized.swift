import Foundation

/// The translation of a word we keep in English because it's stored, compared or sent ("Date night", a cuisine, a
/// country's list name): look it up as it's shown, never as it's saved. Words with no translation show as they are.
func loc(_ s: String) -> String { Bundle.main.localizedString(forKey: s, value: s, table: nil) }

/// A city as it's shown: Singapore is "Singapur" in Spanish, wherever it's named. Its own table (Cities.xcstrings), so
/// Nice in France or Split in Croatia never turns into the word. A city that isn't in it shows as it's saved.
func locCity(_ s: String) -> String { Bundle.main.localizedString(forKey: s, value: s, table: "Cities") }
