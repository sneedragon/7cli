import WebKit

@MainActor final class ChatUpload {
    static let url = URL(string: "https://www.remilia.net/home")!
    weak var view: WKWebView?
    let inline: Bool
    init(inline: Bool = true) { self.inline = inline }

    // Keep Remilia's actual draft, upload progress, errors and Send button in the CLI.
    static let focusChat = """
        if (location.origin === 'https://www.remilia.net' && ['/', '/home'].includes(location.pathname)) {
            const style = document.createElement('style');
            style.textContent = [
                'html, body { margin:0!important; overflow:hidden!important; background:transparent!important; }',
                'body * { visibility:hidden!important }',
                'body :has(.global-chat-panel), body .global-chat-panel, body .global-chat-panel :has(.chat-composer) { display:contents!important }',
                'body .global-chat-panel .chat-composer, body .global-chat-panel .chat-composer * { visibility:visible!important; font-family:ui-monospace,monospace!important }',
                'body .global-chat-panel .chat-composer { position:fixed!important; inset:auto 0 0!important; width:100%!important; max-height:100dvh!important; overflow:auto!important; box-sizing:border-box; padding:4px!important; z-index:10 }',
                'body .global-chat-panel .chat-composer textarea { font-size:16px!important }',
                'body .global-chat-panel .chat-composer__row button { min-height:40px!important }',
                'body:not(:has(.global-chat-panel .chat-composer))::before { content:"Waiting for Global Chat. Sign in with the account button if needed."; display:block; font:13px ui-monospace,monospace; padding:10px }'
            ].join(' ');
            document.head.append(style);
        }
        """

    // The public API only takes text. Hand the file to the site's picker and leave Send to the user.
    static let attach = """
        if (location.origin !== 'https://www.remilia.net' || !['/', '/home'].includes(location.pathname)) return false;
        const composers = document.querySelectorAll('.global-chat-panel .chat-composer');
        if (composers.length !== 1) return false;
        const composer = composers[0];
        const button = composer.querySelector('button[aria-label="Attach file"]');
        const input = composer.querySelector('input[type=file]');
        if (!button?.checkVisibility() || button.disabled || !input || input.disabled ||
            !input.accept.split(',').includes(mime)) return false;
        const transfer = new DataTransfer();
        const bytes = Uint8Array.from(atob(encoded), ch => ch.charCodeAt(0));
        transfer.items.add(new File([bytes], mime === 'image/png' ? 'sticker.png' : 'photo.jpg', { type: mime }));
        input.files = transfer.files;
        input.dispatchEvent(new Event('change', { bubbles: true }));
        return true;
        """
}

#if os(iOS)
import PhotosUI
import SwiftUI

struct ChatAttachments: View {
    @Environment(\.ink) private var ink
    let storeID: UUID
    @Binding var active: Bool
    @State private var signingIn = false
    @State private var accountPage = ChatUpload(inline: false)
    @State private var chat = ChatUpload()
    @State private var selection: PhotosPickerItem?
    @State private var stickers = false
    @State private var preview: UIImage?
    @State private var busy = false
    @State private var tip = "Global Chat · Uses your RemiliaNET web account."

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if let preview {
                    Image(uiImage: preview).resizable().scaledToFit().frame(width: 48, height: 48)
                    Button("Attach") { Task { await attach(preview) } }.disabled(busy)
                    Button("Cancel") { self.preview = nil; stickers = false; tip = "Choose a photo or sticker." }.disabled(busy)
                } else {
                    PhotosPicker(selection: $selection, matching: .images) {
                        Image(systemName: "photo").frame(width: 44, height: 44)
                            .accessibilityLabel("Choose a photo")
                    }.disabled(busy || stickers)
                    Button(stickers ? "Hide" : "Stickers") { stickers.toggle() }.disabled(busy)
                }
                Spacer(minLength: 0)
                if busy { ProgressView() }
                Button { signingIn = true } label: {
                    Image(systemName: "person.crop.circle").frame(width: 36, height: 44)
                }.accessibilityLabel("Check RemiliaNET account or sign in").disabled(busy)
                Button { active = false } label: {
                    Image(systemName: "xmark").frame(width: 36, height: 44)
                }.accessibilityLabel("Return to CLI draft").disabled(busy)
            }.frame(minHeight: 52)
            .font(.subheadline.monospaced()).padding(.horizontal, 4)
            Text(stickers && preview == nil ? "Open the emoji keyboard here and pick a sticker, or paste an image." : tip)
                .font(.caption.monospaced()).frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.bottom, 6)
            if stickers && preview == nil {
                StickerField { data in prepare(data) }
                    .frame(height: 44).padding(.horizontal, 12).padding(.bottom, 6)
            }
            LayerPane(storeID: storeID, input: nil, chat: chat)
                .id(ObjectIdentifier(chat))
        }
        .background(ink.bar).foregroundStyle(ink.text).tint(ink.accent)
        .sheet(isPresented: $signingIn, onDismiss: { chat = ChatUpload() }) {
            VStack(spacing: 0) {
                Button("Return to 7CLI") { signingIn = false }.frame(minHeight: 44)
                LayerPane(storeID: storeID, input: nil, chat: accountPage)
            }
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
        // Render one still frame without the original file name, location or EXIF.
        guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: stickers ? 768 : 1600
              ] as CFDictionary) else {
            stickers = false
            tip = "Couldn't read that image. Try another one."
            return
        }
        preview = UIImage(cgImage: image)
        tip = "Attach uploads to RemiliaNET. Send posts to Global Chat."
    }

    private func attach(_ image: UIImage) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let data = stickers ? image.pngData() : image.jpegData(compressionQuality: 0.86)
        guard let data, data.count <= 10 * 1024 * 1024 else {
            tip = "Couldn't prepare that image. Try a smaller one."
            return
        }
        let accepted = try? await chat.view?.callAsyncJavaScript(ChatUpload.attach,
            arguments: ["encoded": data.base64EncodedString(), "mime": stickers ? "image/png" : "image/jpeg"],
            in: nil, contentWorld: .defaultClient)
        guard accepted as? Bool == true else {
            tip = "Check your account and wait for the message field, then retry."
            return
        }
        preview = nil
        stickers = false
        tip = "Check the thumbnail and add a caption below."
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
