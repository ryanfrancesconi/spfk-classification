// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation
import SPFKSearch

/// An image model's half that embeds described phrases, and the token input it was trained on.
public struct TextEmbeddingModel: Sendable, Hashable {
    /// Equal to the image half's, since the two share one vector space.
    public let id: SimilarityProviderID

    /// The `.mlpackage`'s name inside the model folder, without its extension.
    public let packageName: String

    /// The tokenizer's file inside the model folder.
    public let tokenizerFileName: String

    /// The number of ids the model takes; longer text is cut, shorter text padded.
    public let contextLength: Int
    public let padID: Int32
    public let endID: Int32

    public let dimension: Int

    let inputName: String
    let outputName: String

    /// SigLIP 2 base, `ViT-B-16-SigLIP2` `webli`, converted to 16-bit, with Gemma's tokenizer.
    public static let siglip2 = TextEmbeddingModel(
        id: ImageEmbeddingModel.siglip2.id,
        packageName: "siglip2_b16-text-fp16",
        tokenizerFileName: "tokenizer.json",
        contextLength: 64,
        padID: 0,
        endID: 1,
        dimension: 768,
        inputName: "input_ids",
        outputName: "embedding"
    )

    /// The package inside `folder`.
    public func packageURL(in folder: URL) -> URL {
        folder.appendingPathComponent(packageName + ".mlpackage", isDirectory: true)
    }

    /// The tokenizer file inside `folder`.
    public func tokenizerURL(in folder: URL) -> URL {
        folder.appendingPathComponent(tokenizerFileName, isDirectory: false)
    }

    /// Whether `folder` holds this model's package and tokenizer file. Says nothing about their
    /// checksums, which are the installer's.
    public func isInstalled(in folder: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: packageURL(in: folder).path, isDirectory: &isDirectory)
            && isDirectory.boolValue
            && FileManager.default.fileExists(atPath: tokenizerURL(in: folder).path)
    }

    /// The model's input for `text`: its cleaned text's ids, cut to leave room for the end id, then padded.
    public func inputIDs(for text: String, tokenizer: GemmaTokenizer) -> [Int32] {
        inputIDs(forCleaned: CanonicalTextCleaning.clean(text), tokenizer: tokenizer)
    }

    func inputIDs(forCleaned text: String, tokenizer: GemmaTokenizer) -> [Int32] {
        var ids = Array(tokenizer.encode(text).prefix(contextLength - 1))
        ids.append(endID)
        ids.append(contentsOf: repeatElement(padID, count: contextLength - ids.count))
        return ids
    }
}
