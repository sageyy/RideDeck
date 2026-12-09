import UIKit

/// A compact overview of fresh telemetry. Missing data never retains old values.
final class BMSLiveSummaryView: UIView {
    private let grid = RDAdaptiveGrid()
    private let secondary = Theme.dynamicColor(\.secondary)
    private let primary = Theme.dynamicColor(\.text)
    private var values: [ANTBMSCardConfiguration.Field: UILabel] = [:]
    private var tiles: [ANTBMSCardConfiguration.Field: UIView] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)
        let fields: [ANTBMSCardConfiguration.Field] = [.charge, .voltage, .current, .power, .temperature, .cellDelta]
        let cards: [UIView] = fields.map { field in
            let label = UIView.rd_label(field.title, size: GlassDesign.caption, color: secondary, lines: 0)
            let value = UIView.rd_label("--", size: GlassDesign.readout, color: primary)
            value.rd_useFont(size: GlassDesign.readout, monospaced: true)
            value.adjustsFontSizeToFitWidth = true
            value.minimumScaleFactor = 0.65
            let content = UIStackView(arrangedSubviews: [label, value])
            content.axis = .vertical
            content.spacing = GlassDesign.tight
            let tile = UIView.rd_card(radius: GlassDesign.controlRadius, role: .inset)
            tile.rd_fill(with: content, insets: .init(top: GlassDesign.small, left: GlassDesign.gap,
                                                       bottom: GlassDesign.small, right: GlassDesign.gap))
            tile.isAccessibilityElement = true
            tile.accessibilityLabel = field.title
            values[field] = value
            tiles[field] = tile
            return tile
        }
        grid.gridSpacing = GlassDesign.small
        grid.setItems(cards, columns: 2)
        rd_fill(with: grid)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let large = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        grid.setColumns(large || bounds.width < 245 ? 1 : 2)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func update(_ reading: ANTBMSReading?) {
        for (field, label) in values {
            let text = reading.map { field.text($0).replacingOccurrences(of: "压差 ", with: "") } ?? "--"
            label.text = text
            label.textColor = reading == nil ? secondary : primary
            tiles[field]?.accessibilityValue = reading == nil ? "没有实时数据" : text
        }
    }
}
