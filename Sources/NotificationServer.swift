import Foundation
import Network

class NotificationServer {
    private let listener: NWListener
    private let port: UInt16

    init(port: UInt16) {
        self.port = port
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        self.listener = try! NWListener(using: params, on: NWEndpoint.Port(rawValue: port)!)
    }

    func start() {
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready:
                NSLog("NotifyMaid: server ready on port \(self.port)")
            case .failed(let error):
                NSLog("NotifyMaid: server failed: \(error)")
            default:
                break
            }
        }

        listener.newConnectionHandler = { [weak self] connection in
            self?.handleConnection(connection)
        }

        listener.start(queue: .global(qos: .userInitiated))
    }

    private func handleConnection(_ connection: NWConnection) {
        connection.start(queue: .global(qos: .userInitiated))
        var buffer = Data()

        func readMore() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
                guard let self = self else {
                    connection.cancel()
                    return
                }

                if let data = data {
                    buffer.append(data)
                }

                if let request = String(data: buffer, encoding: .utf8),
                   self.isRequestComplete(request) {
                    let response = self.route(request)
                    let responseData = Data(response.utf8)
                    connection.send(content: responseData, completion: .contentProcessed { _ in
                        connection.cancel()
                    })
                } else if isComplete || error != nil {
                    // Connection closed before full request - try to handle what we have
                    if let request = String(data: buffer, encoding: .utf8) {
                        let response = self.route(request)
                        let responseData = Data(response.utf8)
                        connection.send(content: responseData, completion: .contentProcessed { _ in
                            connection.cancel()
                        })
                    } else {
                        connection.cancel()
                    }
                } else {
                    readMore()
                }
            }
        }

        readMore()
    }

    private func isRequestComplete(_ request: String) -> Bool {
        // Check if we have the full headers
        guard let headerEnd = request.range(of: "\r\n\r\n") else {
            return false
        }

        let headers = String(request[..<headerEnd.lowerBound])

        // For GET/OPTIONS/etc, headers alone are enough
        let firstLine = headers.components(separatedBy: "\r\n").first ?? ""
        if firstLine.hasPrefix("GET ") || firstLine.hasPrefix("OPTIONS ") {
            return true
        }

        // For POST, check Content-Length
        let bodyStartIndex = headerEnd.upperBound
        let currentBodyLength = request[bodyStartIndex...].utf8.count

        if let clRange = headers.range(of: "Content-Length: ", options: .caseInsensitive) {
            let afterCL = headers[clRange.upperBound...]
            if let endOfLine = afterCL.firstIndex(of: "\r") ?? afterCL.firstIndex(of: "\n") {
                let clValue = String(afterCL[..<endOfLine])
                if let expectedLength = Int(clValue.trimmingCharacters(in: .whitespaces)) {
                    return currentBodyLength >= expectedLength
                }
            }
        }

        // No content-length header - assume complete if we have headers + some body
        return true
    }

    private func route(_ raw: String) -> String {
        let lines = raw.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else {
            return httpResponse(status: 400, body: "Bad Request")
        }

        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else {
            return httpResponse(status: 400, body: "Bad Request")
        }

        let method = String(parts[0])
        let path = String(parts[1])

        switch (method, path) {
        case ("GET", "/health"):
            return httpResponse(status: 200, body: #"{"status":"ok"}"#, contentType: "application/json")

        case ("GET", "/skill.md"):
            return httpResponse(status: 200, body: Self.skillMarkdown, contentType: "text/markdown; charset=utf-8")

        case ("POST", "/notify"):
            return handleNotify(raw: raw)

        case ("OPTIONS", _):
            return httpResponse(status: 204, body: "")

        default:
            return httpResponse(status: 404, body: #"{"error":"not found"}"#, contentType: "application/json")
        }
    }

    private func handleNotify(raw: String) -> String {
        guard let bodyStart = raw.range(of: "\r\n\r\n") else {
            return httpResponse(status: 400, body: #"{"error":"no body"}"#, contentType: "application/json")
        }

        let bodyString = String(raw[bodyStart.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)

        guard !bodyString.isEmpty,
              let bodyData = bodyString.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any] else {
            return httpResponse(status: 400, body: #"{"error":"invalid json"}"#, contentType: "application/json")
        }

        guard let title = json["title"] as? String else {
            return httpResponse(status: 400, body: #"{"error":"title is required"}"#, contentType: "application/json")
        }

        let body = json["body"] as? String ?? ""
        let sound = json["sound"] as? String ?? "default"

        NotificationManager.shared.send(title: title, body: body, sound: sound)

        return httpResponse(status: 200, body: #"{"ok":true}"#, contentType: "application/json")
    }

    private func httpResponse(status: Int, body: String, contentType: String = "text/plain") -> String {
        let statusText: String
        switch status {
        case 200: statusText = "OK"
        case 204: statusText = "No Content"
        case 400: statusText = "Bad Request"
        case 404: statusText = "Not Found"
        default: statusText = "Unknown"
        }

        return "HTTP/1.1 \(status) \(statusText)\r\n"
            + "Content-Type: \(contentType)\r\n"
            + "Content-Length: \(body.utf8.count)\r\n"
            + "Access-Control-Allow-Origin: *\r\n"
            + "Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n"
            + "Access-Control-Allow-Headers: Content-Type\r\n"
            + "Connection: close\r\n"
            + "\r\n"
            + body
    }

    private static let skillMarkdown = """
# NotifyMaid - System Notification Skill

NotifyMaid is a local macOS app that lets you send native system notifications via HTTP.

## Base URL

```
http://localhost:9199
```

## Endpoints

### POST /notify

Send a system notification to the user.

**Request body** (JSON):

| Field   | Type   | Required | Description |
|---------|--------|----------|-------------|
| `title` | string | yes      | Notification title |
| `body`  | string | no       | Notification body text |
| `sound` | string | no       | Sound name: `default`, `hero`, `glass`, `ping`, `pop`, `purr`, `morse`, `sosumi`, `submarine`, `blow`, `bottle`, `frog`, `funk`, `tink`, or `none`. Defaults to `default`. |

**Example:**

```bash
curl -X POST http://localhost:9199/notify \\
  -H "Content-Type: application/json" \\
  -d '{"title":"Task Complete","body":"All tests passed","sound":"default"}'
```

**Response:** `{"ok": true}`

### GET /health

Check if NotifyMaid is running.

**Response:** `{"status": "ok"}`

### GET /skill.md

Returns this document.

## Usage Tips

- Call `POST /notify` when a long-running task finishes to alert the user.
- Use different sounds to distinguish between success, warning, and error notifications.
- Check `/health` first to verify NotifyMaid is running before attempting to notify.
- If NotifyMaid is not running, fail silently — the notification is a nice-to-have, not critical.
"""
}
