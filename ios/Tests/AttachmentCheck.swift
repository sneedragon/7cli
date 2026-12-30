import AppKit
import WebKit

@main struct AttachmentCheck {
    @MainActor static func main() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../screens/flat.png")
        let png = try Data(contentsOf: fixture)
        let screenshot = NSItemProvider(item: png as NSData, typeIdentifier: "public.png")
        let draft = ChatPhoto(drop: [screenshot])
        let broken = ChatPhoto(drop: [NSItemProvider(item: Data([1,2,3]) as NSData, typeIdentifier: "public.png")])
        let multiple = ChatPhoto(drop: [screenshot, screenshot])
        precondition(!multiple.loading && multiple.preview == nil && multiple.tip.contains("one screenshot"))
        for _ in 0..<200 where draft.loading || broken.loading {
            try await Task.sleep(for: .milliseconds(20))
        }
        precondition(!draft.loading && draft.preview?.height == 1320 && draft.preview?.width == 963)
        precondition(!broken.loading && broken.preview == nil && broken.tip.contains("Couldn't read"))
        precondition(ChatPhoto.thumbnail(png, sticker: true)?.height == 768)
        print("Screenshot drop checks passed")

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addUserScript(WKUserScript(source: ChatUpload.focusChat,
            injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 235, height: 132), configuration: config)
        let upload = ChatUpload()
        upload.view = view
        view.isHidden = true
        func load(_ url: URL = ChatUpload.url) async throws {
            view.loadHTMLString("""
                <div class="global-chat-panel"><p>History</p><div class="chat-composer">
                <input type="file" hidden accept="image/jpeg,image/png">
                <button aria-label="Attach file"></button><textarea></textarea><button disabled>Send</button>
                </div></div>
                <script>
                const form = document.querySelector('.chat-composer'), file = form.querySelector('input'),
                    text = form.querySelector('textarea'), send = form.querySelector('button:last-child');
                let count=0, caption='', uploads=0;
                file.onchange = () => {
                    uploads++;
                    const img = document.createElement('img');
                    img.src = URL.createObjectURL(file.files[0]);
                    img.alt = file.files[0].name;
                    form.prepend(img);
                    file.value='';
                    send.disabled = false;
                };
                text.oninput = () => { caption = text.value; };
                send.onclick = () => {
                    count++;
                    document.title = count + ':' + form.querySelector('img').alt + ':' + caption;
                    form.querySelector('img').remove();
                    text.value = '';
                    send.disabled = true;
                };
                </script>
                """, baseURL: url)
            while view.isLoading { try await Task.sleep(for: .milliseconds(20)) }
        }
        func state(_ expression: String) async throws -> String {
            try await view.evaluateJavaScript("String(" + expression + ")") as! String
        }
        for (mime, name, caption) in [("image/png", "sticker.png", ""), ("image/jpeg", "photo.jpg", "hi ' 👋")] {
            try await load()
            let before = try await state("uploads+count")
            precondition(before == "0")
            let outcome = try await upload.send(data: png, mime: mime, caption: caption)
            let title = try await state("document.title")
            precondition(outcome == .sent && title == "1:" + name + ":" + caption)
        }
        for url in [URL(string: "https://example.org/home")!, URL(string: "https://www.remilia.net/db")!] {
            try await load(url)
            let blocked = try await upload.send(data: png, mime: "image/png", caption: "")
            let calls = try await state("uploads+count")
            precondition(blocked != .sent && calls == "0")
        }
        try await load()
        _ = try await view.evaluateJavaScript("text.value='saved draft'")
        let conflict = try await upload.send(data: png, mime: "image/png", caption: "new")
        let untouched = try await state("text.value+uploads+count")
        precondition(conflict == .conflict && untouched == "saved draft00")
        try await load()
        _ = try await view.evaluateJavaScript("file.onchange=()=>{form.innerHTML+='<div role=alert>failed</div>'}; void 0")
        let failed = try await upload.send(data: png, mime: "image/png", caption: "never alone")
        let attempts = try await state("count")
        precondition(failed == .uploadFailed && attempts == "0")
        try await load()
        _ = try await view.evaluateJavaScript("""
            const pick = file.onchange;
            file.onchange = () => { pick(); send.disabled = true; };
            void 0
            """)
        let waiting = Task { try await upload.send(data: png, mime: "image/png", caption: "cancel me") }
        for _ in 0..<100 {
            if try await state("uploads") == "1" { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        waiting.cancel()
        _ = try? await waiting.value
        let cancelled = try await state("uploads+':'+count+':'+text.value")
        precondition(cancelled == "1:0:")
        try await load()
        _ = try await view.evaluateJavaScript("send.onclick=()=>{count++};void 0")
        let task = Task { try await upload.send(data: png, mime: "image/png", caption: "") }
        for _ in 0..<100 {
            if try await state("count") == "1" { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        try await Task.sleep(for: .milliseconds(400))
        task.cancel()
        _ = try? await task.value
        let clicks = try await state("count")
        precondition(clicks == "1")
        print("WebKit attachment checks passed")
    }
}
