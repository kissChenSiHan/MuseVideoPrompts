import SwiftUI

struct GameView: View {
    @StateObject private var engine = GameEngine()
    @State private var joyOffset: CGSize = .zero
    @State private var joyDir: Dir? = nil
    @State private var firing = false
    private let timer = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            Color(red: 0.05, green: 0.06, blue: 0.08).ignoresSafeArea()
            VStack(spacing: 8) {
                hud
                board
                controls
            }
            .padding(.horizontal, 10)
            .padding(.top, 6)

            if engine.phase == .menu { menuOverlay }
            if engine.phase == .paused { pauseOverlay }
            if engine.phase == .gameOver { gameOverOverlay }
            if engine.phase == .levelClear {
                Text(engine.message)
                    .font(.system(size: 34, weight: .heavy))
                    .foregroundColor(.yellow)
                    .shadow(color: .black, radius: 4)
            }
        }
        .onReceive(timer) { _ in
            engine.update(dt: 1.0 / 60.0, joyDir: joyDir, firing: firing)
        }
    }

    private var hud: some View {
        HStack(spacing: 12) {
            hudItem("分数", "\(engine.score)")
            hudItem("关卡", "\(engine.level)")
            hudItem("敌军", "\(engine.enemiesLeft)")
            hudItem("生命", "\(max(0, engine.lives))")
            hudItem("堡垒", "\(max(0, engine.baseHP))")
            hudItem("火力", "\(engine.playerPower)")
            Spacer()
            Button(engine.phase == .paused ? "▶" : "⏸") { engine.togglePause() }
                .font(.system(size: 20))
                .foregroundColor(.white)
                .frame(width: 40, height: 36)
                .background(Color.white.opacity(0.14))
                .cornerRadius(9)
        }
        .foregroundColor(.white)
    }

    private func hudItem(_ title: String, _ value: String) -> some View {
        VStack(spacing: 0) {
            Text(title).font(.system(size: 10)).foregroundColor(.gray)
            Text(value).font(.system(size: 16, weight: .bold))
        }
    }

    private var board: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            Canvas { ctx, size in
                let s = size.width / GameEngine.board
                draw(ctx: &ctx, scale: s)
            }
            .frame(width: side, height: side)
            .background(Color.black)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.gray.opacity(0.6), lineWidth: 2))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private var controls: some View {
        HStack {
            // Floating-feel joystick: drag anywhere in the pad
            ZStack {
                Circle().fill(Color.white.opacity(0.10)).frame(width: 148, height: 148)
                Circle().stroke(Color.white.opacity(0.25), lineWidth: 2).frame(width: 148, height: 148)
                Text("▲").offset(y: -56).foregroundColor(.white.opacity(0.5))
                Text("▼").offset(y: 56).foregroundColor(.white.opacity(0.5))
                Text("◀").offset(x: -56).foregroundColor(.white.opacity(0.5))
                Text("▶").offset(x: 56).foregroundColor(.white.opacity(0.5))
                Circle()
                    .fill(Color(red: 0.25, green: 0.55, blue: 0.30))
                    .frame(width: 62, height: 62)
                    .overlay(Circle().stroke(Color.white.opacity(0.7), lineWidth: 2))
                    .offset(joyOffset)
            }
            .frame(width: 160, height: 160)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        let dx = v.translation.width
                        let dy = v.translation.height
                        let mag = hypot(dx, dy)
                        let maxR: CGFloat = 46
                        if mag > 0.1 {
                            let cl = min(mag, maxR) / mag
                            joyOffset = CGSize(width: dx * cl, height: dy * cl)
                        }
                        if mag < 7 {
                            joyDir = nil
                        } else if abs(dx) > abs(dy) {
                            joyDir = dx > 0 ? .right : .left
                        } else {
                            joyDir = dy > 0 ? .down : .up
                        }
                    }
                    .onEnded { _ in
                        joyOffset = .zero
                        joyDir = nil
                    }
            )
            Spacer()
            // Hold to fire continuously
            ZStack {
                Circle()
                    .fill(firing ? Color(red: 0.95, green: 0.35, blue: 0.15) : Color(red: 0.80, green: 0.22, blue: 0.12))
                    .frame(width: 118, height: 118)
                Circle().stroke(Color.white.opacity(0.7), lineWidth: 3).frame(width: 118, height: 118)
                VStack(spacing: 2) {
                    Text("开火").font(.system(size: 24, weight: .heavy)).foregroundColor(.white)
                    Text("按住连发").font(.system(size: 11)).foregroundColor(.white.opacity(0.85))
                }
            }
            .frame(width: 150, height: 160)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in firing = true }
                    .onEnded { _ in firing = false }
            )
        }
        .padding(.bottom, 8)
    }

    private var menuOverlay: some View {
        VStack(spacing: 18) {
            Text("坦克大战").font(.system(size: 44, weight: .heavy)).foregroundColor(.yellow)
            Text("滑动摇杆移动转弯 · 按住开火狂连发\n守护堡垒，击毁全部敌军过关\n自己的炮弹不会打坏自己的堡垒")
                .multilineTextAlignment(.center)
                .foregroundColor(.white.opacity(0.9))
                .font(.system(size: 15))
            ForEach(Difficulty.allCases, id: \.self) { d in
                Button(d.rawValue) { engine.startGame(d) }
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 200, height: 50)
                    .background(Color(red: 0.20, green: 0.50, blue: 0.26))
                    .cornerRadius(12)
            }
        }
        .padding(28)
        .background(Color.black.opacity(0.82))
        .cornerRadius(20)
    }

    private var pauseOverlay: some View {
        VStack(spacing: 16) {
            Text("暂停").font(.system(size: 34, weight: .heavy)).foregroundColor(.white)
            Button("继续") { engine.togglePause() }
                .font(.system(size: 19, weight: .bold)).foregroundColor(.white)
                .frame(width: 180, height: 48)
                .background(Color(red: 0.20, green: 0.50, blue: 0.26)).cornerRadius(12)
            Button("重开") { engine.startGame(engine.difficulty) }
                .font(.system(size: 19, weight: .bold)).foregroundColor(.white)
                .frame(width: 180, height: 48)
                .background(Color.gray.opacity(0.6)).cornerRadius(12)
            Button("回菜单") { engine.phase = .menu }
                .font(.system(size: 17)).foregroundColor(.white.opacity(0.85))
        }
        .padding(28)
        .background(Color.black.opacity(0.82))
        .cornerRadius(20)
    }

    private var gameOverOverlay: some View {
        VStack(spacing: 16) {
            Text(engine.message.isEmpty ? "游戏结束" : engine.message)
                .font(.system(size: 34, weight: .heavy)).foregroundColor(.red)
            Text("得分 \(engine.score) · 到达第 \(engine.level) 关")
                .foregroundColor(.white)
            Button("再来一局") { engine.startGame(engine.difficulty) }
                .font(.system(size: 20, weight: .bold)).foregroundColor(.white)
                .frame(width: 200, height: 52)
                .background(Color(red: 0.20, green: 0.50, blue: 0.26)).cornerRadius(12)
            Button("回菜单") { engine.phase = .menu }
                .font(.system(size: 17)).foregroundColor(.white.opacity(0.85))
        }
        .padding(28)
        .background(Color.black.opacity(0.85))
        .cornerRadius(20)
    }

    // MARK: - Drawing

    private func draw(ctx: inout GraphicsContext, scale s: CGFloat) {
        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
            CGRect(x: x * s, y: y * s, width: w * s, height: h * s)
        }
        // Ground
        ctx.fill(Path(rect(0, 0, 416, 416)), with: .color(Color(red: 0.08, green: 0.09, blue: 0.07)))
        // Walls (non-forest)
        if !engine.walls.isEmpty {
            for gy in 0..<GameEngine.gridN {
                for gx in 0..<GameEngine.gridN {
                    let w = engine.walls[gy][gx]
                    if w == 0 || w == 4 { continue }
                    let x = CGFloat(gx) * 16, y = CGFloat(gy) * 16
                    switch w {
                    case 1:
                        ctx.fill(Path(rect(x, y, 16, 16)), with: .color(Color(red: 0.62, green: 0.30, blue: 0.16)))
                        ctx.fill(Path(rect(x, y + 7, 16, 2)), with: .color(Color(red: 0.42, green: 0.19, blue: 0.10)))
                        ctx.fill(Path(rect(x + 7, y, 2, 7)), with: .color(Color(red: 0.42, green: 0.19, blue: 0.10)))
                        ctx.fill(Path(rect(x + 3, y + 9, 2, 7)), with: .color(Color(red: 0.42, green: 0.19, blue: 0.10)))
                        ctx.fill(Path(rect(x + 11, y + 9, 2, 7)), with: .color(Color(red: 0.42, green: 0.19, blue: 0.10)))
                    case 2:
                        ctx.fill(Path(rect(x, y, 16, 16)), with: .color(Color(red: 0.72, green: 0.75, blue: 0.80)))
                        ctx.fill(Path(rect(x + 2, y + 2, 12, 12)), with: .color(Color(red: 0.55, green: 0.58, blue: 0.64)))
                        ctx.fill(Path(rect(x + 5, y + 5, 6, 6)), with: .color(Color(red: 0.80, green: 0.83, blue: 0.88)))
                    case 3:
                        ctx.fill(Path(rect(x, y, 16, 16)), with: .color(Color(red: 0.10, green: 0.32, blue: 0.72)))
                        ctx.fill(Path(rect(x + 2, y + 4, 8, 2)), with: .color(Color(red: 0.35, green: 0.60, blue: 0.95)))
                        ctx.fill(Path(rect(x + 7, y + 10, 7, 2)), with: .color(Color(red: 0.35, green: 0.60, blue: 0.95)))
                    default:
                        break
                    }
                }
            }
        }
        // Base fortress
        drawBase(ctx: &ctx, scale: s)
        // Power-ups
        for p in engine.powerUps { drawPowerUp(ctx: &ctx, scale: s, p: p) }
        // Tanks
        for e in engine.enemies { drawTank(ctx: &ctx, scale: s, t: e) }
        if let p = engine.player { drawTank(ctx: &ctx, scale: s, t: p) }
        // Bullets
        for b in engine.bullets {
            let c: Color = b.fromPlayer ? .yellow : .orange
            ctx.fill(Path(ellipseIn: rect(b.pos.x - 3, b.pos.y - 3, 6, 6)), with: .color(c))
            ctx.fill(Path(ellipseIn: rect(b.pos.x - 1.5, b.pos.y - 1.5, 3, 3)), with: .color(.white))
        }
        // Forest on top
        if !engine.walls.isEmpty {
            for gy in 0..<GameEngine.gridN {
                for gx in 0..<GameEngine.gridN where engine.walls[gy][gx] == 4 {
                    let x = CGFloat(gx) * 16, y = CGFloat(gy) * 16
                    ctx.fill(Path(rect(x, y, 16, 16)), with: .color(Color(red: 0.10, green: 0.38, blue: 0.16).opacity(0.92)))
                    ctx.fill(Path(ellipseIn: rect(x + 1, y + 1, 9, 9)), with: .color(Color(red: 0.16, green: 0.52, blue: 0.22)))
                    ctx.fill(Path(ellipseIn: rect(x + 7, y + 6, 8, 8)), with: .color(Color(red: 0.13, green: 0.45, blue: 0.19)))
                }
            }
        }
        // Explosions
        for e in engine.explosions {
            let r: CGFloat = e.big ? 26 : 13
            let a = max(0.15, e.timer / 0.35)
            ctx.fill(Path(ellipseIn: rect(e.pos.x - r, e.pos.y - r, r * 2, r * 2)),
                     with: .color(Color.orange.opacity(a)))
            ctx.fill(Path(ellipseIn: rect(e.pos.x - r * 0.55, e.pos.y - r * 0.55, r * 1.1, r * 1.1)),
                     with: .color(Color.yellow.opacity(a)))
            ctx.fill(Path(ellipseIn: rect(e.pos.x - r * 0.25, e.pos.y - r * 0.25, r * 0.5, r * 0.5)),
                     with: .color(Color.white.opacity(a)))
        }
    }

    private func drawBase(ctx: inout GraphicsContext, scale s: CGFloat) {
        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
            CGRect(x: x * s, y: y * s, width: w * s, height: h * s)
        }
        let alive = engine.baseHP > 0
        ctx.fill(Path(rect(192, 384, 32, 32)), with: .color(alive ? Color(red: 0.25, green: 0.22, blue: 0.18) : Color(red: 0.15, green: 0.13, blue: 0.12)))
        // Eagle-ish emblem
        let body: Color = alive ? .yellow : .gray
        ctx.fill(Path(ellipseIn: rect(202, 392, 12, 16)), with: .color(body))
        ctx.fill(Path(ellipseIn: rect(204.5, 387, 7, 7)), with: .color(body))
        var wing = Path()
        wing.move(to: CGPoint(x: 203 * s, y: 396 * s))
        wing.addLine(to: CGPoint(x: 194 * s, y: 390 * s))
        wing.addLine(to: CGPoint(x: 196 * s, y: 402 * s))
        wing.addLine(to: CGPoint(x: 203 * s, y: 402 * s))
        wing.closeSubpath()
        ctx.fill(wing, with: .color(body.opacity(0.85)))
        var wing2 = Path()
        wing2.move(to: CGPoint(x: 213 * s, y: 396 * s))
        wing2.addLine(to: CGPoint(x: 222 * s, y: 390 * s))
        wing2.addLine(to: CGPoint(x: 220 * s, y: 402 * s))
        wing2.addLine(to: CGPoint(x: 213 * s, y: 402 * s))
        wing2.closeSubpath()
        ctx.fill(wing2, with: .color(body.opacity(0.85)))
        // Base HP pips
        for i in 0..<3 {
            let c: Color = i < engine.baseHP ? .green : Color.gray.opacity(0.4)
            ctx.fill(Path(rect(194 + CGFloat(i) * 10, 410, 8, 4)), with: .color(c))
        }
    }

    private func drawPowerUp(ctx: inout GraphicsContext, scale s: CGFloat, p: PowerUp) {
        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
            CGRect(x: x * s, y: y * s, width: w * s, height: h * s)
        }
        let colors: [PowerKind: Color] = [
            .star: .yellow, .shield: .cyan, .life: .green,
            .bomb: .red, .freeze: .blue, .fortify: .gray,
        ]
        let symbols: [PowerKind: String] = [
            .star: "★", .shield: "盾", .life: "命",
            .bomb: "爆", .freeze: "冻", .fortify: "固",
        ]
        ctx.fill(Path(roundedRect: rect(p.pos.x - 14, p.pos.y - 14, 28, 28), cornerRadius: 6 * s),
                 with: .color((colors[p.kind] ?? .white).opacity(0.92)))
        ctx.draw(
            Text(symbols[p.kind] ?? "?").font(.system(size: 16 * s, weight: .heavy)).foregroundColor(.black),
            at: CGPoint(x: p.pos.x * s, y: p.pos.y * s)
        )
    }

    private func drawTank(ctx: inout GraphicsContext, scale s: CGFloat, t: Tank) {
        var c = ctx
        c.translateBy(x: t.pos.x * s, y: t.pos.y * s)
        c.rotate(by: .radians(t.dir.angle))
        c.scaleBy(x: s, y: s)
        let body: Color
        let dark: Color
        switch t.kind {
        case .player:
            body = Color(red: 0.20, green: 0.62, blue: 0.28); dark = Color(red: 0.12, green: 0.40, blue: 0.18)
        case .normal:
            body = Color(red: 0.62, green: 0.62, blue: 0.66); dark = Color(red: 0.40, green: 0.40, blue: 0.44)
        case .fast:
            body = Color(red: 0.85, green: 0.55, blue: 0.15); dark = Color(red: 0.58, green: 0.36, blue: 0.10)
        case .rapid:
            body = Color(red: 0.75, green: 0.25, blue: 0.55); dark = Color(red: 0.50, green: 0.16, blue: 0.37)
        case .heavy:
            body = Color(red: 0.55, green: 0.18, blue: 0.15); dark = Color(red: 0.36, green: 0.11, blue: 0.10)
        }
        let flash = t.flashing && Int(Date().timeIntervalSince1970 * 6) % 2 == 0
        let main = flash ? Color.red : body
        // Tracks
        c.fill(Path(roundedRect: CGRect(x: -14, y: -14, width: 8, height: 28), cornerRadius: 3), with: .color(dark))
        c.fill(Path(roundedRect: CGRect(x: 6, y: -14, width: 8, height: 28), cornerRadius: 3), with: .color(dark))
        for i in 0..<5 {
            let y = -12 + CGFloat(i) * 6
            c.fill(Path(CGRect(x: -13, y: y, width: 6, height: 2.4)), with: .color(.black.opacity(0.45)))
            c.fill(Path(CGRect(x: 7, y: y, width: 6, height: 2.4)), with: .color(.black.opacity(0.45)))
        }
        // Hull
        c.fill(Path(roundedRect: CGRect(x: -10, y: -12, width: 20, height: 24), cornerRadius: 4), with: .color(main))
        // Barrel
        c.fill(Path(CGRect(x: -2.2, y: -21, width: 4.4, height: 15)), with: .color(dark))
        c.fill(Path(CGRect(x: -3.2, y: -22, width: 6.4, height: 4)), with: .color(dark))
        // Turret
        c.fill(Path(ellipseIn: CGRect(x: -8, y: -8, width: 16, height: 16)), with: .color(main))
        c.fill(Path(ellipseIn: CGRect(x: -4.5, y: -4.5, width: 9, height: 9)), with: .color(dark))
        // Heavy HP pips
        if t.kind == .heavy {
            for i in 0..<4 {
                let col: Color = i < t.hp ? .red : Color.gray.opacity(0.4)
                c.fill(Path(CGRect(x: -12 + CGFloat(i) * 6.5, y: 15, width: 5, height: 3)), with: .color(col))
            }
        }
        // Shield ring (unrotated look is fine)
        if t.shieldTimer > 0 {
            c.stroke(Path(ellipseIn: CGRect(x: -19, y: -19, width: 38, height: 38)),
                     with: .color(Color.cyan.opacity(0.85)), lineWidth: 2.5)
        }
    }
}
