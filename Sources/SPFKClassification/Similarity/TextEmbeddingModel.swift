// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import CoreML
import Foundation
import SPFKSearch

/// A model's half that embeds described phrases, and the token input it was trained on.
public struct TextEmbeddingModel: Sendable, Hashable {
    /// How the tokenizer file is read and applied.
    public enum Tokenizer: Sendable, Hashable {
        /// Gemma's: spaces as U+2581, byte fallback.
        case gemma
        /// RoBERTa's and GPT-2's: text split by GPT-2's pattern, each piece's UTF-8 bytes merged.
        case byteLevelBPE
    }

    /// What is done to typed text before it is tokenized.
    public enum Cleaning: Sendable, Hashable {
        case none
        /// open_clip's `canonicalize`, as ``CanonicalTextCleaning``.
        case canonical
    }

    /// Equal to the media half's, since the two share one vector space.
    public let id: SimilarityProviderID

    /// The `.mlpackage`'s name inside the model folder, without its extension.
    public let packageName: String

    /// The tokenizer's file inside the model folder.
    public let tokenizerFileName: String
    public let tokenizer: Tokenizer
    public let cleaning: Cleaning

    /// The number of ids the model takes; longer text is cut, shorter text padded.
    public let contextLength: Int
    /// Put before the text's ids, when the model takes one.
    public let startID: Int32?
    public let endID: Int32
    public let padID: Int32

    public let dimension: Int

    /// Where ``TextEmbedder`` runs the model unless told otherwise.
    public let computeUnits: MLComputeUnits

    let inputName: String
    /// The input marking the ids that are not padding, when the model takes one.
    let attentionMaskName: String?
    let outputName: String

    /// SigLIP 2 base, `ViT-B-16-SigLIP2` `webli`, converted to 16-bit, with Gemma's tokenizer.
    ///
    /// On the CPU: the text half does not compile for the Neural Engine, and on the GPU it loads
    /// several times slower and holds its weights a second time.
    public static let siglip2 = TextEmbeddingModel(
        id: ImageEmbeddingModel.siglip2.id,
        packageName: "siglip2_b16-text-fp16",
        tokenizerFileName: "tokenizer.json",
        tokenizer: .gemma,
        cleaning: .canonical,
        contextLength: 64,
        startID: nil,
        endID: 1,
        padID: 0,
        dimension: 768,
        computeUnits: .cpuOnly,
        inputName: "input_ids",
        attentionMaskName: nil,
        outputName: "embedding"
    )

    /// CLAP `laion/larger_clap_general`'s text half, converted to 16-bit, with RoBERTa's tokenizer.
    ///
    /// On the CPU: a load takes milliseconds there, against about 2 s on the Neural Engine (where a
    /// phrase is also five times slower) and 1 s on the GPU, which keeps its memory after a release.
    public static let clap = TextEmbeddingModel(
        id: AudioEmbeddingModel.clap.id,
        packageName: "clap-text-fp16",
        tokenizerFileName: "tokenizer.json",
        tokenizer: .byteLevelBPE,
        cleaning: .none,
        contextLength: 64,
        startID: 0,
        endID: 2,
        padID: 1,
        dimension: 512,
        computeUnits: .cpuOnly,
        inputName: "input_ids",
        attentionMaskName: "attention_mask",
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

    /// Reads this model's tokenizer file from `folder`. Takes a fraction of a second, so call it
    /// off the main actor.
    public func loadTokenizer(in folder: URL) throws -> any TextTokenizer {
        let url = tokenizerURL(in: folder)

        switch tokenizer {
        case .gemma: return try GemmaTokenizer(contentsOf: url)
        case .byteLevelBPE: return try ByteLevelBPETokenizer(contentsOf: url)
        }
    }

    /// The model's input for `text`: its cleaned text's ids, cut to leave room for the start and
    /// end ids, then padded.
    public func inputIDs(for text: String, tokenizer: some TextTokenizer) -> [Int32] {
        padded(tokenIDs(for: text, tokenizer: tokenizer))
    }

    func inputIDs(forCleaned text: String, tokenizer: some TextTokenizer) -> [Int32] {
        padded(tokenIDs(forCleaned: text, tokenizer: tokenizer))
    }

    /// The ids before padding, start and end ids included.
    func tokenIDs(for text: String, tokenizer: some TextTokenizer) -> [Int32] {
        switch cleaning {
        case .none: tokenIDs(forCleaned: text, tokenizer: tokenizer)
        case .canonical: tokenIDs(forCleaned: CanonicalTextCleaning.clean(text), tokenizer: tokenizer)
        }
    }

    func tokenIDs(forCleaned text: String, tokenizer: some TextTokenizer) -> [Int32] {
        var ids: [Int32] = startID.map { [$0] } ?? []
        ids.append(contentsOf: tokenizer.encode(text).prefix(contextLength - ids.count - 1))
        ids.append(endID)
        return ids
    }

    func padded(_ ids: [Int32]) -> [Int32] {
        ids + repeatElement(padID, count: contextLength - ids.count)
    }
}
