import SwiftUI

/// Where things sit inside a drawn row. The tab, the playhead over it and taps on it all use this.
struct TabRowGeometry {
    let layout: TabLayout
    let instrument: Instrument
    /// Larger text makes the rows taller, but only so far: a row still has to fit its bars across the screen.
    let factor: CGFloat

    init(layout: TabLayout, instrument: Instrument, textScale: CGFloat) {
        self.layout = layout
        self.instrument = instrument
        factor = min(textScale, 1.5)
    }

    var stringSpacing: CGFloat { 24 * factor }
    var header: CGFloat { 38 * factor }
    var labelWidth: CGFloat { 22 * factor }
    var height: CGFloat { header + stringSpacing * CGFloat(instrument.stringLabels.count) }
    var noteFont: Font { .system(size: 14 * factor, weight: .medium, design: .monospaced) }

    func stringY(_ string: Int) -> CGFloat { header + stringSpacing * (CGFloat(string) - 0.5) }

    /// Horizontal position of a fraction of the row's bars, in a row drawn `width` wide.
    func x(fraction: Double, width: CGFloat) -> CGFloat { labelWidth + (width - labelWidth) * fraction }

    func x(of time: Double, in row: TabRow, width: CGFloat) -> CGFloat {
        x(fraction: layout.x(of: time, in: row), width: width)
    }
}
