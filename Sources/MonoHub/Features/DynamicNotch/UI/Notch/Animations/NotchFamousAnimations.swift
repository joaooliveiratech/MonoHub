import SwiftUI

extension NotchIdleAnimationView {

    // MARK: - Super Mario (Coins & ? Block)

    func superMarioCanvas(
        t: Double,
        snapshot: IdleInteractionSnapshot,
        isRightWing: Bool,
        compact: Bool
    ) -> some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let groundY = h - 3.5

            // Brick ground strip
            ctx.fill(
                Path(CGRect(x: 0, y: groundY, width: w, height: 2.5)),
                with: .color(Color(red: 0.78, green: 0.36, blue: 0.16))
            )

            if !isRightWing {
                // Left wing (or compact): Mario jumping to hit a golden ? block
                let cycle = (t * (snapshot.isActiveNow ? 1.55 : 0.75)).truncatingRemainder(dividingBy: 1.0)
                let jumpCurve = sin(min(cycle * 2.0, 1.0) * .pi)
                let marioX = w * 0.44
                let jumpY = CGFloat(jumpCurve) * 7.5
                let blockBump: CGFloat = (cycle > 0.20 && cycle < 0.42) ? -2.2 : 0

                // Golden ? block
                let blockSize: CGFloat = compact ? 8.5 : 9.5
                let blockRect = CGRect(x: marioX - blockSize / 2, y: 2.5 + blockBump, width: blockSize, height: blockSize)
                ctx.fill(Path(roundedRect: blockRect, cornerRadius: 1.6), with: .color(Color(red: 1.0, green: 0.76, blue: 0.12)))
                ctx.stroke(Path(roundedRect: blockRect, cornerRadius: 1.6), with: .color(Color(red: 0.65, green: 0.38, blue: 0.05)), lineWidth: 0.8)

                let qMark = Text("?")
                    .font(.system(size: compact ? 6.5 : 7.5, weight: .black, design: .rounded))
                    .foregroundStyle(Color(red: 0.42, green: 0.20, blue: 0.02))
                ctx.draw(qMark, at: CGPoint(x: blockRect.midX, y: blockRect.midY))

                // Popping coin above/beside block
                if cycle > 0.22 && cycle < 0.78 {
                    let coinPhase = (cycle - 0.22) / 0.56
                    let coinY = blockRect.minY - CGFloat(sin(coinPhase * .pi)) * 5.0
                    let coinW = max(1.5, 4.2 * abs(cos(coinPhase * .pi * 2.0)))
                    let coinRect = CGRect(x: marioX + blockSize * 0.78 - coinW / 2, y: max(1.5, coinY + 2), width: coinW, height: 5.2)
                    ctx.fill(Path(ellipseIn: coinRect), with: .color(.yellow))
                }

                // Mini Mario silhouette (red cap, peach face, blue overalls)
                let my = groundY - jumpY
                // Overalls
                ctx.fill(Path(roundedRect: CGRect(x: marioX - 3.2, y: my - 4.5, width: 6.4, height: 4.5), cornerRadius: 1), with: .color(.blue))
                // Face
                ctx.fill(Path(roundedRect: CGRect(x: marioX - 2.6, y: my - 7.8, width: 5.2, height: 3.6), cornerRadius: 1), with: .color(Color(red: 1.0, green: 0.80, blue: 0.62)))
                // Red Cap
                ctx.fill(Path(roundedRect: CGRect(x: marioX - 3.4, y: my - 9.6, width: 7.4, height: 2.3), cornerRadius: 1), with: .color(.red))
            } else {
                // Right wing: Green warp pipe + spinning coins / mushroom
                let pipeX = max(12, w - 16)
                let pipeBody = CGRect(x: pipeX - 5.5, y: groundY - 8.5, width: 11, height: 8.5)
                let pipeLip = CGRect(x: pipeX - 7.0, y: groundY - 11.2, width: 14, height: 3.2)
                ctx.fill(Path(roundedRect: pipeBody, cornerRadius: 1), with: .color(Color(red: 0.14, green: 0.74, blue: 0.26)))
                ctx.fill(Path(roundedRect: pipeLip, cornerRadius: 1.2), with: .color(Color(red: 0.22, green: 0.86, blue: 0.34)))
                // Pipe highlight
                ctx.fill(Path(CGRect(x: pipeX - 3.5, y: groundY - 8.5, width: 2.0, height: 8.5)), with: .color(.white.opacity(0.28)))

                // Floating spinning coins
                for i in 0..<2 {
                    let cx = 10 + CGFloat(i) * 14
                    guard cx + 6 < pipeX - 8 else { continue }
                    let bob = CGFloat(sin(t * 3.8 + Double(i) * 1.4) * 2.0)
                    let spinW = max(1.6, 4.6 * abs(cos(t * 3.2 + Double(i))))
                    let rect = CGRect(x: cx - spinW / 2, y: h * 0.36 + bob, width: spinW, height: 6.2)
                    ctx.fill(Path(ellipseIn: rect), with: .color(.yellow))
                }
            }
        }
    }

    // MARK: - Sonic the Hedgehog (Speed Dash & Golden Rings)

    func sonicCanvas(
        t: Double,
        snapshot: IdleInteractionSnapshot,
        isRightWing: Bool,
        compact: Bool
    ) -> some View {
        Canvas { ctx, size in
            drawSonicScene(ctx: &ctx, size: size, t: t, snapshot: snapshot, showSonic: isRightWing || compact)
        }
    }

    func sonicFullScene(t: Double, snapshot: IdleInteractionSnapshot) -> some View {
        Canvas { ctx, size in
            drawSonicScene(ctx: &ctx, size: size, t: t, snapshot: snapshot, showSonic: true)
        }
    }

    private func drawSonicScene(
        ctx: inout GraphicsContext,
        size: CGSize,
        t: Double,
        snapshot: IdleInteractionSnapshot,
        showSonic: Bool
    ) {
        let w = size.width
        let h = size.height
        let cy = h * 0.54
        let speedBoost = snapshot.isActiveNow ? 1.8 : 0.85

        // Speed lines streaming left
        for i in 0..<3 {
            let lx = w - CGFloat((t * 42.0 * speedBoost + Double(i * 27)).truncatingRemainder(dividingBy: Double(max(18, w + 16))))
            let ly = cy - 5 + CGFloat(i) * 5
            ctx.fill(
                Path(roundedRect: CGRect(x: lx, y: ly, width: 10, height: 1.2), cornerRadius: 0.6),
                with: .color(Color.cyan.opacity(0.45))
            )
        }

        // Golden spinning rings
        let ringCount = max(2, min(4, Int(w / 18)))
        for i in 0..<ringCount {
            let rx = w - CGFloat((t * 24.0 * speedBoost + Double(i) * Double(w) / Double(ringCount)).truncatingRemainder(dividingBy: Double(max(14, w))))
            let ry = cy + CGFloat(sin(t * 3.0 + Double(i)) * 2.5)
            let rw = max(2.2, 6.2 * abs(cos(t * 4.5 + Double(i))))
            let ringRect = CGRect(x: rx - rw / 2, y: ry - 3.2, width: rw, height: 6.4)
            ctx.stroke(Path(ellipseIn: ringRect), with: .color(.yellow), lineWidth: 1.6)
        }

        if showSonic {
            let sonicX = min(w * 0.68, w - 13)
            let bounce = CGFloat(sin(t * 10.0 * speedBoost) * (snapshot.isActiveNow ? 1.8 : 0.8))
            let sy = cy + bounce

            // Spin-dash blue energy trail
            let trailRect = CGRect(x: sonicX - 18, y: sy - 4.5, width: 16, height: 9)
            ctx.fill(
                Path(ellipseIn: trailRect),
                with: .linearGradient(
                    Gradient(colors: [Color.cyan.opacity(0.0), Color.blue.opacity(0.65)]),
                    startPoint: CGPoint(x: trailRect.minX, y: sy),
                    endPoint: CGPoint(x: trailRect.maxX, y: sy)
                )
            )

            // Sonic spin ball / head
            let r: CGFloat = 5.8
            ctx.fill(Path(ellipseIn: CGRect(x: sonicX - r, y: sy - r, width: r * 2, height: r * 2)), with: .color(Color(red: 0.12, green: 0.45, blue: 1.0)))

            // Spikes trailing left
            var spikes = Path()
            spikes.move(to: CGPoint(x: sonicX - 2, y: sy - 5.5))
            spikes.addLine(to: CGPoint(x: sonicX - 9.5, y: sy - 4.2))
            spikes.addLine(to: CGPoint(x: sonicX - 4.5, y: sy - 0.5))
            spikes.addLine(to: CGPoint(x: sonicX - 10.0, y: sy + 1.8))
            spikes.addLine(to: CGPoint(x: sonicX - 3.0, y: sy + 4.5))
            spikes.closeSubpath()
            ctx.fill(spikes, with: .color(Color(red: 0.12, green: 0.45, blue: 1.0)))

            // Iconic green eye
            ctx.fill(Path(ellipseIn: CGRect(x: sonicX + 1.2, y: sy - 2.6, width: 2.6, height: 3.6)), with: .color(.white))
            ctx.fill(Path(ellipseIn: CGRect(x: sonicX + 2.2, y: sy - 1.6, width: 1.3, height: 1.8)), with: .color(.green))

            // Red sneakers blur
            let shoeShift = CGFloat(sin(t * 16.0) * 2.0)
            ctx.fill(Path(roundedRect: CGRect(x: sonicX - 4 + shoeShift, y: sy + 4.6, width: 5.5, height: 2.4), cornerRadius: 1.2), with: .color(.red))
        }
    }

    // MARK: - The Legend of Zelda (Triforce, Navi & Master Sword)

    func zeldaCanvas(
        t: Double,
        snapshot: IdleInteractionSnapshot,
        isRightWing: Bool,
        compact: Bool
    ) -> some View {
        Canvas { ctx, size in
            if compact {
                drawZeldaFull(ctx: &ctx, size: size, t: t, snapshot: snapshot)
            } else if !isRightWing {
                drawZeldaTriforceWing(ctx: &ctx, size: size, t: t, snapshot: snapshot)
            } else {
                drawZeldaMasterSwordWing(ctx: &ctx, size: size, t: t, snapshot: snapshot)
            }
        }
    }

    func zeldaFullScene(t: Double, snapshot: IdleInteractionSnapshot) -> some View {
        Canvas { ctx, size in
            drawZeldaFull(ctx: &ctx, size: size, t: t, snapshot: snapshot)
        }
    }

    private func drawZeldaTriforceWing(
        ctx: inout GraphicsContext,
        size: CGSize,
        t: Double,
        snapshot: IdleInteractionSnapshot
    ) {
        let w = size.width
        let h = size.height
        let cx = w * 0.44
        let cy = h * 0.54
        let pulse = 0.78 + 0.22 * sin(t * (snapshot.isActiveNow ? 5.2 : 2.4))
        let hoverY = CGFloat(sin(t * 2.8) * 1.4)

        // Golden aura behind Triforce
        let auraR: CGFloat = 11.5
        ctx.fill(
            Path(ellipseIn: CGRect(x: cx - auraR, y: cy + hoverY - auraR * 0.85, width: auraR * 2, height: auraR * 1.7)),
            with: .color(Color.yellow.opacity(0.20 * pulse))
        )

        // 3 Triforce golden triangles (Power, Wisdom, Courage)
        let triH: CGFloat = 6.2
        let triW: CGFloat = 7.2
        let goldLight = Color(red: 1.0, green: 0.92, blue: 0.35)
        let goldDeep = Color(red: 0.96, green: 0.72, blue: 0.12)
        let centers: [(CGPoint, Color)] = [
            (CGPoint(x: cx, y: cy + hoverY - triH * 0.55), goldLight),
            (CGPoint(x: cx - triW * 0.54, y: cy + hoverY + triH * 0.48), goldDeep),
            (CGPoint(x: cx + triW * 0.54, y: cy + hoverY + triH * 0.48), goldLight)
        ]
        for (pt, col) in centers {
            var tri = Path()
            tri.move(to: CGPoint(x: pt.x, y: pt.y - triH * 0.52))
            tri.addLine(to: CGPoint(x: pt.x + triW * 0.48, y: pt.y + triH * 0.48))
            tri.addLine(to: CGPoint(x: pt.x - triW * 0.48, y: pt.y + triH * 0.48))
            tri.closeSubpath()
            ctx.fill(tri, with: .color(col.opacity(0.95)))
        }

        // Fairy Navi orbiting with fluttering wings
        let naviAngle = t * (snapshot.isActiveNow ? 3.4 : 1.8)
        let nx = cx + CGFloat(cos(naviAngle) * min(16.0, w * 0.32))
        let ny = cy + CGFloat(sin(naviAngle * 1.5) * 5.2)
        let wingFlap = CGFloat(sin(t * 22.0) * 1.6)
        ctx.fill(
            Path(ellipseIn: CGRect(x: nx - 5.2, y: ny - 2.6 - wingFlap * 0.4, width: 3.4, height: 2.0)),
            with: .color(.white.opacity(0.80))
        )
        ctx.fill(
            Path(ellipseIn: CGRect(x: nx + 1.8, y: ny - 2.6 + wingFlap * 0.4, width: 3.4, height: 2.0)),
            with: .color(.white.opacity(0.80))
        )
        ctx.fill(Path(ellipseIn: CGRect(x: nx - 3.6, y: ny - 3.6, width: 7.2, height: 7.2)), with: .color(.cyan.opacity(0.35)))
        ctx.fill(Path(ellipseIn: CGRect(x: nx - 2.1, y: ny - 2.1, width: 4.2, height: 4.2)), with: .color(.white))
    }

    private func drawZeldaMasterSwordWing(
        ctx: inout GraphicsContext,
        size: CGSize,
        t: Double,
        snapshot: IdleInteractionSnapshot
    ) {
        let w = size.width
        let h = size.height
        let cy = h * 0.52
        let sx = max(16, w * 0.54)
        let pulse = 0.7 + 0.3 * sin(t * (snapshot.isActiveNow ? 6.0 : 2.5))

        // Emerald Kokiri sparkles
        for i in 0..<4 {
            let angle = t * 1.4 + Double(i) * 1.57
            let px = sx + CGFloat(cos(angle) * min(18.0, w * 0.36))
            let py = cy + CGFloat(sin(angle * 1.3) * (h * 0.28))
            let r: CGFloat = (i % 2 == 0) ? 1.8 : 1.3
            ctx.fill(
                Path(ellipseIn: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)),
                with: .color((i % 2 == 0 ? Color.mint : Color.cyan).opacity(0.75 * pulse))
            )
        }

        // Master Sword horizontal blade pointing left with glowing rune sheen
        let bladeLen = min(22.0, w * 0.45)
        let hiltX = sx + bladeLen * 0.25
        let tipX = hiltX - bladeLen

        // Radiant blade glow
        if snapshot.isActiveNow {
            ctx.fill(
                Path(roundedRect: CGRect(x: tipX - 2, y: cy - 3.2, width: bladeLen + 4, height: 6.4), cornerRadius: 3),
                with: .color(.cyan.opacity(0.24 * pulse))
            )
        }

        // Steel blade
        var blade = Path()
        blade.move(to: CGPoint(x: hiltX, y: cy - 2.0))
        blade.addLine(to: CGPoint(x: tipX + 3.5, y: cy - 1.6))
        blade.addLine(to: CGPoint(x: tipX, y: cy))
        blade.addLine(to: CGPoint(x: tipX + 3.5, y: cy + 1.6))
        blade.addLine(to: CGPoint(x: hiltX, y: cy + 2.0))
        blade.closeSubpath()
        ctx.fill(blade, with: .color(Color(red: 0.85, green: 0.94, blue: 1.0)))

        // Winged royal blue crossguard
        var guardPath = Path()
        guardPath.move(to: CGPoint(x: hiltX - 1.5, y: cy - 6.2))
        guardPath.addLine(to: CGPoint(x: hiltX + 2.2, y: cy - 2.2))
        guardPath.addLine(to: CGPoint(x: hiltX + 2.2, y: cy + 2.2))
        guardPath.addLine(to: CGPoint(x: hiltX - 1.5, y: cy + 6.2))
        guardPath.addLine(to: CGPoint(x: hiltX + 0.5, y: cy))
        guardPath.closeSubpath()
        ctx.fill(guardPath, with: .color(Color(red: 0.25, green: 0.42, blue: 0.96)))

        // Golden gem + green grip + golden pommel
        ctx.fill(Path(ellipseIn: CGRect(x: hiltX - 0.8, y: cy - 1.4, width: 2.8, height: 2.8)), with: .color(.yellow))
        ctx.fill(Path(roundedRect: CGRect(x: hiltX + 2.0, y: cy - 1.3, width: 6.2, height: 2.6), cornerRadius: 1), with: .color(Color(red: 0.16, green: 0.72, blue: 0.42)))
        ctx.fill(Path(ellipseIn: CGRect(x: hiltX + 7.4, y: cy - 1.9, width: 3.4, height: 3.8)), with: .color(.yellow))
    }

    private func drawZeldaFull(
        ctx: inout GraphicsContext,
        size: CGSize,
        t: Double,
        snapshot: IdleInteractionSnapshot
    ) {
        let halfW = size.width * 0.5
        drawZeldaTriforceWing(ctx: &ctx, size: CGSize(width: halfW, height: size.height), t: t, snapshot: snapshot)
        ctx.translateBy(x: halfW, y: 0)
        drawZeldaMasterSwordWing(ctx: &ctx, size: CGSize(width: halfW, height: size.height), t: t, snapshot: snapshot)
    }

    // MARK: - Lord of the Rings (Gandalf vs Balrog on Bridge of Khazad-dûm)

    func gandalfVsBalrogCanvas(
        t: Double,
        snapshot: IdleInteractionSnapshot,
        isRightWing: Bool,
        compact: Bool
    ) -> some View {
        Canvas { ctx, size in
            if compact {
                drawKhazadDumFull(ctx: &ctx, size: size, t: t, snapshot: snapshot)
            } else if !isRightWing {
                drawGandalfWing(ctx: &ctx, size: size, t: t, snapshot: snapshot)
            } else {
                drawBalrogWing(ctx: &ctx, size: size, t: t, snapshot: snapshot)
            }
        }
    }

    func gandalfVsBalrogFullScene(t: Double, snapshot: IdleInteractionSnapshot) -> some View {
        Canvas { ctx, size in
            drawKhazadDumFull(ctx: &ctx, size: size, t: t, snapshot: snapshot)
        }
    }

    private func drawGandalfWing(
        ctx: inout GraphicsContext,
        size: CGSize,
        t: Double,
        snapshot: IdleInteractionSnapshot
    ) {
        let w = size.width
        let h = size.height
        let groundY = h - 3.0
        let pulse = 0.72 + 0.28 * sin(t * (snapshot.isActiveNow ? 7.5 : 3.2))

        // Stone Bridge of Khazad-dûm
        ctx.fill(Path(CGRect(x: 0, y: groundY, width: w, height: 2.5)), with: .color(Color(white: 0.36)))

        let gx = min(18, w * 0.34)
        // Gandalf robe & cloak
        var cloak = Path()
        cloak.move(to: CGPoint(x: gx - 5.2, y: groundY))
        cloak.addLine(to: CGPoint(x: gx - 2.6, y: groundY - 10.0))
        cloak.addLine(to: CGPoint(x: gx + 3.0, y: groundY - 10.0))
        cloak.addLine(to: CGPoint(x: gx + 4.8, y: groundY))
        cloak.closeSubpath()
        ctx.fill(cloak, with: .color(Color(white: 0.86)))

        // Pointed Wizard Hat
        var hat = Path()
        hat.move(to: CGPoint(x: gx - 6.2, y: groundY - 10.0))
        hat.addLine(to: CGPoint(x: gx - 1.2, y: groundY - 16.5))
        hat.addLine(to: CGPoint(x: gx + 5.8, y: groundY - 10.0))
        hat.closeSubpath()
        ctx.fill(hat, with: .color(Color(white: 0.56)))

        // Wizard Staff + Radiant White-Gold Light Crystal
        let staffX = gx + 7.2
        let staffTopY = groundY - 14.5 + CGFloat(sin(t * 4.0) * (snapshot.isActiveNow ? 1.2 : 0.4))
        var staff = Path()
        staff.move(to: CGPoint(x: staffX, y: groundY))
        staff.addLine(to: CGPoint(x: staffX, y: staffTopY))
        ctx.stroke(staff, with: .color(Color(red: 0.72, green: 0.58, blue: 0.38)), lineWidth: 1.5)

        let crystalR: CGFloat = CGFloat(4.2 + pulse * 2.6)
        ctx.fill(
            Path(ellipseIn: CGRect(x: staffX - crystalR * 1.5, y: staffTopY - crystalR * 1.5, width: crystalR * 3.0, height: crystalR * 3.0)),
            with: .color(Color(red: 0.80, green: 0.94, blue: 1.0).opacity(0.32 * pulse))
        )
        ctx.fill(
            Path(ellipseIn: CGRect(x: staffX - 2.4, y: staffTopY - 2.4, width: 4.8, height: 4.8)),
            with: .color(.white)
        )

        // Radiant protective shield arc ("You Shall Not Pass!")
        let shieldX = min(w - 5, staffX + 12)
        if shieldX > staffX + 4 {
            var shield = Path()
            shield.addArc(
                center: CGPoint(x: staffX + 3, y: groundY - 8),
                radius: max(7, shieldX - staffX),
                startAngle: .degrees(-55),
                endAngle: .degrees(45),
                clockwise: false
            )
            ctx.stroke(
                shield,
                with: .color(Color(red: 0.86, green: 0.96, blue: 1.0).opacity(0.80 * pulse)),
                style: StrokeStyle(lineWidth: snapshot.isActiveNow ? 2.2 : 1.4, lineCap: .round)
            )
        }
    }

    private func drawBalrogWing(
        ctx: inout GraphicsContext,
        size: CGSize,
        t: Double,
        snapshot: IdleInteractionSnapshot
    ) {
        let w = size.width
        let h = size.height
        let groundY = h - 3.0
        let pulse = 0.74 + 0.26 * sin(t * (snapshot.isActiveNow ? 8.2 : 3.6))

        // Stone Bridge of Khazad-dûm
        ctx.fill(Path(CGRect(x: 0, y: groundY, width: w, height: 2.5)), with: .color(Color(white: 0.36)))

        let bx = max(18, w - 15)

        // Blazing shadow-and-flame aura
        let auraR: CGFloat = CGFloat(9.5 + pulse * 2.5)
        ctx.fill(
            Path(ellipseIn: CGRect(x: bx - auraR, y: groundY - 12 - auraR * 0.5, width: auraR * 2, height: auraR * 1.4)),
            with: .color(Color(red: 1.0, green: 0.26, blue: 0.04).opacity(0.36 * pulse))
        )

        // Balrog silhouette + flaming mane
        var body = Path()
        body.move(to: CGPoint(x: bx - 7.0, y: groundY))
        body.addLine(to: CGPoint(x: bx - 5.5, y: groundY - 12.5))
        body.addLine(to: CGPoint(x: bx, y: groundY - 15.5))
        body.addLine(to: CGPoint(x: bx + 6.5, y: groundY - 11.5))
        body.addLine(to: CGPoint(x: bx + 7.5, y: groundY))
        body.closeSubpath()
        ctx.fill(body, with: .color(Color(red: 0.16, green: 0.06, blue: 0.05)))

        // Curved demon horns
        var horns = Path()
        horns.move(to: CGPoint(x: bx - 4.0, y: groundY - 12.5))
        horns.addQuadCurve(to: CGPoint(x: bx - 8.2, y: groundY - 17.0), control: CGPoint(x: bx - 7.5, y: groundY - 13.0))
        horns.move(to: CGPoint(x: bx + 3.2, y: groundY - 12.5))
        horns.addQuadCurve(to: CGPoint(x: bx + 7.6, y: groundY - 17.0), control: CGPoint(x: bx + 7.0, y: groundY - 13.0))
        ctx.stroke(horns, with: .color(.orange), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))

        // Glowing molten eyes
        ctx.fill(Path(ellipseIn: CGRect(x: bx - 3.6, y: groundY - 11.5, width: 2.0, height: 1.5)), with: .color(.yellow))
        ctx.fill(Path(ellipseIn: CGRect(x: bx - 0.5, y: groundY - 11.5, width: 2.0, height: 1.5)), with: .color(.yellow))

        // Fiery whip lashing left toward Gandalf
        let whipStart = CGPoint(x: bx - 5.5, y: groundY - 7.5)
        let whipEndX = max(3.0, bx - min(24.0, w * 0.56))
        let whipWave = CGFloat(sin(t * (snapshot.isActiveNow ? 10.0 : 4.5)) * 4.2)
        var whip = Path()
        whip.move(to: whipStart)
        whip.addCurve(
            to: CGPoint(x: whipEndX, y: groundY - 8.0 + whipWave * 0.6),
            control1: CGPoint(x: (whipStart.x + whipEndX) * 0.62, y: groundY - 15.0 + whipWave),
            control2: CGPoint(x: (whipStart.x + whipEndX) * 0.35, y: groundY - 2.0 - whipWave)
        )
        ctx.stroke(whip, with: .color(Color(red: 1.0, green: 0.42, blue: 0.05)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        ctx.stroke(whip, with: .color(.yellow.opacity(0.85)), style: StrokeStyle(lineWidth: 0.9, lineCap: .round))

        // Flying flame embers
        for i in 0..<3 {
            let phase = (t * 0.9 + Double(i) * 0.33).truncatingRemainder(dividingBy: 1.0)
            let ex = bx - 8 - CGFloat(phase) * max(8, bx - 12)
            let ey = groundY - 4 - CGFloat(sin(phase * .pi) * 10.0)
            ctx.fill(Path(ellipseIn: CGRect(x: ex, y: ey, width: 2.0, height: 2.0)), with: .color(i % 2 == 0 ? .orange : .yellow))
        }
    }

    private func drawKhazadDumFull(
        ctx: inout GraphicsContext,
        size: CGSize,
        t: Double,
        snapshot: IdleInteractionSnapshot
    ) {
        let halfW = size.width * 0.5
        drawGandalfWing(ctx: &ctx, size: CGSize(width: halfW, height: size.height), t: t, snapshot: snapshot)
        ctx.translateBy(x: halfW, y: 0)
        drawBalrogWing(ctx: &ctx, size: CGSize(width: halfW, height: size.height), t: t, snapshot: snapshot)
    }

    // MARK: - Dragon Ball (Super Saiyan Aura & Kamehameha)

    func dragonBallCanvas(
        t: Double,
        snapshot: IdleInteractionSnapshot,
        isRightWing: Bool,
        compact: Bool
    ) -> some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let cy = h * 0.52
            let pulse = 0.72 + 0.28 * sin(t * (snapshot.isActiveNow ? 9.0 : 4.0))

            if !isRightWing {
                // Left wing: Golden Super Saiyan aura + charging energy orb
                let gx = compact ? w * 0.30 : min(18, w * 0.34)
                let auraR: CGFloat = CGFloat(8.5 + pulse * 2.5)
                ctx.fill(
                    Path(ellipseIn: CGRect(x: gx - auraR, y: cy - auraR * 0.85, width: auraR * 2, height: auraR * 1.7)),
                    with: .color(Color.yellow.opacity(0.28 * pulse))
                )

                // Spiky golden hair
                var hair = Path()
                hair.move(to: CGPoint(x: gx - 4.5, y: cy - 2))
                hair.addLine(to: CGPoint(x: gx - 6.0, y: cy - 8.5))
                hair.addLine(to: CGPoint(x: gx - 1.5, y: cy - 6.0))
                hair.addLine(to: CGPoint(x: gx + 0.5, y: cy - 10.2))
                hair.addLine(to: CGPoint(x: gx + 2.8, y: cy - 6.0))
                hair.addLine(to: CGPoint(x: gx + 6.0, y: cy - 8.0))
                hair.addLine(to: CGPoint(x: gx + 4.5, y: cy - 2))
                hair.closeSubpath()
                ctx.fill(hair, with: .color(Color(red: 1.0, green: 0.86, blue: 0.14)))

                // Orange gi torso
                ctx.fill(Path(roundedRect: CGRect(x: gx - 3.8, y: cy - 1.5, width: 7.6, height: 7.5), cornerRadius: 1.5), with: .color(.orange))

                // Charging cyan Kamehameha orb + beam exit
                let orbX = gx + 9.0
                let orbR: CGFloat = CGFloat(3.6 + pulse * 1.6)
                ctx.fill(Path(ellipseIn: CGRect(x: orbX - orbR * 1.4, y: cy - orbR * 1.4, width: orbR * 2.8, height: orbR * 2.8)), with: .color(.cyan.opacity(0.35)))
                ctx.fill(Path(ellipseIn: CGRect(x: orbX - orbR, y: cy - orbR, width: orbR * 2, height: orbR * 2)), with: .color(.white))

                if w > orbX + 4 {
                    let beamH: CGFloat = CGFloat(snapshot.isActiveNow ? 5.2 : 3.2)
                    ctx.fill(
                        Path(CGRect(x: orbX, y: cy - beamH / 2, width: w - orbX, height: beamH)),
                        with: .color(.cyan.opacity(0.85))
                    )
                    ctx.fill(
                        Path(CGRect(x: orbX, y: cy - beamH * 0.25, width: w - orbX, height: beamH * 0.5)),
                        with: .color(.white)
                    )
                }
            } else {
                // Right wing: Kamehameha beam blasting across into impact flare
                let beamH: CGFloat = CGFloat(snapshot.isActiveNow ? 5.5 : 3.4)
                let tipX = max(14, w - 10)
                ctx.fill(Path(CGRect(x: 0, y: cy - beamH / 2, width: tipX, height: beamH)), with: .color(.cyan.opacity(0.85)))
                ctx.fill(Path(CGRect(x: 0, y: cy - beamH * 0.26, width: tipX, height: beamH * 0.52)), with: .color(.white))

                let flareR: CGFloat = CGFloat(5.2 + pulse * 2.4)
                ctx.fill(Path(ellipseIn: CGRect(x: tipX - flareR, y: cy - flareR, width: flareR * 2, height: flareR * 2)), with: .color(.cyan.opacity(0.42)))
                ctx.fill(Path(ellipseIn: CGRect(x: tipX - flareR * 0.55, y: cy - flareR * 0.55, width: flareR * 1.1, height: flareR * 1.1)), with: .color(.white))
            }
        }
    }

    func dragonBallFullScene(t: Double, snapshot: IdleInteractionSnapshot) -> some View {
        HStack(spacing: 0) {
            dragonBallCanvas(t: t, snapshot: snapshot, isRightWing: false, compact: false)
                .frame(width: 56)
            dragonBallCanvas(t: t, snapshot: snapshot, isRightWing: true, compact: false)
        }
    }

    // MARK: - Pong Arcade

    func pongWingCanvas(t: Double, snapshot: IdleInteractionSnapshot, isRightWing: Bool) -> some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let cycle = (t * (snapshot.isActiveNow ? 0.55 : 0.30)).truncatingRemainder(dividingBy: 2.0)
            let normX = cycle <= 1.0 ? cycle : (2.0 - cycle) // 0...1 across full notch
            let ballY = h * (0.25 + 0.50 * (0.5 + 0.5 * sin(t * 2.9)))

            // Paddle tracks ball smoothly
            let paddleH: CGFloat = 10
            let paddleY = min(max(3, ballY - paddleH / 2), h - paddleH - 3)
            let paddleX: CGFloat = isRightWing ? (w - 6) : 3
            ctx.fill(
                Path(roundedRect: CGRect(x: paddleX, y: paddleY, width: 3, height: paddleH), cornerRadius: 1.5),
                with: .color(isRightWing ? .cyan : .mint)
            )

            // Draw ball when it's in this wing's half
            if !isRightWing && normX < 0.48 {
                let bx = 8 + CGFloat(normX / 0.48) * max(4, w - 10)
                ctx.fill(Path(ellipseIn: CGRect(x: bx - 2.2, y: ballY - 2.2, width: 4.4, height: 4.4)), with: .color(.white))
            } else if isRightWing && normX > 0.52 {
                let bx = CGFloat((normX - 0.52) / 0.48) * max(4, w - 10)
                ctx.fill(Path(ellipseIn: CGRect(x: bx - 2.2, y: ballY - 2.2, width: 4.4, height: 4.4)), with: .color(.white))
            }
        }
    }

    func pongFullScene(t: Double, snapshot: IdleInteractionSnapshot) -> some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let cycle = (t * (snapshot.isActiveNow ? 0.65 : 0.35)).truncatingRemainder(dividingBy: 2.0)
            let normX = cycle <= 1.0 ? cycle : (2.0 - cycle)
            let bx = 10 + CGFloat(normX) * max(8, w - 20)
            let by = h * (0.22 + 0.56 * (0.5 + 0.5 * sin(t * 3.1)))

            // Center dashed net
            var y: CGFloat = 3
            while y < h - 3 {
                ctx.fill(Path(CGRect(x: w / 2 - 0.6, y: y, width: 1.2, height: 3)), with: .color(.white.opacity(0.22)))
                y += 6
            }

            let paddleH: CGFloat = 10
            let leftY = min(max(3, (by * (1 - normX) + (h / 2) * normX) - paddleH / 2), h - paddleH - 3)
            let rightY = min(max(3, (by * normX + (h / 2) * (1 - normX)) - paddleH / 2), h - paddleH - 3)

            ctx.fill(Path(roundedRect: CGRect(x: 4, y: leftY, width: 3, height: paddleH), cornerRadius: 1.5), with: .color(.mint))
            ctx.fill(Path(roundedRect: CGRect(x: w - 7, y: rightY, width: 3, height: paddleH), cornerRadius: 1.5), with: .color(.cyan))

            // Glowing ball
            ctx.fill(Path(ellipseIn: CGRect(x: bx - 3.6, y: by - 3.6, width: 7.2, height: 7.2)), with: .color(.mint.opacity(0.25)))
            ctx.fill(Path(ellipseIn: CGRect(x: bx - 2.2, y: by - 2.2, width: 4.4, height: 4.4)), with: .color(.white))
        }
    }

    // MARK: - Iron Man (Stark Arc Reactor & J.A.R.V.I.S. Helmet HUD)

    func ironManCanvas(
        t: Double,
        snapshot: IdleInteractionSnapshot,
        isRightWing: Bool,
        compact: Bool
    ) -> some View {
        Canvas { ctx, size in
            if compact {
                drawIronManFull(ctx: &ctx, size: size, t: t, snapshot: snapshot)
            } else if !isRightWing {
                drawArcReactorWing(ctx: &ctx, size: size, t: t, snapshot: snapshot)
            } else {
                drawIronManHelmetWing(ctx: &ctx, size: size, t: t, snapshot: snapshot)
            }
        }
    }

    func ironManFullScene(t: Double, snapshot: IdleInteractionSnapshot) -> some View {
        Canvas { ctx, size in
            drawIronManFull(ctx: &ctx, size: size, t: t, snapshot: snapshot)
        }
    }

    private func drawArcReactorWing(
        ctx: inout GraphicsContext,
        size: CGSize,
        t: Double,
        snapshot: IdleInteractionSnapshot
    ) {
        let w = size.width
        let h = size.height
        let cx = min(w * 0.5, 24)
        let cy = h * 0.5
        let pulse = 0.78 + 0.22 * sin(t * (snapshot.isActiveNow ? 7.0 : 3.0))
        let outerR: CGFloat = min(9.2, h * 0.38)

        // Cyan plasma glow
        ctx.fill(
            Path(ellipseIn: CGRect(x: cx - outerR * 1.45, y: cy - outerR * 1.45, width: outerR * 2.9, height: outerR * 2.9)),
            with: .color(Color.cyan.opacity(0.24 * pulse))
        )

        // Outer ring
        ctx.stroke(
            Path(ellipseIn: CGRect(x: cx - outerR, y: cy - outerR, width: outerR * 2, height: outerR * 2)),
            with: .color(Color(red: 0.30, green: 0.90, blue: 1.0).opacity(0.95)),
            lineWidth: 1.6
        )

        // Rotating electromagnetic coils
        let coilCount = 8
        let rot = t * (snapshot.isActiveNow ? 2.4 : 1.0)
        for i in 0..<coilCount {
            let a = rot + Double(i) * (.pi * 2.0 / Double(coilCount))
            let p1 = CGPoint(x: cx + CGFloat(cos(a)) * (outerR * 0.56), y: cy + CGFloat(sin(a)) * (outerR * 0.56))
            let p2 = CGPoint(x: cx + CGFloat(cos(a)) * (outerR * 0.95), y: cy + CGFloat(sin(a)) * (outerR * 0.95))
            var seg = Path()
            seg.move(to: p1)
            seg.addLine(to: p2)
            ctx.stroke(seg, with: .color(.white.opacity(0.85)), lineWidth: 1.1)
        }

        // Inverted triangular Stark Mk VI core
        var core = Path()
        let cr = outerR * 0.48
        core.move(to: CGPoint(x: cx - cr, y: cy - cr * 0.62))
        core.addLine(to: CGPoint(x: cx + cr, y: cy - cr * 0.62))
        core.addLine(to: CGPoint(x: cx, y: cy + cr * 0.95))
        core.closeSubpath()
        ctx.fill(core, with: .color(.white.opacity(0.95)))

        // J.A.R.V.I.S. telemetry bars beside reactor when room allows
        if w > 42 {
            for i in 0..<3 {
                let bx = cx + outerR + 6 + CGFloat(i) * 4.5
                guard bx + 3 < w else { continue }
                let bh = CGFloat(4.0 + 7.5 * abs(sin(t * 4.2 + Double(i) * 1.1)))
                ctx.fill(
                    Path(roundedRect: CGRect(x: bx, y: cy - bh * 0.5, width: 2.2, height: bh), cornerRadius: 1),
                    with: .color(Color.cyan.opacity(0.75))
                )
            }
        }
    }

    private func drawIronManHelmetWing(
        ctx: inout GraphicsContext,
        size: CGSize,
        t: Double,
        snapshot: IdleInteractionSnapshot
    ) {
        let w = size.width
        let h = size.height
        let cx = max(14, w - 16)
        let cy = h * 0.5
        let pulse = 0.78 + 0.22 * sin(t * (snapshot.isActiveNow ? 8.0 : 3.2))

        // Scanning HUD reticle lines on left
        if w > 38 {
            let sweep = CGFloat((sin(t * 2.8) + 1.0) * 0.5)
            let rx = 4 + sweep * max(4, cx - 22)
            ctx.stroke(
                Path(ellipseIn: CGRect(x: rx - 4, y: cy - 4, width: 8, height: 8)),
                with: .color(.cyan.opacity(0.55)),
                lineWidth: 1.0
            )
            ctx.fill(Path(ellipseIn: CGRect(x: rx - 1.2, y: cy - 1.2, width: 2.4, height: 2.4)), with: .color(.cyan))
        }

        // Crimson helmet shell
        let helmetRect = CGRect(x: cx - 7.0, y: cy - 8.2, width: 14.0, height: 16.4)
        ctx.fill(Path(roundedRect: helmetRect, cornerRadius: 5.0), with: .color(Color(red: 0.78, green: 0.10, blue: 0.14)))

        // Gold faceplate
        var face = Path()
        face.move(to: CGPoint(x: cx - 5.2, y: cy - 5.2))
        face.addLine(to: CGPoint(x: cx - 2.0, y: cy - 5.2))
        face.addLine(to: CGPoint(x: cx - 1.4, y: cy - 3.6))
        face.addLine(to: CGPoint(x: cx + 1.4, y: cy - 3.6))
        face.addLine(to: CGPoint(x: cx + 2.0, y: cy - 5.2))
        face.addLine(to: CGPoint(x: cx + 5.2, y: cy - 5.2))
        face.addLine(to: CGPoint(x: cx + 4.4, y: cy + 5.2))
        face.addLine(to: CGPoint(x: cx + 2.2, y: cy + 7.0))
        face.addLine(to: CGPoint(x: cx - 2.2, y: cy + 7.0))
        face.addLine(to: CGPoint(x: cx - 4.4, y: cy + 5.2))
        face.closeSubpath()
        ctx.fill(face, with: .color(Color(red: 0.96, green: 0.78, blue: 0.24)))

        // Glowing cyan eyes
        let eyeColor = Color(red: 0.55, green: 0.96, blue: 1.0).opacity(0.75 + 0.25 * pulse)
        ctx.fill(Path(roundedRect: CGRect(x: cx - 4.2, y: cy - 1.8, width: 3.2, height: 1.5), cornerRadius: 0.6), with: .color(eyeColor))
        ctx.fill(Path(roundedRect: CGRect(x: cx + 1.0, y: cy - 1.8, width: 3.2, height: 1.5), cornerRadius: 0.6), with: .color(eyeColor))

        // Chin slit
        ctx.fill(Path(CGRect(x: cx - 2.2, y: cy + 4.0, width: 4.4, height: 0.9)), with: .color(Color(red: 0.52, green: 0.10, blue: 0.12)))
    }

    private func drawIronManFull(
        ctx: inout GraphicsContext,
        size: CGSize,
        t: Double,
        snapshot: IdleInteractionSnapshot
    ) {
        let halfW = size.width * 0.5
        drawArcReactorWing(ctx: &ctx, size: CGSize(width: halfW, height: size.height), t: t, snapshot: snapshot)
        ctx.translateBy(x: halfW, y: 0)
        drawIronManHelmetWing(ctx: &ctx, size: CGSize(width: halfW, height: size.height), t: t, snapshot: snapshot)
    }

    // MARK: - Tetris Arcade (Falling Tetrominoes & Line Clear)

    func tetrisCanvas(
        t: Double,
        snapshot: IdleInteractionSnapshot,
        isRightWing: Bool,
        compact: Bool
    ) -> some View {
        Canvas { ctx, size in
            drawTetrisScene(ctx: &ctx, size: size, t: t, snapshot: snapshot, seedOffset: isRightWing ? 3 : 0)
        }
    }

    func tetrisFullScene(t: Double, snapshot: IdleInteractionSnapshot) -> some View {
        Canvas { ctx, size in
            drawTetrisScene(ctx: &ctx, size: size, t: t, snapshot: snapshot, seedOffset: 1)
        }
    }

    private func drawTetrisScene(
        ctx: inout GraphicsContext,
        size: CGSize,
        t: Double,
        snapshot: IdleInteractionSnapshot,
        seedOffset: Int
    ) {
        let w = size.width
        let h = size.height
        let cell: CGFloat = 4.6
        let cols = max(4, Int((w - 6) / cell))
        let rows = max(3, Int((h - 4) / cell))
        let originX = (w - CGFloat(cols) * cell) * 0.5
        let originY = h - CGFloat(rows) * cell - 2.0

        let palette: [Color] = [
            Color.cyan,
            Color.purple,
            Color.orange,
            Color.yellow,
            Color.green,
            Color.red,
            Color.blue
        ]

        // Bottom stack row with periodic line-clear flash
        let clearCycle = (t * 0.55 + Double(seedOffset) * 0.35).truncatingRemainder(dividingBy: 1.0)
        let isClearing = clearCycle > 0.86
        let bottomY = originY + CGFloat(rows - 1) * cell
        for c in 0..<cols {
            let skip = !isClearing && ((c + seedOffset) % 5 == 3)
            if skip { continue }
            let col = isClearing ? Color.white : palette[(c + seedOffset) % palette.count].opacity(0.85)
            let rect = CGRect(x: originX + CGFloat(c) * cell + 0.4, y: bottomY + 0.4, width: cell - 0.8, height: cell - 0.8)
            ctx.fill(Path(roundedRect: rect, cornerRadius: 0.9), with: .color(col))
        }

        // 2 falling animated tetrominoes (T, L, O, I, S shapes)
        let shapes: [[(Int, Int)]] = [
            [(0, 0), (1, 0), (2, 0), (1, 1)], // T
            [(0, 0), (1, 0), (2, 0), (3, 0)], // I
            [(0, 0), (1, 0), (0, 1), (1, 1)], // O
            [(0, 0), (0, 1), (1, 1), (2, 1)], // J/L
            [(1, 0), (2, 0), (0, 1), (1, 1)]  // S
        ]

        let pieceCount = w > 54 ? 2 : 1
        for p in 0..<pieceCount {
            let speed = (snapshot.isActiveNow ? 0.62 : 0.34) + Double(p) * 0.12
            let rawCycle = t * speed + Double(p * 3 + seedOffset) * 0.47
            let pieceIndex = (Int(floor(rawCycle)) + p + seedOffset) % shapes.count
            let dropProgress = rawCycle.truncatingRemainder(dividingBy: 1.0)
            let shape = shapes[abs(pieceIndex) % shapes.count]
            let color = palette[abs(pieceIndex + p * 2) % palette.count]

            let slotW = max(3, cols / max(1, pieceCount))
            let baseCol = min(max(0, cols - 4), p * slotW + ((abs(pieceIndex) * 2) % max(1, slotW - 2)))
            let dropRow = CGFloat(dropProgress) * CGFloat(max(1, rows - 2))

            for (dx, dy) in shape {
                let cx = originX + CGFloat(baseCol + dx) * cell + 0.4
                let cy = originY + (dropRow + CGFloat(dy)) * cell + 0.4
                guard cy + cell <= bottomY + 1.5 else { continue }
                let rect = CGRect(x: cx, y: cy, width: cell - 0.8, height: cell - 0.8)
                ctx.fill(Path(roundedRect: rect, cornerRadius: 0.9), with: .color(color))
                ctx.fill(Path(CGRect(x: cx + 0.6, y: cy + 0.5, width: cell - 2.2, height: 0.8)), with: .color(.white.opacity(0.42)))
            }
        }
    }
}
