import XCTest
@testable import CodexRemoteKit

final class MCPControlTests: XCTestCase {
    /// Short on purpose: a socket path holds 103 bytes and the usual temp folder is long.
    private let path = "/tmp/cr-\(UUID().uuidString.prefix(8)).sock"

    override func tearDown() { unlink(path) }

    func testACallIsCarriedOutByTheListeningProcess() async throws {
        let server = ControlServer(path: path) { tool, arguments in
            ("\(tool) \(arguments["name"] as? String ?? "") \(arguments["timeout_seconds"] as? Int ?? 0)\nsecond line", true)
        }
        XCTAssertTrue(server.start())
        defer { server.stop() }
        let mode = try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(mode?.intValue, 0o600)

        let result = await MCPRouter(socketPath: path)
            .call("run_command", arguments: ["name": "bäx", "timeout_seconds": 5])
        XCTAssertEqual(result.text, "run_command bäx 5\nsecond line")
        XCTAssertTrue(result.isError)
    }

    func testLargeRepliesAndSimultaneousCallsArriveWhole() async {
        let server = ControlServer(path: path) { tool, _ in (String(repeating: tool, count: 200_000), false) }
        XCTAssertTrue(server.start())
        defer { server.stop() }
        let router = MCPRouter(socketPath: path)
        await withTaskGroup(of: Bool.self) { group in
            for index in 0..<8 {
                group.addTask {
                    await router.call("t\(index)", arguments: [:]).text == String(repeating: "t\(index)", count: 200_000)
                }
            }
            for await whole in group { XCTAssertTrue(whole) }
        }
    }

    func testASocketLeftByACrashIsUnreachableAndCanBeReplaced() async throws {
        let stale = ControlSocket.open()
        let address = try XCTUnwrap(ControlSocket.address(path))
        XCTAssertEqual(ControlSocket.withAddress(address) { Darwin.bind(stale, $0, $1) }, 0)
        close(stale)
        guard case .unreachable = await ControlClient.call("x", arguments: [:], path: path) else {
            return XCTFail("a dead socket has to fall through")
        }
        let server = ControlServer(path: path) { _, _ in ("ok", false) }
        XCTAssertTrue(server.start())
        defer { server.stop() }
        let result = await MCPRouter(socketPath: path).call("x", arguments: [:])
        XCTAssertEqual(result.text, "ok")
    }

    /// Retrying a create that did go through would bill for two servers.
    func testLosingTheAppMidCallDoesNotRunTheCallAgain() async throws {
        let listener = ControlSocket.open()
        let address = try XCTUnwrap(ControlSocket.address(path))
        XCTAssertEqual(ControlSocket.withAddress(address) { Darwin.bind(listener, $0, $1) }, 0)
        XCTAssertEqual(listen(listener, 1), 0)
        defer { close(listener) }
        DispatchQueue.global().async {
            let connection = accept(listener, nil, nil)
            _ = ControlSocket.read(from: connection)
            close(connection)
        }
        let result = await MCPRouter(socketPath: path).call("create_machine", arguments: [:])
        XCTAssertTrue(result.isError)
        XCTAssertTrue(result.text.contains("may or may not have happened"), result.text)
    }

    func testEveryToolNeedingOwnershipExistsAndIsAChange() {
        for name in MCPRouter.toolsNeedingOwnership {
            let tool = MCPServer.tools().first { $0.name == name }
            XCTAssertNotNil(tool, name)
            XCTAssertNotEqual(tool?.level, .read, name)
        }
    }
}
