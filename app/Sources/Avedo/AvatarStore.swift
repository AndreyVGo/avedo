import AppKit
import AvedoCore
import SwiftUI
import UniformTypeIdentifiers

/// Локальные аватары людей и логотипы компаний.
/// Файлы лежат в `Application Support/Avedo/avatars`, в данные и git
/// попадает только имя файла, без внешних загрузок.
enum AvatarStore {
    static var directory: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Avedo", isDirectory: true)
            .appendingPathComponent("avatars", isDirectory: true)
    }

    static func image(for name: String?) -> NSImage? {
        guard let name, !name.isEmpty, !name.contains("/"), let directory else { return nil }
        let url = directory.appendingPathComponent(name)
        guard let image = NSImage(contentsOf: url) else { return nil }
        return image
    }

    static func save(_ image: NSImage, prefix: String, id: String) -> String? {
        guard let directory else { return nil }
        let safeID = id.map { character in
            character.isLetter || character.isNumber || character == "-" || character == "_" ? character : "_"
        }
        let filename = "\(prefix)-\(String(safeID)).png"
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            guard let tiff = image.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let data = rep.representation(using: .png, properties: [:]) else {
                return nil
            }
            try data.write(to: directory.appendingPathComponent(filename), options: .atomic)
            return filename
        } catch {
            return nil
        }
    }

    @MainActor
    static func chooseImage() -> NSImage? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Выберите изображение для аватара"
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return NSImage(contentsOf: url)
    }
}

struct AvedoAvatar: View {
    var imageName: String?
    var name: String
    var isCompany: Bool = false
    var size: CGFloat = 28

    var body: some View {
        Group {
            if let image = AvatarStore.image(for: imageName) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color.accentColor.opacity(0.14)
                    if isCompany {
                        Image(systemName: "building.2")
                            .font(.system(size: size * 0.44))
                            .foregroundStyle(Color.accentColor)
                    } else {
                        Text(initials)
                            .font(.system(size: size * 0.38, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: isCompany ? size * 0.24 : size / 2, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: isCompany ? size * 0.24 : size / 2, style: .continuous)
                .stroke(.quaternary, lineWidth: 0.5)
        )
        .accessibilityHidden(true)
    }

    private var initials: String {
        let words = name
            .split(whereSeparator: { $0.isWhitespace || $0 == "-" })
            .prefix(2)
        let letters = words.compactMap { $0.first.map(String.init) }.joined()
        return letters.isEmpty ? "?" : letters.uppercased()
    }
}
