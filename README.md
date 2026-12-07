# SPFKClassification

[![Version](https://img.shields.io/github/v/tag/ryanfrancesconi/spfk-classification)](https://github.com/ryanfrancesconi/spfk-classification/tags)
[![Swift](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fryanfrancesconi%2Fspfk-classification%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/ryanfrancesconi/spfk-classification)
[![Platforms](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fryanfrancesconi%2Fspfk-classification%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/ryanfrancesconi/spfk-classification)

Classifies the content of sound, images and video into identifiers with confidences, for use as
keywords. Sound uses Apple's [SoundAnalysis](https://developer.apple.com/documentation/soundanalysis),
and images and video use [Vision](https://developer.apple.com/documentation/vision).

It also embeds sound, pictures and typed phrases as vectors for similarity search, through Core ML
models the caller installs in a folder (CLAP for sound, SigLIP 2 for pictures), with the models'
own tokenizers and input preparation reproduced in Swift.

## Features

- Sound and image classification, with the built-in classifier or a custom Core ML model
- List every identifier a built-in classifier can produce
- Video classification by sampling still frames, keeping the highest confidence per identifier
- Keyword cleanup: letter case, underscores, duplicates and sorting (`OrganizeKeywordsOptions`)

## Concurrency

Swift 6 language mode with strict concurrency checking. Vision's `perform` blocks its thread, so
each image or frame classification waits for a `BlockingCallLimiter` slot. Cancelling the calling
task cancels a sound analysis in progress and throws `CancellationError`; image, video and embedding
work checks for cancellation between steps. The embedders are actors that load their model on first
use or on `load()`, and share that one load across overlapping calls.

## Notes

- Video sampling has no cap on frame count. Each sampled frame is a full classification.

## About

Spongefork is the personal software projects of musician and developer [Ryan Francesconi](https://spongefork.com). Dedicated to creative sound manipulation, his first application, Spongefork, was released in 1999 for macOS 8. From 2026, Spongefork returns as his software container for more musical experimentation. In addition to [software releases](https://spongefork.com/shadowtag/), open source components can be found on his [GitHub page](https://github.com/ryanfrancesconi).
