// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation

/// Turns text into a text model's token ids.
public protocol TextTokenizer: Sendable {
    /// `text`'s ids, with no start or end id and no limit on their number.
    func encode(_ text: String) -> [Int32]
}
