import SwiftUI
import UIKit

/// Recorded glyph advances match the explicit-zero-kerning model. SwiftUI
/// Text normalizes that attribute to natural kerning; UILabel retains it.
struct StudioTooltipLabel: UIViewRepresentable {
    let text: String
    let fontName: String
    let size: CGFloat
    var color: UIColor = .black

    func makeUIView(context: Context) -> UILabel {
        let label = UILabel()
        label.backgroundColor = .clear
        label.numberOfLines = 1
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.overrideUserInterfaceStyle = .light
        updateUIView(label, context: context)
        return label
    }

    func updateUIView(_ label: UILabel, context: Context) {
        let font = UIFont(name: fontName, size: size) ?? .systemFont(ofSize: size)
        label.attributedText = NSAttributedString(string: text, attributes: [
            .font: font, .foregroundColor: color, .kern: NSNumber(value: 0)
        ])
        label.accessibilityLabel = text
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UILabel, context: Context) -> CGSize? {
        let intrinsic = uiView.intrinsicContentSize
        return CGSize(width: min(proposal.width ?? intrinsic.width, intrinsic.width), height: intrinsic.height)
    }
}
