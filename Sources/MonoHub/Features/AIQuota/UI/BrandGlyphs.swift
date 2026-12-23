import AppKit

@MainActor
enum OfficialBrandIcons {

    // MARK: - Anthropic Claude (12-ray sunburst with clean optical core)

    static let claude = template(width: 16, height: 16) { context in
        drawClaude(in: context, color: CGColor(gray: 0, alpha: 1))
    }

    private nonisolated static func drawClaude(in context: CGContext, color: CGColor) {
        let center = CGPoint(x: 8.0, y: 8.0)
        let rayCount = 12

        context.setFillColor(color)
        context.setStrokeColor(color)
        context.setLineCap(.round)

        // Tighter optical core keeps rays crisp and separated at 10-12pt menu bar sizes
        context.fillEllipse(in: CGRect(x: 6.2, y: 6.2, width: 3.6, height: 3.6))

        for ray in 0..<rayCount {
            let angle = (CGFloat(ray) / CGFloat(rayCount)) * 2.0 * .pi + .pi / 12.0
            let isLong = ray.isMultiple(of: 2)
            let inner: CGFloat = 2.3
            let outer: CGFloat = isLong ? 7.2 : 5.8

            context.setLineWidth(isLong ? 1.35 : 1.1)
            context.move(to: CGPoint(x: center.x + inner * cos(angle), y: center.y + inner * sin(angle)))
            context.addLine(to: CGPoint(x: center.x + outer * cos(angle), y: center.y + outer * sin(angle)))
            context.strokePath()
        }
    }

    // MARK: - Anthropic API (Slanted geometric A\ monogram)

    static let anthropicApi = template(width: 16, height: 16) { context in
        let path = CGMutablePath()
        // Left slanted "A"
        path.move(to: CGPoint(x: 1.5, y: 2.5))
        path.addLine(to: CGPoint(x: 5.4, y: 13.5))
        path.addLine(to: CGPoint(x: 7.5, y: 13.5))
        path.addLine(to: CGPoint(x: 11.4, y: 2.5))
        path.addLine(to: CGPoint(x: 9.2, y: 2.5))
        path.addLine(to: CGPoint(x: 8.3, y: 5.2))
        path.addLine(to: CGPoint(x: 4.6, y: 5.2))
        path.addLine(to: CGPoint(x: 3.7, y: 2.5))
        path.closeSubpath()

        // Inner triangle cutout of A
        path.move(to: CGPoint(x: 5.2, y: 7.0))
        path.addLine(to: CGPoint(x: 7.7, y: 7.0))
        path.addLine(to: CGPoint(x: 6.45, y: 10.9))
        path.closeSubpath()

        // Right slanted bar "\"
        path.move(to: CGPoint(x: 9.4, y: 13.5))
        path.addLine(to: CGPoint(x: 11.5, y: 13.5))
        path.addLine(to: CGPoint(x: 14.8, y: 2.5))
        path.addLine(to: CGPoint(x: 12.7, y: 2.5))
        path.closeSubpath()

        context.setFillColor(NSColor.black.cgColor)
        context.addPath(path)
        context.fillPath(using: .evenOdd)
    }

    // MARK: - Google Antigravity (Sculpted floating arch)

    static let antigravity = template(width: 16, height: 15) { context in
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 1.7, y: 2.2))
        path.addCurve(
            to: CGPoint(x: 8.0, y: 13.8),
            control1: CGPoint(x: 3.0, y: 7.2),
            control2: CGPoint(x: 4.9, y: 13.8)
        )
        path.addCurve(
            to: CGPoint(x: 14.3, y: 2.2),
            control1: CGPoint(x: 11.1, y: 13.8),
            control2: CGPoint(x: 13.0, y: 7.2)
        )
        path.addQuadCurve(to: CGPoint(x: 12.1, y: 2.2), control: CGPoint(x: 13.4, y: 0.6))
        path.addCurve(
            to: CGPoint(x: 8.0, y: 6.8),
            control1: CGPoint(x: 11.4, y: 4.6),
            control2: CGPoint(x: 9.9, y: 6.8)
        )
        path.addCurve(
            to: CGPoint(x: 3.9, y: 2.2),
            control1: CGPoint(x: 6.1, y: 6.8),
            control2: CGPoint(x: 4.6, y: 4.6)
        )
        path.addQuadCurve(to: CGPoint(x: 1.7, y: 2.2), control: CGPoint(x: 2.6, y: 0.6))
        path.closeSubpath()

        context.setFillColor(NSColor.black.cgColor)
        context.addPath(path)
        context.fillPath()
    }

    // MARK: - OpenAI Codex (6-petal interlocking hexagonal blossom)

    static let codex = template(width: 16, height: 16) { context in
        let center = CGPoint(x: 8.0, y: 8.0)
        let radius: CGFloat = 6.5

        context.setStrokeColor(NSColor.black.cgColor)
        context.setLineWidth(1.2)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        func point(_ angle: CGFloat, _ scale: CGFloat) -> CGPoint {
            CGPoint(x: center.x + radius * scale * cos(angle), y: center.y + radius * scale * sin(angle))
        }

        for strand in 0..<6 {
            let angle = CGFloat(strand) * .pi / 3.0 + .pi / 6.0
            let path = CGMutablePath()
            path.move(to: point(angle - 0.34, 0.28))
            path.addCurve(
                to: point(angle, 0.98),
                control1: point(angle - 0.65, 0.74),
                control2: point(angle - 0.42, 1.02)
            )
            path.addCurve(
                to: point(angle + 0.34, 0.28),
                control1: point(angle + 0.42, 1.02),
                control2: point(angle + 0.65, 0.74)
            )
            context.addPath(path)
            context.strokePath()
        }
    }

    // MARK: - GitHub Copilot (Aviator visor / goggles mark)

    static let copilot = template(width: 16, height: 15) { context in
        let path = CGMutablePath()
        // Rounded helmet/goggle frame
        path.addRoundedRect(in: CGRect(x: 1.4, y: 3.0, width: 13.2, height: 8.6), cornerWidth: 3.4, cornerHeight: 3.4)
        // Left & right goggle eye cutouts
        path.addRoundedRect(in: CGRect(x: 3.4, y: 5.2, width: 3.7, height: 4.2), cornerWidth: 1.5, cornerHeight: 1.5)
        path.addRoundedRect(in: CGRect(x: 8.9, y: 5.2, width: 3.7, height: 4.2), cornerWidth: 1.5, cornerHeight: 1.5)

        context.setFillColor(NSColor.black.cgColor)
        context.addPath(path)
        context.fillPath(using: .evenOdd)

        // Subtle ear/strap tabs + top dome crest
        let details = CGMutablePath()
        details.move(to: CGPoint(x: 4.8, y: 11.6))
        details.addQuadCurve(to: CGPoint(x: 11.2, y: 11.6), control: CGPoint(x: 8.0, y: 14.1))
        context.setStrokeColor(NSColor.black.cgColor)
        context.setLineWidth(1.5)
        context.setLineCap(.round)
        context.addPath(details)
        context.strokePath()
    }

    // MARK: - Cursor (Isometric 3D faceted cube)

    static let cursor = template(width: 16, height: 16) { context in
        // Outer hexagon cube silhouette
        let top = CGPoint(x: 8.0, y: 14.8)
        let topRight = CGPoint(x: 13.9, y: 11.4)
        let bottomRight = CGPoint(x: 13.9, y: 4.6)
        let bottom = CGPoint(x: 8.0, y: 1.2)
        let bottomLeft = CGPoint(x: 2.1, y: 4.6)
        let topLeft = CGPoint(x: 2.1, y: 11.4)
        let center = CGPoint(x: 8.0, y: 8.0)

        // Full cube outline filled with faceted inner cutout for 3D depth
        let outer = CGMutablePath()
        outer.move(to: top)
        outer.addLine(to: topRight)
        outer.addLine(to: bottomRight)
        outer.addLine(to: bottom)
        outer.addLine(to: bottomLeft)
        outer.addLine(to: topLeft)
        outer.closeSubpath()

        // Inner pointer/facet triangle cutout (gives the signature Cursor 3D look in monochrome template)
        outer.move(to: top)
        outer.addLine(to: topRight)
        outer.addLine(to: center)
        outer.closeSubpath()

        context.setFillColor(NSColor.black.cgColor)
        context.addPath(outer)
        context.fillPath(using: .evenOdd)

        // Crisp isometric rib lines
        context.setStrokeColor(NSColor.black.cgColor)
        context.setLineWidth(1.1)
        context.setLineJoin(.round)
        context.move(to: top)
        context.addLine(to: topRight)
        context.addLine(to: bottomRight)
        context.addLine(to: bottom)
        context.addLine(to: bottomLeft)
        context.addLine(to: topLeft)
        context.closePath()
        context.strokePath()
    }

    // MARK: - OpenRouter (Branching split-arrow routing mark)

    static let openrouter = template(width: 16, height: 16) { context in
        context.setStrokeColor(NSColor.black.cgColor)
        context.setLineWidth(1.7)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        // Incoming stem branching to upper & lower routes
        let paths = CGMutablePath()
        paths.move(to: CGPoint(x: 1.8, y: 8.0))
        paths.addLine(to: CGPoint(x: 5.2, y: 8.0))
        paths.addCurve(to: CGPoint(x: 13.4, y: 12.2), control1: CGPoint(x: 7.8, y: 8.0), control2: CGPoint(x: 8.6, y: 12.2))

        paths.move(to: CGPoint(x: 5.2, y: 8.0))
        paths.addCurve(to: CGPoint(x: 13.4, y: 3.8), control1: CGPoint(x: 7.8, y: 8.0), control2: CGPoint(x: 8.6, y: 3.8))

        // Upper arrowhead
        paths.move(to: CGPoint(x: 11.2, y: 14.2))
        paths.addLine(to: CGPoint(x: 13.8, y: 12.2))
        paths.addLine(to: CGPoint(x: 11.2, y: 10.2))

        // Lower arrowhead
        paths.move(to: CGPoint(x: 11.2, y: 5.8))
        paths.addLine(to: CGPoint(x: 13.8, y: 3.8))
        paths.addLine(to: CGPoint(x: 11.2, y: 1.8))

        context.addPath(paths)
        context.strokePath()
    }

    // MARK: - xAI Grok (Orbital black-hole slash ring)

    static let grok = template(width: 16, height: 16) { context in
        context.setStrokeColor(NSColor.black.cgColor)
        context.setLineCap(.round)

        // Open ring arc
        context.setLineWidth(1.85)
        context.addArc(center: CGPoint(x: 8.0, y: 7.6), radius: 5.1, startAngle: 0.42, endAngle: 2.0 * .pi - 0.15, clockwise: false)
        context.strokePath()

        // Signature diagonal slash cutting through the ring
        context.setLineWidth(1.9)
        context.move(to: CGPoint(x: 3.2, y: 2.4))
        context.addLine(to: CGPoint(x: 13.6, y: 13.6))
        context.strokePath()
    }

    // MARK: - SuperGrok (Orbital slash ring + star spark)

    static let supergrok = template(width: 16, height: 16) { context in
        context.setStrokeColor(NSColor.black.cgColor)
        context.setLineCap(.round)

        context.setLineWidth(1.75)
        context.addArc(center: CGPoint(x: 7.4, y: 7.2), radius: 4.8, startAngle: 0.55, endAngle: 2.0 * .pi - 0.1, clockwise: false)
        context.strokePath()

        context.setLineWidth(1.8)
        context.move(to: CGPoint(x: 2.8, y: 2.2))
        context.addLine(to: CGPoint(x: 12.2, y: 12.4))
        context.strokePath()

        // 4-point star spark in upper-right
        let star = CGMutablePath()
        star.move(to: CGPoint(x: 12.8, y: 15.2))
        star.addQuadCurve(to: CGPoint(x: 15.0, y: 13.0), control: CGPoint(x: 13.1, y: 13.3))
        star.addQuadCurve(to: CGPoint(x: 12.8, y: 10.8), control: CGPoint(x: 13.1, y: 12.7))
        star.addQuadCurve(to: CGPoint(x: 10.6, y: 13.0), control: CGPoint(x: 12.5, y: 12.7))
        star.addQuadCurve(to: CGPoint(x: 12.8, y: 15.2), control: CGPoint(x: 12.5, y: 13.3))
        star.closeSubpath()
        context.setFillColor(NSColor.black.cgColor)
        context.addPath(star)
        context.fillPath()
    }

    // MARK: - DeepSeek (Whale mark)

    static let deepseek = template(width: 16, height: 13) { context in
        let body = CGMutablePath()
        body.move(to: CGPoint(x: 1.0, y: 6.1))
        body.addCurve(to: CGPoint(x: 8.1, y: 11.5), control1: CGPoint(x: 1.3, y: 9.7), control2: CGPoint(x: 4.7, y: 11.7))
        body.addCurve(to: CGPoint(x: 12.9, y: 8.2), control1: CGPoint(x: 10.5, y: 11.3), control2: CGPoint(x: 12.0, y: 10.0))
        body.addLine(to: CGPoint(x: 15.1, y: 11.2))
        body.addCurve(to: CGPoint(x: 14.1, y: 5.8), control1: CGPoint(x: 15.6, y: 9.3), control2: CGPoint(x: 15.2, y: 7.1))
        body.addCurve(to: CGPoint(x: 7.7, y: 1.5), control1: CGPoint(x: 13.0, y: 3.1), control2: CGPoint(x: 10.5, y: 1.5))
        body.addCurve(to: CGPoint(x: 1.0, y: 6.1), control1: CGPoint(x: 4.0, y: 1.5), control2: CGPoint(x: 1.0, y: 3.1))
        body.closeSubpath()
        body.addEllipse(in: CGRect(x: 3.5, y: 6.2, width: 1.7, height: 1.7))

        context.setFillColor(NSColor.black.cgColor)
        context.addPath(body)
        context.fillPath(using: .evenOdd)
    }

    // MARK: - Moonshot Kimi (Geometric K with dot spark)

    static let kimi = template(width: 16, height: 16) { context in
        let glyph = CGMutablePath()
        glyph.addRoundedRect(in: CGRect(x: 2.0, y: 1.8, width: 2.9, height: 12.4), cornerWidth: 1.0, cornerHeight: 1.0)
        glyph.move(to: CGPoint(x: 5.0, y: 6.8))
        glyph.addLine(to: CGPoint(x: 10.0, y: 13.0))
        glyph.addLine(to: CGPoint(x: 13.4, y: 13.0))
        glyph.addLine(to: CGPoint(x: 7.9, y: 6.3))
        glyph.addLine(to: CGPoint(x: 13.7, y: 1.8))
        glyph.addLine(to: CGPoint(x: 10.0, y: 1.8))
        glyph.addLine(to: CGPoint(x: 5.0, y: 5.8))
        glyph.closeSubpath()
        glyph.addEllipse(in: CGRect(x: 11.4, y: 11.6, width: 3.0, height: 3.0))

        context.setFillColor(NSColor.black.cgColor)
        context.addPath(glyph)
        context.fillPath()
    }

    // MARK: - Moonshot AI (Crescent moon + star)

    static let moonshot = template(width: 16, height: 16) { context in
        let moon = CGMutablePath()
        moon.addArc(center: CGPoint(x: 8.2, y: 8.0), radius: 6.0, startAngle: 0.72, endAngle: 2.0 * .pi - 0.55, clockwise: false)
        moon.addArc(center: CGPoint(x: 10.6, y: 9.0), radius: 4.7, startAngle: 2.0 * .pi - 0.85, endAngle: 1.05, clockwise: true)
        moon.closeSubpath()

        context.setFillColor(NSColor.black.cgColor)
        context.addPath(moon)
        context.fillPath()

        // 4-point star
        let star = CGMutablePath()
        star.move(to: CGPoint(x: 12.5, y: 13.6))
        star.addQuadCurve(to: CGPoint(x: 14.5, y: 11.6), control: CGPoint(x: 12.7, y: 11.8))
        star.addQuadCurve(to: CGPoint(x: 12.5, y: 9.6), control: CGPoint(x: 12.7, y: 11.4))
        star.addQuadCurve(to: CGPoint(x: 10.5, y: 11.6), control: CGPoint(x: 12.3, y: 11.4))
        star.addQuadCurve(to: CGPoint(x: 12.5, y: 13.6), control: CGPoint(x: 12.3, y: 11.8))
        star.closeSubpath()
        context.addPath(star)
        context.fillPath()
    }

    // MARK: - Z.ai GLM (Geometric Z mark)

    static let zai = template(width: 16, height: 16) { context in
        let glyph = CGMutablePath()
        glyph.move(to: CGPoint(x: 2.2, y: 14.0))
        glyph.addLine(to: CGPoint(x: 13.8, y: 14.0))
        glyph.addLine(to: CGPoint(x: 13.8, y: 11.6))
        glyph.addLine(to: CGPoint(x: 6.0, y: 4.4))
        glyph.addLine(to: CGPoint(x: 13.8, y: 4.4))
        glyph.addLine(to: CGPoint(x: 13.8, y: 2.0))
        glyph.addLine(to: CGPoint(x: 2.0, y: 2.0))
        glyph.addLine(to: CGPoint(x: 2.0, y: 4.4))
        glyph.addLine(to: CGPoint(x: 9.8, y: 11.6))
        glyph.addLine(to: CGPoint(x: 2.2, y: 11.6))
        glyph.closeSubpath()

        context.setFillColor(NSColor.black.cgColor)
        context.addPath(glyph)
        context.fillPath()
    }

    // MARK: - Ollama (Llama head silhouette)

    static let ollama = template(width: 16, height: 16) { context in
        let head = CGMutablePath()
        // Left ear
        head.addRoundedRect(in: CGRect(x: 3.2, y: 9.4, width: 3.1, height: 5.4), cornerWidth: 1.5, cornerHeight: 1.5)
        // Right ear
        head.addRoundedRect(in: CGRect(x: 9.7, y: 9.4, width: 3.1, height: 5.4), cornerWidth: 1.5, cornerHeight: 1.5)
        // Face oval
        head.addRoundedRect(in: CGRect(x: 2.5, y: 1.6, width: 11.0, height: 9.2), cornerWidth: 4.6, cornerHeight: 4.6)

        // Eyes cutout
        head.addEllipse(in: CGRect(x: 5.0, y: 6.4, width: 1.6, height: 1.6))
        head.addEllipse(in: CGRect(x: 9.4, y: 6.4, width: 1.6, height: 1.6))
        // Nose/snout cutout
        head.addRoundedRect(in: CGRect(x: 6.6, y: 3.8, width: 2.8, height: 1.8), cornerWidth: 0.9, cornerHeight: 0.9)

        context.setFillColor(NSColor.black.cgColor)
        context.addPath(head)
        context.fillPath(using: .evenOdd)
    }

    // MARK: - Command Code (Terminal prompt >_)

    static let commandcode = template(width: 16, height: 16) { context in
        let prompt = CGMutablePath()
        prompt.move(to: CGPoint(x: 2.2, y: 12.2))
        prompt.addLine(to: CGPoint(x: 7.0, y: 8.0))
        prompt.addLine(to: CGPoint(x: 2.2, y: 3.8))
        prompt.move(to: CGPoint(x: 8.8, y: 3.8))
        prompt.addLine(to: CGPoint(x: 13.8, y: 3.8))
        context.setStrokeColor(NSColor.black.cgColor)
        context.setLineWidth(1.9)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.addPath(prompt)
        context.strokePath()
    }

    // MARK: - Nous Research (Interlocking neural rings)

    static let nous = template(width: 16, height: 16) { context in
        context.setStrokeColor(NSColor.black.cgColor)
        context.setLineWidth(1.6)
        context.strokeEllipse(in: CGRect(x: 1.8, y: 4.0, width: 7.2, height: 8.0))
        context.strokeEllipse(in: CGRect(x: 7.0, y: 4.0, width: 7.2, height: 8.0))
    }

    // MARK: - DeepInfra (3 stacked isometric compute layers)

    static let deepinfra = template(width: 16, height: 16) { context in
        context.setStrokeColor(NSColor.black.cgColor)
        context.setLineWidth(1.55)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        // Top diamond
        let top = CGMutablePath()
        top.move(to: CGPoint(x: 8.0, y: 14.2))
        top.addLine(to: CGPoint(x: 14.0, y: 11.2))
        top.addLine(to: CGPoint(x: 8.0, y: 8.2))
        top.addLine(to: CGPoint(x: 2.0, y: 11.2))
        top.closeSubpath()
        context.addPath(top)
        context.strokePath()

        // Middle & bottom chevrons
        for yOffset in [5.4, 2.4] as [CGFloat] {
            context.move(to: CGPoint(x: 2.0, y: yOffset + 2.8))
            context.addLine(to: CGPoint(x: 8.0, y: yOffset))
            context.addLine(to: CGPoint(x: 14.0, y: yOffset + 2.8))
            context.strokePath()
        }
    }

    // MARK: - MiniMax (Geometric M-wave pulse)

    static let minimax = template(width: 16, height: 16) { context in
        context.setStrokeColor(NSColor.black.cgColor)
        context.setLineWidth(1.85)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        let wave = CGMutablePath()
        wave.move(to: CGPoint(x: 1.8, y: 3.4))
        wave.addLine(to: CGPoint(x: 4.4, y: 12.6))
        wave.addLine(to: CGPoint(x: 8.0, y: 6.0))
        wave.addLine(to: CGPoint(x: 11.6, y: 12.6))
        wave.addLine(to: CGPoint(x: 14.2, y: 3.4))
        context.addPath(wave)
        context.strokePath()
    }

    // MARK: - Kilo (Faceted prism K)

    static let kilo = template(width: 16, height: 16) { context in
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 8.0, y: 14.6))
        path.addLine(to: CGPoint(x: 14.2, y: 8.0))
        path.addLine(to: CGPoint(x: 8.0, y: 1.4))
        path.addLine(to: CGPoint(x: 1.8, y: 8.0))
        path.closeSubpath()
        // Inner diamond cutout
        path.move(to: CGPoint(x: 8.0, y: 10.9))
        path.addLine(to: CGPoint(x: 10.9, y: 8.0))
        path.addLine(to: CGPoint(x: 8.0, y: 5.1))
        path.addLine(to: CGPoint(x: 5.1, y: 8.0))
        path.closeSubpath()

        context.setFillColor(NSColor.black.cgColor)
        context.addPath(path)
        context.fillPath(using: .evenOdd)
    }

    // MARK: - Novita (Four-point nova star + spark)

    static let novita = template(width: 16, height: 16) { context in
        let star = CGMutablePath()
        star.move(to: CGPoint(x: 7.4, y: 14.6))
        star.addQuadCurve(to: CGPoint(x: 13.6, y: 8.4), control: CGPoint(x: 8.0, y: 9.0))
        star.addQuadCurve(to: CGPoint(x: 7.4, y: 2.2), control: CGPoint(x: 8.0, y: 7.8))
        star.addQuadCurve(to: CGPoint(x: 1.2, y: 8.4), control: CGPoint(x: 6.8, y: 7.8))
        star.addQuadCurve(to: CGPoint(x: 7.4, y: 14.6), control: CGPoint(x: 6.8, y: 9.0))
        star.closeSubpath()
        star.addEllipse(in: CGRect(x: 11.8, y: 11.8, width: 2.8, height: 2.8))

        context.setFillColor(NSColor.black.cgColor)
        context.addPath(star)
        context.fillPath()
    }

    // MARK: - OrcaRouter (Sweeping fin & wave)

    static let orcarouter = template(width: 16, height: 16) { context in
        let fin = CGMutablePath()
        fin.move(to: CGPoint(x: 2.2, y: 3.4))
        fin.addCurve(to: CGPoint(x: 11.4, y: 13.8), control1: CGPoint(x: 3.0, y: 9.6), control2: CGPoint(x: 6.8, y: 13.4))
        fin.addCurve(to: CGPoint(x: 10.6, y: 6.8), control1: CGPoint(x: 9.8, y: 11.0), control2: CGPoint(x: 9.8, y: 8.6))
        fin.addCurve(to: CGPoint(x: 14.0, y: 3.4), control1: CGPoint(x: 11.6, y: 5.0), control2: CGPoint(x: 13.0, y: 4.0))
        fin.closeSubpath()

        context.setFillColor(NSColor.black.cgColor)
        context.addPath(fin)
        context.fillPath()
    }

    // MARK: - Alibaba Model Studio (Hexagonal studio frame)

    static let modelstudio = template(width: 16, height: 16) { context in
        let hex = CGMutablePath()
        let center = CGPoint(x: 8.0, y: 8.0)
        let r: CGFloat = 6.2
        for i in 0..<6 {
            let a = CGFloat(i) * .pi / 3.0 - .pi / 6.0
            let pt = CGPoint(x: center.x + r * cos(a), y: center.y + r * sin(a))
            if i == 0 { hex.move(to: pt) } else { hex.addLine(to: pt) }
        }
        hex.closeSubpath()

        context.setStrokeColor(NSColor.black.cgColor)
        context.setLineWidth(1.6)
        context.setLineJoin(.round)
        context.addPath(hex)
        context.strokePath()

        context.setFillColor(NSColor.black.cgColor)
        context.fillEllipse(in: CGRect(x: 5.6, y: 5.6, width: 4.8, height: 4.8))
    }

    // MARK: - OpenCode Go (Code brackets with slash </>)

    static let opencodeGo = template(width: 16, height: 16) { context in
        context.setStrokeColor(NSColor.black.cgColor)
        context.setLineWidth(1.7)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        let p = CGMutablePath()
        // <
        p.move(to: CGPoint(x: 5.2, y: 11.6))
        p.addLine(to: CGPoint(x: 1.8, y: 8.0))
        p.addLine(to: CGPoint(x: 5.2, y: 4.4))
        // >
        p.move(to: CGPoint(x: 10.8, y: 11.6))
        p.addLine(to: CGPoint(x: 14.2, y: 8.0))
        p.addLine(to: CGPoint(x: 10.8, y: 4.4))
        // /
        p.move(to: CGPoint(x: 9.2, y: 12.4))
        p.addLine(to: CGPoint(x: 6.8, y: 3.6))

        context.addPath(p)
        context.strokePath()
    }

    // MARK: - Kiro (Ghost/visor silhouette)

    static let kiro = template(width: 16, height: 16) { context in
        let ghost = CGMutablePath()
        ghost.move(to: CGPoint(x: 2.6, y: 2.4))
        ghost.addLine(to: CGPoint(x: 2.6, y: 8.6))
        ghost.addCurve(to: CGPoint(x: 13.4, y: 8.6), control1: CGPoint(x: 2.6, y: 15.0), control2: CGPoint(x: 13.4, y: 15.0))
        ghost.addLine(to: CGPoint(x: 13.4, y: 2.4))
        ghost.addLine(to: CGPoint(x: 10.6, y: 4.2))
        ghost.addLine(to: CGPoint(x: 8.0, y: 2.0))
        ghost.addLine(to: CGPoint(x: 5.4, y: 4.2))
        ghost.closeSubpath()

        // Eyes cutout
        ghost.addEllipse(in: CGRect(x: 5.3, y: 8.0, width: 1.7, height: 2.3))
        ghost.addEllipse(in: CGRect(x: 9.0, y: 8.0, width: 1.7, height: 2.3))

        context.setFillColor(NSColor.black.cgColor)
        context.addPath(ghost)
        context.fillPath(using: .evenOdd)
    }

    // MARK: - Direct Vector Rendering (Zero Offscreen Layer Overhead)

    /// Renders the provider glyph directly as vector geometry into `context`, tinted with `color`.
    /// Avoids intermediate transparency-layer rasterization so icons stay razor-sharp on Retina menu bars.
    static func draw(_ provider: ProviderType, in context: CGContext, rect: CGRect, color: NSColor) {
        let icon = provider.brandIcon
        let native = icon.size
        guard native.width > 0, native.height > 0, rect.width > 0, rect.height > 0 else { return }

        let scale = min(rect.width / native.width, rect.height / native.height)
        let drawW = ((native.width * scale) * 2).rounded() / 2
        let drawH = ((native.height * scale) * 2).rounded() / 2
        let target = CGRect(
            x: ((rect.midX - drawW / 2) * 2).rounded() / 2,
            y: ((rect.midY - drawH / 2) * 2).rounded() / 2,
            width: drawW,
            height: drawH
        )

        // Fast path for Claude (direct colored vector without mask/layer)
        if provider == .claude {
            context.saveGState()
            context.setAllowsAntialiasing(true)
            context.setShouldAntialias(true)
            context.translateBy(x: target.minX, y: target.minY)
            context.scaleBy(x: target.width / native.width, y: target.height / native.height)
            drawClaude(in: context, color: color.cgColor)
            context.restoreGState()
            return
        }

        // For all template glyphs: if drawing in black (template mode), draw vector directly without any layer
        if color == .black {
            context.saveGState()
            context.setAllowsAntialiasing(true)
            context.setShouldAntialias(true)
            context.interpolationQuality = .high
            icon.draw(in: target)
            context.restoreGState()
            return
        }

        // Colored tint mode (warning/critical/non-template): use CGContext clip-to-mask or transparency layer
        context.saveGState()
        context.setAllowsAntialiasing(true)
        context.setShouldAntialias(true)
        context.interpolationQuality = .high
        context.beginTransparencyLayer(in: target, auxiliaryInfo: nil)
        icon.draw(in: target)
        context.setBlendMode(.sourceAtop)
        context.setFillColor(color.cgColor)
        context.fill(target)
        context.endTransparencyLayer()
        context.restoreGState()
    }

    // MARK: - Template Builder

    private static func template(
        width: CGFloat,
        height: CGFloat,
        draw: @escaping @Sendable (CGContext) -> Void
    ) -> NSImage {
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { dstRect in
            guard let context = NSGraphicsContext.current?.cgContext,
                  width > 0, height > 0 else { return false }
            context.saveGState()
            context.setAllowsAntialiasing(true)
            context.setShouldAntialias(true)
            context.translateBy(x: dstRect.minX, y: dstRect.minY)
            context.scaleBy(x: dstRect.width / width, y: dstRect.height / height)
            draw(context)
            context.restoreGState()
            return true
        }
        image.isTemplate = true
        return image
    }
}
