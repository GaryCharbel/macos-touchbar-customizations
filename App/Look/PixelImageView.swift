//
//  PixelImageView.swift
//  Touchbar Customizations
//
//  Shows a CGImage scaled by whole points per image pixel, nearest-neighbour.
//

import AppKit

final class PixelImageView: NSView {
    var image: CGImage? {
        didSet {
            layer?.contents = image
            invalidateIntrinsicContentSize()
        }
    }

    var pointsPerPixel: Int = 1 {
        didSet { invalidateIntrinsicContentSize() }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        wantsLayer = true
        layer?.magnificationFilter = .nearest
        layer?.minificationFilter = .nearest
        layer?.contentsScale = 2
        layer?.contentsGravity = .resize
    }

    override var intrinsicContentSize: NSSize {
        guard let image else { return NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric) }
        return NSSize(width: image.width * pointsPerPixel, height: image.height * pointsPerPixel)
    }
}
