import AsyncHTTPClient
import Dispatch
import FeatherHTTP
import FeatherHTTPAsyncHTTPClient
import Foundation
import HTTPTypes
import NIOCore
import NIOHTTP1
import NIOPosix
import OpenAPIRuntime
import Testing

@Suite
struct AHCHTTPExecutorTests {

    final class RequestCapture: @unchecked Sendable {
        private let lockQueue = DispatchQueue(
            label: "feather-http.ahc-request-capture"
        )
        private var value: CapturedRequest?

        func set(_ value: CapturedRequest) {
            lockQueue.sync {
                self.value = value
            }
        }

        func get() -> CapturedRequest? {
            lockQueue.sync { value }
        }
    }

    struct CapturedRequest: Sendable {
        var method: HTTPMethod
        var uri: String
        var headers: HTTPHeaders
        var body: ByteBuffer
    }

    final class TestHTTPHandler: ChannelInboundHandler, @unchecked Sendable {
        typealias InboundIn = HTTPServerRequestPart
        typealias OutboundOut = HTTPServerResponsePart

        private let capture: RequestCapture
        private let status: HTTPResponseStatus
        private let headers: HTTPHeaders
        private let body: String

        private var requestHead: HTTPRequestHead?
        private var requestBody = ByteBuffer()

        init(
            capture: RequestCapture,
            status: HTTPResponseStatus,
            headers: HTTPHeaders = [:],
            body: String
        ) {
            self.capture = capture
            self.status = status
            self.headers = headers
            self.body = body
        }

        func channelRead(context: ChannelHandlerContext, data: NIOAny) {
            switch unwrapInboundIn(data) {
            case .head(let head):
                requestHead = head
                requestBody.clear()
            case .body(var buffer):
                requestBody.writeBuffer(&buffer)
            case .end:
                if let requestHead {
                    capture.set(
                        .init(
                            method: requestHead.method,
                            uri: requestHead.uri,
                            headers: requestHead.headers,
                            body: requestBody
                        )
                    )
                }

                var responseHead = HTTPResponseHead(
                    version: .http1_1,
                    status: status
                )
                for header in headers {
                    responseHead.headers.add(
                        name: header.name,
                        value: header.value
                    )
                }
                responseHead.headers.add(
                    name: "Content-Length",
                    value: String(body.utf8.count)
                )
                context.write(
                    wrapOutboundOut(.head(responseHead)),
                    promise: nil
                )
                var responseBody = context.channel.allocator.buffer(
                    capacity: body.utf8.count
                )
                responseBody.writeString(body)
                context.write(
                    wrapOutboundOut(.body(.byteBuffer(responseBody))),
                    promise: nil
                )
                context.writeAndFlush(wrapOutboundOut(.end(nil)), promise: nil)
            }
        }
    }

    private func withTestServer(
        status: HTTPResponseStatus = .ok,
        headers: HTTPHeaders = [:],
        body: String,
        _ operation:
            @escaping (_ baseURL: URL, _ capture: RequestCapture) async throws
            -> Void
    ) async throws {
        let capture = RequestCapture()
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        let bootstrap = ServerBootstrap(group: group)
            .serverChannelOption(ChannelOptions.backlog, value: 256)
            .serverChannelOption(
                ChannelOptions.socketOption(.so_reuseaddr),
                value: 1
            )
            .childChannelInitializer { channel in
                channel.pipeline.configureHTTPServerPipeline()
                    .flatMap {
                        channel.pipeline.addHandler(
                            TestHTTPHandler(
                                capture: capture,
                                status: status,
                                headers: headers,
                                body: body
                            )
                        )
                    }
            }
            .childChannelOption(
                ChannelOptions.socketOption(.so_reuseaddr),
                value: 1
            )
        let channel = try await bootstrap.bind(host: "127.0.0.1", port: 0).get()
        let port = channel.localAddress?.port ?? 8080
        let baseURL = URL(string: "http://127.0.0.1:\(port)")!

        do {
            try await operation(baseURL, capture)
            try await channel.close().get()
            try await group.shutdownGracefully()
        }
        catch {
            try? await channel.close().get()
            try? await group.shutdownGracefully()
            throw error
        }
    }

    @Test
    func singleRequestWorks() async throws {
        let client = HTTPClient(eventLoopGroupProvider: .singleton)
        do {
            var responseHeaders = HTTPHeaders()
            responseHeaders.add(name: "asdf", value: "asfd")
            try await withTestServer(
                headers: responseHeaders,
                body: "ok"
            ) { baseURL, capture in
                let executor = AHCHTTPExecutor(
                    client: client,
                    baseURL: baseURL
                )
                var requestHeaders = HTTPFields()
                requestHeaders.append(
                    .init(name: .authorization, value: "Bearer tkn")
                )

                try await executor.withOperation(
                    request: Request(
                        method: .post,
                        path: "/ahc",
                        headerFields: requestHeaders,
                        body: HTTPBody(Data("raw".utf8))
                    )
                ) { response in
                    #expect(response.status == .ok)
                    #expect(response.headerValue(.init("asdf")!) == "asfd")
                    let text = try await response.plainTextBody()
                    #expect(text == "ok")
                }

                let received = capture.get()!
                #expect(received.method == .POST)
                #expect(received.uri == "/ahc")
                #expect(received.headers["Authorization"].first == "Bearer tkn")
                #expect(
                    received.body.getString(
                        at: 0,
                        length: received.body.readableBytes
                    ) == "raw"
                )
            }
            try await client.shutdown()
        }
        catch {
            try? await client.shutdown()
            throw error
        }
    }

    @Test
    func leadingSlashUsesHostRoot() async throws {
        let client = HTTPClient(eventLoopGroupProvider: .singleton)
        do {
            try await withTestServer(body: "ok") { baseURL, capture in
                let executor = AHCHTTPExecutor(
                    client: client,
                    baseURL: baseURL.appending(path: "api")
                )

                try await executor.withOperation(
                    request: Request(
                        method: .post,
                        path: "/ahc",
                        body: HTTPBody(Data("raw".utf8))
                    )
                ) { response in
                    #expect(response.status == .ok)
                }

                let received = capture.get()!
                #expect(received.uri == "/ahc")
            }
            try await client.shutdown()
        }
        catch {
            try? await client.shutdown()
            throw error
        }
    }

    @Test
    func missingBaseURLThrows() async throws {
        let client = HTTPClient(eventLoopGroupProvider: .singleton)
        do {
            let executor = AHCHTTPExecutor(client: client, baseURL: nil)

            await #expect(throws: AHCHTTPExecutor.Error.self) {
                try await executor.withOperation(
                    request: Request(method: .get, path: "/relative")
                ) { response in
                    #expect(response.status == .ok)
                }
            }
            try await client.shutdown()
        }
        catch {
            try? await client.shutdown()
            throw error
        }
    }

    @Test
    func statusPropertyReturnsResponseStatus() async throws {
        let client = HTTPClient(eventLoopGroupProvider: .singleton)
        do {
            try await withTestServer(body: "ok") { baseURL, _ in
                let executor = AHCHTTPExecutor(
                    client: client,
                    baseURL: baseURL
                )

                try await executor.withOperation(
                    request: Request(method: .get, path: "/status")
                ) { response in
                    #expect(response.status == .ok)
                }
            }
            try await client.shutdown()
        }
        catch {
            try? await client.shutdown()
            throw error
        }
    }

    @Test
    func responseBodyLimitOptionOverridesExecutorDefault() async throws {
        let client = HTTPClient(eventLoopGroupProvider: .singleton)
        do {
            try await withTestServer(body: "12345678") { baseURL, _ in
                let executor = AHCHTTPExecutor(
                    client: client,
                    baseURL: baseURL,
                    maxBodyBytes: 7
                )

                await #expect(throws: Swift.Error.self) {
                    try await executor.withOperation(
                        request: Request(method: .get, path: "/too-large")
                    ) { response in
                        _ = try await response.plainTextBody()
                    }
                }

                let text = try await executor.withOperation(
                    options: .init(responseMaxBodyBytes: 8),
                    request: Request(method: .get, path: "/larger-option")
                ) { response in
                    try await response.plainTextBody()
                }
                #expect(text == "12345678")
            }
            try await client.shutdown()
        }
        catch {
            try? await client.shutdown()
            throw error
        }
    }

    @Test
    func schemeAndAuthorityBuildURL() async throws {
        let client = HTTPClient(eventLoopGroupProvider: .singleton)
        do {
            try await withTestServer(body: "ok") { baseURL, capture in
                let authority =
                    "\(baseURL.host!):\(baseURL.port!)"
                let executor = AHCHTTPExecutor(client: client, baseURL: nil)

                try await executor.withOperation(
                    request: Request(
                        method: .get,
                        scheme: "http",
                        authority: authority,
                        path: "/from-components?q=1"
                    )
                ) { response in
                    #expect(response.status == .ok)
                    let text = try await response.plainTextBody()
                    #expect(text == "ok")
                }

                let received = capture.get()!
                #expect(received.uri == "/from-components?q=1")
            }
            try await client.shutdown()
        }
        catch {
            try? await client.shutdown()
            throw error
        }
    }
}
