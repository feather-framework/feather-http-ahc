# Feather HTTP - Async HTTP Client (AHC)

Async HTTP Client (AHC)-based implementation for the Feather HTTP API package.

[
    ![Release: 1.0.0-beta.1](https://img.shields.io/badge/Release-1.0.0--beta.1-F05138)
](https://github.com/feather-framework/feather-http-ahc/releases/tag/1.0.0-beta.1)

## Features

- Basic request representation API surface
- Designed for modern Swift concurrency
- Extensible executor protocol with per-request options
- Response helpers for status, headers, text, JSON, and streaming bodies
- Unit tests with code coverage support

## Requirements

![Swift 6.1+](https://img.shields.io/badge/Swift-6%2E1%2B-F05138)
![Platforms: Linux, macOS, iOS, tvOS, watchOS, visionOS](https://img.shields.io/badge/Platforms-Linux_%7C_macOS_%7C_iOS_%7C_tvOS_%7C_watchOS_%7C_visionOS-F05138)

- Swift 6.1+
- Platforms:
  - Linux
  - macOS 15+
  - iOS 18+
  - tvOS 18+
  - watchOS 11+
  - visionOS 2+

## Installation

Use Swift Package Manager; add the dependency to your `Package.swift` file:

```swift
.package(url: "https://github.com/feather-framework/feather-http-ahc", exact: "1.0.0-beta.1"),
```

Then add `FeatherHTTP` to your target dependencies:

```swift
.product(name: "FeatherHTTPAsyncHTTPClient", package: "feather-http-ahc"),
```

## Usage

[
    ![DocC API documentation](https://img.shields.io/badge/DocC-API_documentation-F05138)
](https://feather-framework.github.io/feather-http/)

API documentation is available at the following link. Refer to the mock objects in the Tests directory if you want to build a custom runner or executor implementation.

> [!WARNING]
> This repository is a work in progress, things can break until it reaches v1.0.0.

## Executor implementations

The following Swift executor implementations are available:

- [URLSession](https://github.com/feather-framework/feather-http-ahc-urlsession)
- [Vapor Testing](https://github.com/feather-framework/feather-http-ahc-vapor-testing)
- [Hummingbird Testing](https://github.com/feather-framework/feather-http-ahc-hummingbird-testing)

## Development

- Build: `swift build`
- Test:
  - local: `make test`
  - using Docker: `make docker-test`
- Format: `make format`
- Check: `make check`

## Contributing

[Pull requests](https://github.com/feather-framework/feather-http-ahc/pulls) are welcome. Please keep changes focused and include tests for new logic.
