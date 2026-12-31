import ExpoModulesCore
import Foundation
import UIKit
import CoreGraphics
import CryptoKit

/// Matches the Android renderer's interface and safety limits; no network or arbitrary filesystem access.
public final class OasisPdfModule: Module {
  public func definition() -> ModuleDefinition {
    Name("OasisPdf")
    AsyncFunction("renderPage") { (uri: String, requested: Int, requestedWidth: Int) -> [String: Any] in
      try Self.render(uri: uri, requested: requested, requestedWidth: requestedWidth)
    }
  }

  private static func failure(_ message: String) -> NSError {
    NSError(domain: "OasisPdf", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
  }

  private static func render(uri: String, requested: Int, requestedWidth: Int) throws -> [String: Any] {
    let fm = FileManager.default
    guard let url = URL(string: uri), url.isFileURL else { throw failure("Only local PDF files may be opened.") }
    let source = url.standardizedFileURL.resolvingSymlinksInPath()
    let roots = [FileManager.SearchPathDirectory.documentDirectory, .cachesDirectory].compactMap {
      fm.urls(for: $0, in: .userDomainMask).first?.standardizedFileURL.resolvingSymlinksInPath()
    }
    guard roots.contains(where: { source.path.hasPrefix($0.path + "/") }) else {
      throw failure("Invalid PDF file location.")
    }
    let attributes = try source.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey])
    guard attributes.isRegularFile == true, let bytes = attributes.fileSize, (5...20 * 1024 * 1024).contains(bytes) else {
      throw failure("PDF file unavailable or too large.")
    }
    guard let pdf = CGPDFDocument(source as CFURL), pdf.numberOfPages > 0, !pdf.isEncrypted || pdf.isUnlocked else {
      throw failure("The PDF has no readable pages or requires a password.")
    }
    let number = min(max(1, requested), pdf.numberOfPages)
    guard let page = pdf.page(at: number) else { throw failure("The PDF page is unavailable.") }
    let box = page.getBoxRect(.cropBox)
    let rotated = abs(page.rotationAngle) % 180 == 90
    let w = rotated ? box.height : box.width
    let h = rotated ? box.width : box.height
    guard w.isFinite, h.isFinite, w > 0, h > 0 else { throw failure("The page dimensions are invalid.") }
    let scale = min(CGFloat(min(2000, max(300, requestedWidth))) / w, 3400 / h)
    let width = max(1, Int((w * scale).rounded()))
    let height = max(1, Int((h * scale).rounded()))
    let size = CGSize(width: width, height: height)
    guard let cache = fm.urls(for: .cachesDirectory, in: .userDomainMask).first else { throw failure("Reader cache unavailable.") }
    let directory = cache.appendingPathComponent("oasis-pdf-renders", isDirectory: true)
    try fm.createDirectory(at: directory, withIntermediateDirectories: true)
    let key = "\(source.path):\(bytes):\(attributes.contentModificationDate?.timeIntervalSince1970 ?? 0):\(number):\(width)"
    let hash = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
    let output = directory.appendingPathComponent(hash + ".jpg")
    if ((try? output.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) < 64 {
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      format.opaque = true
      let renderer = UIGraphicsImageRenderer(size: size, format: format)
      let image = renderer.image { context in
        let cg = context.cgContext
        let rect = CGRect(origin: .zero, size: size)
        cg.setFillColor(UIColor.white.cgColor)
        cg.fill(rect)
        cg.translateBy(x: 0, y: size.height)
        cg.scaleBy(x: 1, y: -1)
        cg.concatenate(page.getDrawingTransform(.cropBox, rect: rect, rotate: 0, preserveAspectRatio: true))
        cg.drawPDFPage(page)
      }
      guard let jpeg = image.jpegData(compressionQuality: 0.93) else { throw failure("The page could not be saved.") }
      try jpeg.write(to: output, options: .atomic)
    }
    try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: output.path)
    let others = (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])) ?? []
    let ordered = others.filter { $0 != output && $0.pathExtension == "jpg" }.sorted {
      ((try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) >
        ((try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
    }
    for old in ordered.dropFirst(35) { try? fm.removeItem(at: old) }
    return ["uri": output.absoluteString, "page": number, "total": pdf.numberOfPages, "width": width, "height": height]
  }
}
