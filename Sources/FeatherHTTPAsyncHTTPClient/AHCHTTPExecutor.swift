import AsyncHTTPClient
import FeatherHTTP
import HTTPTypes
import NIOCore
import NIOHTTP1
import OpenAPIRuntime

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// AsyncHTTPClient-backed HTTP executor adapter.
public struct AHCHTTPExecutor: HTTPExecutor {

    public enum Error: Swift.Error {
        case missingURL(path: String?)
    }

    public let client: HTTPClient
    public let baseURL: URL?
    public let maxBodyBytes: Int
    public let requestTimeout: Duration?
    public var responseMaxBodyBytes: Int { maxBodyBytes }

    /// Creates an AsyncHTTPClient-backed HTTP executor.
    ///
    /// - Parameters:
    ///   - client: The AsyncHTTPClient instance used for transport.
    ///   - baseURL: The optional base URL used for relative request paths.
    ///   - maxBodyBytes: Maximum collected body size for request and response buffering.
    ///   - requestTimeout: Default request timeout used when no per-request timeout is provided.
    public init(
        client: HTTPClient,
        baseURL: URL? = nil,
        maxBodyBytes: Int = 16 * 1024 * 1024,
        requestTimeout: Duration? = .seconds(30)
    ) {
        self.client = client
        self.baseURL = baseURL
        self.maxBodyBytes = maxBodyBytes
        self.requestTimeout = requestTimeout
    }

    /// Executes one request using AsyncHTTPClient.
    ///
    /// - Parameters:
    ///   - req: The HTTP request metadata.
    ///   - body: The outgoing request body stream.
    /// - Returns: A tuple containing the response head and response body.
    /// - Throws: An error if URL resolution, body collection, transport, or response conversion fails.
    public func execute(
        req: HTTPRequest,
        body: HTTPBody
    ) async throws -> (response: HTTPResponse, body: HTTPBody) {
        try await execute(req: req, body: body, options: .init())
    }

    public func execute(
        req: HTTPRequest,
        body: HTTPBody,
        options: RequestOptions
    ) async throws -> (response: HTTPResponse, body: HTTPBody) {
        let resolvedURL = try resolveURL(from: req)

        var request = HTTPClientRequest(url: resolvedURL.absoluteString)
        request.method = .init(rawValue: req.method.rawValue)
        for field in req.headerFields {
            request.headers.add(name: field.name.rawName, value: field.value)
        }

        let requestBody = try await Data(collecting: body, upTo: maxBodyBytes)
        if !requestBody.isEmpty {
            request.body = .bytes(requestBody)
        }

        let timeout = options.timeout ?? requestTimeout ?? .seconds(30)
        let ahcResponse = try await client.execute(
            request,
            timeout: timeout.asTimeAmount
        )
        let maxResponseBodyBytes =
            options.responseMaxBodyBytes ?? responseMaxBodyBytes
        let responseBody = try await ahcResponse.body.collect(
            upTo: maxResponseBodyBytes
        )

        var headerFields = HTTPFields()
        for header in ahcResponse.headers {
            guard let name = HTTPField.Name(header.name) else {
                continue
            }
            headerFields.append(.init(name: name, value: header.value))
        }

        let response = HTTPResponse(
            status: .init(
                code: Int(ahcResponse.status.code),
                reasonPhrase: ahcResponse.status.reasonPhrase
            ),
            headerFields: headerFields
        )

        return (
            response: response,
            body: HTTPBody(.init(buffer: responseBody))
        )
    }

    private func resolveURL(from request: HTTPRequest) throws -> URL {
        if let path = request.path,
            let absolute = URL(string: path),
            absolute.scheme != nil
        {
            return absolute
        }

        if let scheme = request.scheme,
            let authority = request.authority,
            let requestBaseURL = URL(string: "\(scheme)://\(authority)")
        {
            return resolveRelativeURL(
                from: request.path,
                baseURL: requestBaseURL
            )
        }

        if let baseURL {
            return resolveRelativeURL(from: request.path, baseURL: baseURL)
        }

        throw Error.missingURL(path: request.path)
    }

    private func resolveRelativeURL(
        from rawPath: String?,
        baseURL: URL
    ) -> URL {
        guard let rawPath, !rawPath.isEmpty else {
            return baseURL
        }
        if let resolved = URL(string: rawPath, relativeTo: baseURL)?.absoluteURL
        {
            return resolved
        }
        return baseURL
    }
}

extension Duration {
    fileprivate var asTimeAmount: TimeAmount {
        let seconds = Int64(components.seconds)
        let nanosFromAttoseconds = Int64(components.attoseconds / 1_000_000_000)
        return .seconds(seconds) + .nanoseconds(nanosFromAttoseconds)
    }
}
