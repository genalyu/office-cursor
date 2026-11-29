import AppKit
import QuickLookThumbnailing

/// Called in a short-lived helper process, before the controller and model settings load.
enum SystemSlidePreview {
    static func render(input: URL, output: URL) -> Never {
        let request = QLThumbnailGenerator.Request(fileAt: input, size: CGSize(width: 1600, height: 1600),
                                                   scale: 1, representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
            guard let representation, representation.type == .thumbnail,
                  let data = NSBitmapImageRep(cgImage: representation.cgImage).representation(using: .png, properties: [:]) else {
                FileHandle.standardError.write(Data("macOS 无法渲染此页的缩略预览。\n".utf8))
                exit(1)
            }
            do { try data.write(to: output, options: .atomic); exit(0) }
            catch { exit(1) }
        }
        RunLoop.current.run(until: Date().addingTimeInterval(20))
        QLThumbnailGenerator.shared.cancel(request)
        FileHandle.standardError.write(Data("macOS 页面预览超时。\n".utf8))
        exit(1)
    }
}
