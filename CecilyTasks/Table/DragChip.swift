import AppKit
import SwiftUI
import TasksCore
import UniformTypeIdentifiers

/// What dragged rows look like under the pointer: a circle and the item's title, or how many
/// there are, in a capsule.
enum DragChip {
    static func image(title: String, appearance: NSAppearance) -> NSImage {
        let font = RowStyle.detail
        let symbol = NSImage(systemSymbolName: "circle", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: font.pointSize, weight: .regular))
        let symbolSize = symbol?.size ?? NSSize(width: 12, height: 12)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let textHeight = ceil(font.boundingRectForFont.height)
        let textWidth = min(ceil((title as NSString).size(withAttributes: [.font: font]).width) + 2, 240)
        let height = textHeight + 10
        let size = NSSize(width: 10 + symbolSize.width + 6 + textWidth + 10, height: height)
        return NSImage(size: size, flipped: false) { bounds in
            appearance.performAsCurrentDrawingAppearance {
                let capsule = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: height / 2, yRadius: height / 2)
                NSColor.windowBackgroundColor.withAlphaComponent(0.95).setFill()
                capsule.fill()
                NSColor.separatorColor.setStroke()
                capsule.stroke()
                if let symbol {
                    let tinted = NSImage(size: symbolSize, flipped: false) { rect in
                        symbol.draw(in: rect)
                        NSColor.labelColor.set()
                        rect.fill(using: .sourceAtop)
                        return true
                    }
                    tinted.draw(in: NSRect(x: 10, y: (height - symbolSize.height) / 2, width: symbolSize.width, height: symbolSize.height))
                }
                let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph]
                (title as NSString).draw(
                    with: NSRect(x: 10 + symbolSize.width + 6, y: (height - textHeight) / 2, width: textWidth, height: textHeight),
                    options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attributes)
            }
            return true
        }
    }
}
