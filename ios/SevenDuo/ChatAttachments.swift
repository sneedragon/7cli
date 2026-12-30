import ImageIO
import Observation
import UniformTypeIdentifiers
import WebKit

@MainActor @Observable final class ChatPhoto {
    var preview: CGImage?
    var tip = ""
    private(set) var loading = false

    init(drop: [NSItemProvider] = []) {
        guard !drop.isEmpty else { return }
        guard drop.count == 1 else {
            tip = "Drop one screenshot at a time."
            return
        }
        loading = true
        tip = "Loading preview…"
        // Start reading while the drop is valid. A closed draft must stay closed.
        drop[0].loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { [weak self] data, _ in
            let image = Self.thumbnail(data)
            Task { @MainActor [weak self] in
                self?.show(image)
                self?.loading = false
            }
        }
    }

    // Render one still frame without the original file name, location or EXIF.
    nonisolated static func thumbnail(_ data: Data?, sticker: Bool = false) -> CGImage? {
        guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: sticker ? 768 : 1600
        ] as CFDictionary)
    }

    func show(_ image: CGImage?) {
        preview = image
        tip = image == nil ? "Couldn't read that image. Try another one."
                           : "Global Chat · RemiliaNET web account"
    }
}

@MainActor final class ChatUpload {
    static let url = URL(string: "https://www.remilia.net/home")!
    weak var view: WKWebView?
    let inline: Bool
    init(inline: Bool = true) { self.inline = inline }

    // Keep the web composer available at phone widths without changing the account sheet.
    static let focusChat = """
        if (location.origin === 'https://www.remilia.net' && ['/', '/home'].includes(location.pathname)) {
            const style = document.createElement('style');
            style.textContent = [
                'html, body { margin:0!important; overflow:hidden!important; background:transparent!important; }',
                'body * { visibility:hidden!important }',
                'body :has(.global-chat-panel), body .global-chat-panel, body .global-chat-panel :has(.chat-composer) { display:contents!important }',
                'body .global-chat-panel .chat-composer, body .global-chat-panel .chat-composer * { visibility:visible!important; font-family:ui-monospace,monospace!important }',
                'body .global-chat-panel .chat-composer { position:fixed!important; inset:auto 0 0!important; width:100%!important; max-height:100dvh!important; overflow:auto!important; box-sizing:border-box; padding:4px!important; z-index:10 }',
            ].join(' ');
            document.head.append(style);
        }
        """

    enum Outcome: Equatable { case sent, unavailable, conflict, uploadFailed, uncertain }

    // Remilia owns the upload and submission. Only an explicit tap on Send starts this sequence.
    func send(data: Data, mime: String, caption: String) async throws -> Outcome {
        guard !data.isEmpty, data.count <= 10 * 1024 * 1024 else { return .uploadFailed }
        let id = UUID().uuidString
        var step = "ready"
        for _ in 0..<100 {
            try Task.checkCancellation()
            if let view, !view.isLoading {
                var args = ["step": step, "id": id, "caption": caption, "mime": mime]
                if step == "attach" { args["encoded"] = data.base64EncodedString() }
                let result = try await view.callAsyncJavaScript(Self.compose, arguments: args, in: nil, contentWorld: .defaultClient)
                switch result as? String {
                case "ready": step = "attach"; continue
                case "attached": step = "send"
                case "submitted": step = "confirm"
                case "cleared": return .sent
                case "wait": break
                case "conflict": return .conflict
                default: return step == "confirm" ? .uncertain : .uploadFailed
                }
            }
            try await Task.sleep(for: .milliseconds(150))
        }
        return step == "ready" ? .unavailable : step == "confirm" ? .uncertain : .uploadFailed
    }

    static let compose = """
        if (location.origin !== 'https://www.remilia.net' || !['/', '/home'].includes(location.pathname)) return 'blocked';
        const forms = document.querySelectorAll('.global-chat-panel .chat-composer');
        if (forms.length !== 1) return 'wait';
        const form = forms[0];
        const picker = form.querySelector('button[aria-label="Attach file"]');
        const input = form.querySelector('input[type=file]');
        const field = form.querySelector('textarea, input[type=text], input:not([type])');
        const buttons = [...form.querySelectorAll('button')].filter(b =>
            (b.textContent.trim() === 'Send' || b.getAttribute('aria-label') === 'Send') && b.checkVisibility());
        if (!field || buttons.length !== 1) return 'wait';
        const send = buttons[0];
        const disabled = send.disabled || send.getAttribute('aria-disabled') === 'true';
        const media = form.querySelector('img[src], video, [style*="background-image"], [aria-label*="remove attachment" i]');
        if (step === 'ready' || step === 'attach') {
            if (!picker?.checkVisibility() || picker.disabled || !input || input.disabled || field.disabled) return 'wait';
            if (field.value || media || input.files.length || form.dataset.sevenDraft) return 'conflict';
            if (step === 'ready') return 'ready';
            if (!input.accept.split(',').map(t => t.trim()).includes(mime)) return 'blocked';
            const transfer = new DataTransfer();
            const bytes = Uint8Array.from(atob(encoded), ch => ch.charCodeAt(0));
            transfer.items.add(new File([bytes], mime === 'image/png' ? 'sticker.png' : 'photo.jpg', {type: mime}));
            form.dataset.sevenDraft = id;
            input.files = transfer.files;
            input.dispatchEvent(new Event('change', {bubbles: true}));
            return 'attached';
        }
        if (form.dataset.sevenDraft !== id) return 'blocked';
        if (form.querySelector('[role=alert], .chat-composer__error')) return 'blocked';
        if (step === 'confirm') return !media && !field.value ? 'cleared' : 'wait';
        if (step !== 'send' || form.dataset.sevenSubmitted) return 'blocked';
        // Verify an image is sendable on its own before adding text. Never post a caption alone.
        if (!media || disabled || form.querySelector('[aria-busy=true], progress')) return 'wait';
        if (caption && !form.dataset.sevenCaption) {
            if (field.value || (field.maxLength >= 0 && caption.length > field.maxLength)) return 'conflict';
            form.dataset.sevenCaption = id;
            const proto = field instanceof HTMLTextAreaElement ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
            Object.getOwnPropertyDescriptor(proto, 'value').set.call(field, caption);
            field.dispatchEvent(new Event('input', {bubbles: true}));
            return 'wait';
        }
        if (field.value !== caption) return 'conflict';
        form.dataset.sevenSubmitted = id;
        send.click();
        return 'submitted';
        """
}

#if os(iOS)
import PhotosUI
import SwiftUI

struct ChatDropTarget: ViewModifier {
    @Environment(\.ink) private var ink
    let enabled: Bool
    let receive: ([NSItemProvider]) -> Bool
    @State private var targeted = false

    func body(content: Content) -> some View {
        content
            .onDrop(of: enabled ? [UTType.image] : [], isTargeted: $targeted) { providers in
                enabled && !providers.isEmpty && receive(providers)
            }
            .overlay {
                if enabled && targeted {
                    RoundedRectangle(cornerRadius: 12).strokeBorder(ink.accent, lineWidth: 2)
                        .allowsHitTesting(false)
                }
            }
    }
}

struct ChatAttachments: View {
    @Environment(\.ink) private var ink
    let storeID: UUID
    let photo: ChatPhoto
    let close: () -> Void
    @State private var signingIn = false
    @State private var accountPage = ChatUpload(inline: false)
    @State private var chat = ChatUpload()
    @State private var selection: PhotosPickerItem?
    @State private var stickers = false
    @State private var busy = false

    @State private var sending = false
    @State private var caption = ""
    @State private var uncertain = false
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(ink.rule).frame(height: 1)
            HStack(spacing: 4) {
                if photo.loading || busy {
                    ProgressView().frame(width: 44)
                } else if let image = photo.preview {
                    Image(uiImage: UIImage(cgImage: image)).resizable().scaledToFit()
                        .frame(width: 44, height: 44).accessibilityLabel("Photo preview")
                    TextField("Caption", text: $caption)
                        .focused($typing).submitLabel(.done).onSubmit { typing = false }
                        .disabled(sending || uncertain)
                } else {
                    PhotosPicker(selection: $selection, matching: .images) {
                        Image(systemName: "photo").frame(width: 44, height: 44)
                            .accessibilityLabel("Choose a photo")
                    }.disabled(stickers)
                    Button(stickers ? "Hide" : "Stickers") { stickers.toggle() }.frame(minHeight: 44)
                }
                if photo.preview == nil { Spacer(minLength: 0) }
                if !sending {
                    Button { typing = false; signingIn = true } label: {
                        Image(systemName: "person.crop.circle").frame(width: 44, height: 44)
                    }.accessibilityLabel("Check RemiliaNET account or sign in").disabled(busy)
                    Button(action: close) {
                        Image(systemName: "xmark").frame(width: 44, height: 44)
                    }.accessibilityLabel("Cancel photo and return to draft")
                }
                if photo.preview != nil {
                    Button { typing = false; sending = true } label: {
                        Group {
                            if sending { ProgressView().tint(ink.bg) }
                            else { Image(systemName: "arrow.up").bold() }
                        }.frame(width: 44, height: 40).foregroundStyle(ink.bg).background(ink.accent)
                    }
                    .accessibilityLabel("Send photo to Global Chat using RemiliaNET")
                    .disabled(sending || uncertain)
                }
            }
            .font(.subheadline.monospaced()).padding(.horizontal, 6).padding(.vertical, 5)
            if !photo.tip.isEmpty {
                Text(photo.tip).font(.caption.monospaced()).foregroundStyle(ink.dim)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.bottom, 6)
            }
            if stickers && photo.preview == nil {
                StickerField { data in prepare(data) }
                    .frame(height: 44).padding(.horizontal, 12).padding(.bottom, 6)
            }
        }
        .background(ink.bar).foregroundStyle(ink.text).tint(ink.accent)
        .background {
            if photo.preview != nil {
                LayerPane(storeID: storeID, input: nil, chat: chat)
                    .id(ObjectIdentifier(chat))
                    .frame(width: 390, height: 260)
                    .hidden().allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .sheet(isPresented: $signingIn, onDismiss: { chat = ChatUpload() }) {
            VStack(spacing: 0) {
                Button("Return to 7CLI") { signingIn = false }.frame(minHeight: 44)
                LayerPane(storeID: storeID, input: nil, chat: accountPage)
            }
        }
        .task(id: sending) {
            guard sending, let image = photo.preview else { return }
            await send(UIImage(cgImage: image))
        }
        .task(id: selection) {
            guard let selection else { return }
            busy = true
            let data = try? await selection.loadTransferable(type: Data.self)
            guard !Task.isCancelled else { return }
            prepare(data)
            busy = false
            self.selection = nil
        }
    }

    private func prepare(_ data: Data?) {
        photo.show(ChatPhoto.thumbnail(data, sticker: stickers))
        if photo.preview == nil { stickers = false }
    }

    private func send(_ image: UIImage) async {
        defer { sending = false }
        let data = stickers ? image.pngData() : image.jpegData(compressionQuality: 0.86)
        guard let data, data.count <= 10 * 1024 * 1024 else {
            photo.tip = "Couldn't prepare that image. Try a smaller one."
            return
        }
        photo.tip = "Sending to Global Chat…"
        let result = try? await chat.send(data: data, mime: stickers ? "image/png" : "image/jpeg",
                                          caption: caption.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !Task.isCancelled else { return }
        switch result {
        case .sent: close()
        case .unavailable: photo.tip = "Check your web login with the account button, then retry."
        case .conflict: photo.tip = "Check the draft in your RemiliaNET account. Nothing sent."
        case .uploadFailed: photo.tip = "Couldn’t attach the image. Check your account or try again."
        case .uncertain, nil:
            uncertain = true
            photo.tip = "Send unconfirmed. Check Global Chat before trying again."
        }
        if result != .sent { chat = ChatUpload() }
    }
}

private struct StickerField: UIViewRepresentable {
    let receive: (Data?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(receive) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.allowsEditingTextAttributes = true
        view.supportsAdaptiveImageGlyph = true
        view.accessibilityLabel = "Insert a sticker"
        view.backgroundColor = .secondarySystemBackground
        view.delegate = context.coordinator
        DispatchQueue.main.async { view.becomeFirstResponder() }
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {}

    @MainActor final class Coordinator: NSObject, UITextViewDelegate {
        let receive: (Data?) -> Void
        init(_ receive: @escaping (Data?) -> Void) { self.receive = receive }

        func textViewDidChange(_ textView: UITextView) {
            guard let text = textView.attributedText else { return }
            text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, _, stop in
                if let attachment = attributes[.attachment] as? NSTextAttachment {
                    receive(attachment.contents ?? attachment.image?.pngData() ?? attachment.fileWrapper?.regularFileContents)
                } else if let glyph = attributes[.adaptiveImageGlyph] as? NSAdaptiveImageGlyph {
                    receive(glyph.imageContent)
                } else { return }
                stop.pointee = true
            }
        }
    }
}
#endif
