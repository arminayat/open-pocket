import Foundation

/// Key setup: key derivation, pairing keys, Pocket's MCP replies and the
/// loopback sign-in redirect. Nothing is sent to Pocket.
@MainActor
enum AccountChecks {
    static func run() async throws {
        check(try! PocketAccount.deriveKey(userID: "abc123") == "abc1230000000000")
        check(try! PocketAccount.deriveKey(userID: "0123456789abcdefXYZ") == "0123456789abcdef")
        check((try? PocketAccount.deriveKey(userID: "has space")) == nil, "Refuse a non-printable ID")
        check((try? PocketAccount.deriveKey(userID: "a&b")) == nil, "& would break the SK& login")

        var seen = Set<String>()
        for _ in 0..<200 {
            let k = Keystore.random()
            check(k.count == 16 && Keystore.isValid(k) && k.allSatisfy { $0.isUppercase || $0.isNumber })
            seen.insert(k)
        }
        check(seen.count == 200, "Random keys repeat")

        let tool: [String: Any] = ["content": [["type": "text", "text": #"{"success":true,"data":{"userId":"USER1234567890ABCDEF","email":"a@example.com"}}"#]]]
        let sse = "event: message\ndata: " + String(data: try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": 2, "result": tool]), encoding: .utf8)! + "\n\n"
        let result = try PocketAccount.rpcResult(Data(sse.utf8), contentType: "text/event-stream", id: 2)
        let info = try PocketAccount.accountInfo(result)
        check(info.key == "USER1234567890AB" && info.accountLabel == "a@example.com")
        check((try? PocketAccount.rpcResult(Data(sse.utf8), contentType: "text/event-stream", id: 3)) == nil, "Other ids are ignored")
        check((try? PocketAccount.accountInfo(["isError": true])) == nil)

        let callback = try LoopbackCallback()
        let redirect = try await callback.start()
        check(redirect.hasPrefix("http://127.0.0.1:") && redirect.hasSuffix("/callback"))
        async let params = callback.wait(timeout: 10)
        let (_, response) = try await URLSession.shared.data(from: URL(string: redirect + "?code=c%26d&state=s")!)
        check((response as? HTTPURLResponse)?.statusCode == 200)
        let got = try await params
        check(got["code"] == "c&d" && got["state"] == "s")
        callback.stop()
    }
}
