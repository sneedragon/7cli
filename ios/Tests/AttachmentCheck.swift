import AppKit
import WebKit

@main struct AttachmentCheck {
    @MainActor static func main() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addUserScript(WKUserScript(source: ChatUpload.focusChat,
            injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 235, height: 132), configuration: config)
        for url in [ChatUpload.url, URL(string: "https://example.org/home")!, URL(string: "https://www.remilia.net/db")!] {
            view.loadHTMLString("""
                <div class="shoutbox"><div class="global-chat-panel"><p>History</p><div class="chat-composer">
                <input type="file" hidden accept="image/jpeg,image/png" onchange="document.title=this.files[0].name; this.value=''">
                <button aria-label="Attach file"></button><button onclick="document.title='sent'">Send</button>
                </div></div></div>
                """, baseURL: url)
            while view.isLoading { try await Task.sleep(for: .milliseconds(20)) }
            func attach(_ mime: String, after setup: String = "") async throws -> Bool {
                try await view.callAsyncJavaScript(setup + ChatUpload.attach, arguments: ["encoded": "AQID", "mime": mime],
                                                   in: nil, contentWorld: .defaultClient) as? Bool == true
            }
            let ok = try await attach("image/jpeg")
            let title = try await view.evaluateJavaScript("document.title") as? String
            precondition(ok == (url == ChatUpload.url) && title == (ok ? "photo.jpg" : ""))
            guard ok else { continue }
            let inline = try await view.evaluateJavaScript("""
                getComputedStyle(document.querySelector('p')).visibility === 'hidden' &&
                getComputedStyle(document.querySelector('button')).visibility === 'visible' &&
                document.querySelector('button:last-child').getBoundingClientRect().bottom <= innerHeight
                """)
            precondition(inline as? Bool == true)
            let sticker = try await attach("image/png")
            let name = try await view.evaluateJavaScript("document.title") as? String
            precondition(sticker && name == "sticker.png")
            for setup in ["document.querySelector('button').disabled=true;",
                          "document.querySelector('button').disabled=false; document.querySelector('input').disabled=true;",
                          "document.querySelector('input').disabled=false; document.querySelector('.global-chat-panel').className='';"] {
                let invalid = try await attach("image/png", after: setup)
                precondition(!invalid)
            }
        }
        print("WebKit attachment checks passed")
    }
}
