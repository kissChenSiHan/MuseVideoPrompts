import Foundation
import CoreGraphics

enum Dir: CaseIterable {
    case up, down, left, right
    var dx: CGFloat { self == .left ? -1 : (self == .right ? 1 : 0) }
    var dy: CGFloat { self == .up ? -1 : (self == .down ? 1 : 0) }
    var angle: Double {
        switch self {
        case .up: return 0
        case .right: return Double.pi / 2
        case .down: return Double.pi
        case .left: return -Double.pi / 2
        }
    }
    var opposite: Dir {
        switch self {
        case .up: return .down
        case .down: return .up
        case .left: return .right
        case .right: return .left
        }
    }
}

enum TankKind { case player, normal, fast, rapid, heavy }
enum PowerKind: CaseIterable { case star, shield, life, bomb, freeze, fortify }
enum Difficulty: String, CaseIterable { case easy = "简单", normal = "普通", hard = "困难" }
enum GamePhase { case menu, playing, paused, gameOver, levelClear }

struct Tank: Identifiable {
    let id = UUID()
    var pos: CGPoint
    var dir: Dir = .up
    var kind: TankKind
    var hp: Int = 1
    var flashing: Bool = false
    var fireTimer: Double = 1
    var aiTimer: Double = 0
    var shieldTimer: Double = 0
    var speed: CGFloat {
        switch kind {
        case .player: return 165
        case .normal: return 62
        case .fast: return 108
        case .rapid: return 74
        case .heavy: return 52
        }
    }
}

struct Bullet: Identifiable {
    let id = UUID()
    var pos: CGPoint
    var dir: Dir
    var fromPlayer: Bool
    var power: Int = 1
    var speed: CGFloat { fromPlayer ? 460 : 250 }
}

struct PowerUp: Identifiable {
    let id = UUID()
    var kind: PowerKind
    var pos: CGPoint
    var timer: Double = 14
}

struct Explosion: Identifiable {
    let id = UUID()
    var pos: CGPoint
    var timer: Double = 0.35
    var big: Bool = false
}

final class GameEngine: ObservableObject {
    static let board: CGFloat = 416
    static let cell: CGFloat = 16
    static let gridN = 26
    static let tankSize: CGFloat = 28

    @Published var phase: GamePhase = .menu
    @Published var difficulty: Difficulty = .normal
    @Published var score = 0
    @Published var level = 1
    @Published var lives = 3
    @Published var baseHP = 3
    @Published var enemiesLeft = 0
    @Published var playerPower = 1
    @Published var message = ""

    var walls: [[Int]] = []          // 0 empty 1 brick 2 steel 3 water 4 forest
    var player: Tank? = nil
    var enemies: [Tank] = []
    var bullets: [Bullet] = []
    var powerUps: [PowerUp] = []
    var explosions: [Explosion] = []

    private var toSpawn = 0
    private var spawnedCount = 0
    private var spawnTimer: Double = 0
    private var fireCooldown: Double = 0
    private var freezeTimer: Double = 0
    private var fortifyTimer: Double = 0
    private var respawnTimer: Double = 0
    private var clearTimer: Double = 0
    private var tick: Double = 0

    var baseRect: CGRect { CGRect(x: 192, y: 384, width: 32, height: 32) }
    var baseCenter: CGPoint { CGPoint(x: 208, y: 400) }

    private var enemyTotal: Int {
        switch difficulty {
        case .easy: return 10 + level * 2
        case .normal: return 14 + level * 2
        case .hard: return 18 + level * 2
        }
    }
    private var maxConcurrent: Int { difficulty == .hard ? 5 : 4 }
    private var enemySpeedScale: CGFloat {
        switch difficulty { case .easy: return 0.85; case .normal: return 1.0; case .hard: return 1.18 }
    }
    private var enemyFireInterval: ClosedRange<Double> {
        switch difficulty {
        case .easy: return 1.4...2.4
        case .normal: return 1.0...1.9
        case .hard: return 0.7...1.4
        }
    }

    func startGame(_ diff: Difficulty) {
        difficulty = diff
        score = 0
        level = 1
        lives = 3
        playerPower = 1
        startLevel()
        phase = .playing
    }

    func startLevel() {
        walls = Self.makeMap(level: level)
        enemies = []
        bullets = []
        powerUps = []
        explosions = []
        baseHP = 3
        toSpawn = enemyTotal
        spawnedCount = 0
        enemiesLeft = toSpawn
        spawnTimer = 0.2
        freezeTimer = 0
        fortifyTimer = 0
        respawnTimer = 0
        player = Tank(pos: CGPoint(x: 144, y: 400), dir: .up, kind: .player, shieldTimer: 2.5)
        message = "第 \(level) 关"
    }

    func togglePause() {
        if phase == .playing { phase = .paused }
        else if phase == .paused { phase = .playing }
    }

    // MARK: - Update

    func update(dt rawDt: Double, joyDir: Dir?, firing: Bool) {
        guard phase == .playing || phase == .levelClear else { return }
        let dt = min(rawDt, 1.0 / 30.0)
        tick += dt
        explosions = explosions.compactMap { var e = $0; e.timer -= dt; return e.timer > 0 ? e : nil }
        if phase == .levelClear {
            clearTimer -= dt
            if clearTimer <= 0 {
                level += 1
                startLevel()
                phase = .playing
            }
            objectWillChange.send()
            return
        }

        if freezeTimer > 0 { freezeTimer -= dt }
        if fortifyTimer > 0 {
            fortifyTimer -= dt
            if fortifyTimer <= 0 { setEnclosure(1) }
        }
        if fireCooldown > 0 { fireCooldown -= dt }

        // Player respawn
        if player == nil {
            respawnTimer -= dt
            if respawnTimer <= 0 {
                if lives > 0 {
                    player = Tank(pos: CGPoint(x: 144, y: 400), dir: .up, kind: .player, shieldTimer: 3)
                } else {
                    phase = .gameOver
                    message = "游戏结束"
                }
            }
        }

        // Player movement: instant turn, sensitive
        if var p = player {
            if p.shieldTimer > 0 { p.shieldTimer -= dt }
            if let d = joyDir {
                p.dir = d
                moveTank(&p, dt: dt, speedScale: 1)
            }
            player = p
            // Fire: hold to shoot fast
            if firing && fireCooldown <= 0 {
                let playerBullets = bullets.filter { $0.fromPlayer }.count
                if playerBullets < 12 {
                    bullets.append(Bullet(pos: muzzle(of: p), dir: p.dir, fromPlayer: true, power: playerPower))
                    fireCooldown = 0.09
                }
            }
        }

        // Spawn enemies
        spawnTimer -= dt
        if toSpawn > 0 && enemies.count < maxConcurrent && spawnTimer <= 0 {
            if spawnEnemy() {
                spawnTimer = 2.0
            } else {
                spawnTimer = 0.4
            }
        }

        // Enemies AI
        if freezeTimer <= 0 {
            for i in enemies.indices {
                var e = enemies[i]
                e.aiTimer -= dt
                e.fireTimer -= dt
                let before = e.pos
                moveTank(&e, dt: dt, speedScale: enemySpeedScale)
                let blocked = hypot(e.pos.x - before.x, e.pos.y - before.y) < 0.05
                if e.aiTimer <= 0 || blocked {
                    e.dir = chooseEnemyDir(e)
                    e.aiTimer = Double.random(in: 0.6...1.6)
                }
                if e.fireTimer <= 0 {
                    bullets.append(Bullet(pos: muzzle(of: e), dir: e.dir, fromPlayer: false))
                    let base = Double.random(in: enemyFireInterval)
                    e.fireTimer = e.kind == .rapid ? base * 0.55 : base
                }
                enemies[i] = e
            }
        }

        updateBullets(dt: dt)
        updatePowerUps(dt: dt)

        enemiesLeft = toSpawn + enemies.count
        if toSpawn == 0 && enemies.isEmpty && phase == .playing {
            score += 500
            phase = .levelClear
            clearTimer = 1.6
            message = "过关！+500"
        }
        objectWillChange.send()
    }

    private func muzzle(of t: Tank) -> CGPoint {
        CGPoint(x: t.pos.x + t.dir.dx * 18, y: t.pos.y + t.dir.dy * 18)
    }

    private func spawnEnemy() -> Bool {
        let spots = [CGPoint(x: 16, y: 16), CGPoint(x: 208, y: 16), CGPoint(x: 400, y: 16)]
        let order = spots.shuffled()
        for s in order {
            if enemies.contains(where: { hypot($0.pos.x - s.x, $0.pos.y - s.y) < 34 }) { continue }
            if let p = player, hypot(p.pos.x - s.x, p.pos.y - s.y) < 34 { continue }
            let kinds: [TankKind] = [.normal, .normal, .fast, .rapid, .heavy]
            let kind = kinds[min(spawnedCount % 7, kinds.count - 1)] == .normal && spawnedCount % 5 == 4 ? .fast : kinds[spawnedCount % kinds.count]
            var e = Tank(pos: s, dir: .down, kind: kind)
            e.hp = kind == .heavy ? 4 : 1
            e.flashing = (spawnedCount % 5 == 3)
            e.fireTimer = Double.random(in: 0.8...1.8)
            enemies.append(e)
            toSpawn -= 1
            spawnedCount += 1
            return true
        }
        return false
    }

    private func chooseEnemyDir(_ e: Tank) -> Dir {
        var options: [Dir] = [.down, .down, .left, .right, .up]
        if let p = player {
            if p.pos.x < e.pos.x - 20 { options.append(.left) }
            if p.pos.x > e.pos.x + 20 { options.append(.right) }
            if p.pos.y > e.pos.y + 20 { options.append(.down) }
        }
        if baseCenter.x < e.pos.x - 20 { options.append(.left) }
        if baseCenter.x > e.pos.x + 20 { options.append(.right) }
        var d = options.randomElement() ?? .down
        if d == e.dir.opposite && Bool.random() { d = .down }
        return d
    }

    // MARK: - Movement & collision

    private func rect(for center: CGPoint, size: CGFloat) -> CGRect {
        CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
    }

    private func collides(center: CGPoint, selfId: UUID?) -> Bool {
        let r = rect(for: center, size: Self.tankSize)
        if r.minX < 0 || r.minY < 0 || r.maxX > Self.board || r.maxY > Self.board { return true }
        if r.intersects(baseRect) { return true }
        let x0 = max(0, Int(r.minX / Self.cell)), x1 = min(Self.gridN - 1, Int((r.maxX - 0.01) / Self.cell))
        let y0 = max(0, Int(r.minY / Self.cell)), y1 = min(Self.gridN - 1, Int((r.maxY - 0.01) / Self.cell))
        for gy in y0...y1 {
            for gx in x0...x1 {
                let w = walls[gy][gx]
                if w == 1 || w == 2 || w == 3 { return true }
            }
        }
        var others: [Tank] = enemies
        if let p = player { others.append(p) }
        for o in others where o.id != selfId {
            if hypot(o.pos.x - center.x, o.pos.y - center.y) < Self.tankSize - 2 { return true }
        }
        return false
    }

    private func moveTank(_ t: inout Tank, dt: Double, speedScale: CGFloat) {
        let dist = t.speed * speedScale * CGFloat(dt)
        // Lane assist: ease perpendicular axis toward nearest 16-grid lane for smooth turns
        var pos = t.pos
        if t.dir == .up || t.dir == .down {
            let lane = (pos.x / 16).rounded() * 16
            let shift = max(-dist, min(dist, lane - pos.x))
            let cand = CGPoint(x: pos.x + shift, y: pos.y)
            if !collides(center: cand, selfId: t.id) { pos = cand }
        } else {
            let lane = (pos.y / 16).rounded() * 16
            let shift = max(-dist, min(dist, lane - pos.y))
            let cand = CGPoint(x: pos.x, y: pos.y + shift)
            if !collides(center: cand, selfId: t.id) { pos = cand }
        }
        let next = CGPoint(x: pos.x + t.dir.dx * dist, y: pos.y + t.dir.dy * dist)
        if !collides(center: next, selfId: t.id) {
            t.pos = next
        } else {
            // Try partial step so tank hugs the wall
            var lo: CGFloat = 0, hi = dist
            for _ in 0..<6 {
                let mid = (lo + hi) / 2
                let cand = CGPoint(x: pos.x + t.dir.dx * mid, y: pos.y + t.dir.dy * mid)
                if collides(center: cand, selfId: t.id) { hi = mid } else { lo = mid }
            }
            t.pos = CGPoint(x: pos.x + t.dir.dx * lo, y: pos.y + t.dir.dy * lo)
        }
    }

    // MARK: - Bullets

    private func updateBullets(dt: Double) {
        var kept: [Bullet] = []
        for var b in bullets {
            let steps = 3
            var alive = true
            for _ in 0..<steps {
                b.pos.x += b.dir.dx * b.speed * CGFloat(dt) / CGFloat(steps)
                b.pos.y += b.dir.dy * b.speed * CGFloat(dt) / CGFloat(steps)
                if b.pos.x < 2 || b.pos.y < 2 || b.pos.x > Self.board - 2 || b.pos.y > Self.board - 2 {
                    alive = false; break
                }
                // Base: player's own bullets can NEVER hurt own fortress
                if baseRect.contains(b.pos) {
                    if b.fromPlayer {
                        continue // passes through harmlessly
                    } else {
                        baseHP -= 1
                        explosions.append(Explosion(pos: b.pos, big: true))
                        alive = false
                        if baseHP <= 0 {
                            phase = .gameOver
                            message = "堡垒被攻破"
                        }
                        break
                    }
                }
                // Walls
                let gx = Int(b.pos.x / Self.cell), gy = Int(b.pos.y / Self.cell)
                if gx >= 0 && gx < Self.gridN && gy >= 0 && gy < Self.gridN {
                    let w = walls[gy][gx]
                    if w == 1 {
                        destroyBrick(gx: gx, gy: gy, dir: b.dir)
                        alive = false; break
                    } else if w == 2 {
                        if b.fromPlayer && b.power >= 3 {
                            walls[gy][gx] = 0
                            destroyBrickNeighbors(gx: gx, gy: gy, dir: b.dir, steelToo: true)
                        }
                        explosions.append(Explosion(pos: b.pos))
                        alive = false; break
                    }
                }
                // Tanks
                if b.fromPlayer {
                    if let idx = enemies.firstIndex(where: { abs($0.pos.x - b.pos.x) < 15 && abs($0.pos.y - b.pos.y) < 15 }) {
                        enemies[idx].hp -= 1
                        alive = false
                        if enemies[idx].hp <= 0 {
                            let dead = enemies.remove(at: idx)
                            explosions.append(Explosion(pos: dead.pos, big: true))
                            score += scoreFor(dead.kind)
                            if dead.flashing { dropPowerUp() }
                        } else {
                            explosions.append(Explosion(pos: b.pos))
                        }
                        break
                    }
                } else if let p = player, abs(p.pos.x - b.pos.x) < 15 && abs(p.pos.y - b.pos.y) < 15 {
                    alive = false
                    if p.shieldTimer <= 0 {
                        explosions.append(Explosion(pos: p.pos, big: true))
                        player = nil
                        lives -= 1
                        playerPower = 1
                        respawnTimer = 1.2
                        if lives < 0 {
                            phase = .gameOver
                            message = "游戏结束"
                        }
                    }
                    break
                }
            }
            if alive { kept.append(b) }
        }
        bullets = kept
    }

    private func scoreFor(_ k: TankKind) -> Int {
        switch k {
        case .normal: return 100
        case .fast: return 200
        case .rapid: return 300
        case .heavy: return 400
        case .player: return 0
        }
    }

    private func destroyBrick(gx: Int, gy: Int, dir: Dir) {
        walls[gy][gx] = 0
        destroyBrickNeighbors(gx: gx, gy: gy, dir: dir, steelToo: false)
    }

    private func destroyBrickNeighbors(gx: Int, gy: Int, dir: Dir, steelToo: Bool) {
        let offsets: [(Int, Int)] = (dir == .up || dir == .down) ? [(1, 0), (-1, 0)] : [(0, 1), (0, -1)]
        for (ox, oy) in offsets {
            let nx = gx + ox, ny = gy + oy
            guard nx >= 0, nx < Self.gridN, ny >= 0, ny < Self.gridN else { continue }
            if walls[ny][nx] == 1 || (steelToo && walls[ny][nx] == 2) {
                walls[ny][nx] = 0
            }
        }
    }

    // MARK: - Power-ups

    private func dropPowerUp() {
        let kind = PowerKind.allCases.randomElement() ?? .star
        let x = CGFloat.random(in: 48...368)
        let y = CGFloat.random(in: 48...336)
        powerUps.append(PowerUp(kind: kind, pos: CGPoint(x: x, y: y)))
    }

    private func updatePowerUps(dt: Double) {
        powerUps = powerUps.compactMap { var p = $0; p.timer -= dt; return p.timer > 0 ? p : nil }
        guard let pl = player else { return }
        var remaining: [PowerUp] = []
        for p in powerUps {
            if hypot(pl.pos.x - p.pos.x, pl.pos.y - p.pos.y) < 30 {
                applyPower(p.kind)
                score += 500
            } else {
                remaining.append(p)
            }
        }
        powerUps = remaining
    }

    private func applyPower(_ kind: PowerKind) {
        switch kind {
        case .star:
            playerPower = min(3, playerPower + 1)
            message = "火力升级！"
        case .shield:
            player?.shieldTimer = 8
            message = "护盾！"
        case .life:
            lives += 1
            message = "加一条命！"
        case .bomb:
            for e in enemies {
                explosions.append(Explosion(pos: e.pos, big: true))
                score += scoreFor(e.kind)
            }
            enemies = []
            message = "全屏爆破！"
        case .freeze:
            freezeTimer = 6
            message = "敌军冰冻！"
        case .fortify:
            setEnclosure(2)
            fortifyTimer = 15
            message = "堡垒加固！"
        }
    }

    private func setEnclosure(_ v: Int) {
        let cells = [(11, 23), (12, 23), (13, 23), (14, 23), (11, 24), (14, 24), (11, 25), (14, 25)]
        for (x, y) in cells { walls[y][x] = v }
    }

    // MARK: - Maps

    static func makeMap(level: Int) -> [[Int]] {
        let maps: [[String]] = [
            [
                ".............",
                ".BB.BB.BB.BB.",
                ".BB.BB.BB.BB.",
                ".BB.BBSSBB.BB",
                ".BB.BB..BB...",
                "....BB.BB.BB.",
                "SS..BB...BB..",
                "....BB.BB....",
                ".BB.BB.BB.BB.",
                ".BB....BB.BB.",
                ".BB.BB....BB.",
                ".....BBB.....",
                ".............",
            ],
            [
                ".............",
                ".BBB..S..BBB.",
                ".....BBB.....",
                ".BB.BB.BB.BB.",
                ".BB.BB.BB.BB.",
                "....WWWWW....",
                ".BB.WWWWW.BB.",
                "....WWWWW....",
                ".BB.BB.BB.BB.",
                ".BB..BBB..BB.",
                ".....B.B.....",
                ".BBB.....BBB.",
                ".............",
            ],
            [
                ".............",
                "..BB.BBB.BB..",
                "..BB.....BB..",
                "..BBBBBBBBB..",
                ".....FFF.....",
                ".BB.FFFFF.BB.",
                ".BB.FFFFF.BB.",
                ".....FFF.....",
                "..BBBBBBBBB..",
                "..BB..S..BB..",
                "..BB.BBB.BB..",
                ".....BBB.....",
                ".............",
            ],
            [
                ".............",
                ".S.BB.BBB.BS.",
                "...BB...BB...",
                ".BBBB.S.BBBB.",
                ".BB.......BB.",
                ".BB.WWWWW.BB.",
                "....WWWWW....",
                ".BB.WWWWW.BB.",
                ".BB.......BB.",
                ".BBBB.B.BBBB.",
                "...BB...BB...",
                ".S...BBB...S.",
                ".............",
            ],
            [
                ".............",
                ".BB.BB.BB.BB.",
                ".BB.BB.BB.BB.",
                "....BBBBB....",
                "SS.BBFFFBB.SS",
                "...BFFFFFB...",
                ".BBFFFFFFFBB.",
                "...BFFFFFB...",
                "SS.BBFFFBB.SS",
                "....BBBBB....",
                ".BB.BB.BB.BB.",
                ".....BBB.....",
                ".............",
            ],
        ]
        let rows = maps[(level - 1) % maps.count]
        var grid = Array(repeating: Array(repeating: 0, count: gridN), count: gridN)
        for (ty, row) in rows.enumerated() {
            for (tx, ch) in row.enumerated() {
                let v: Int
                switch ch {
                case "B": v = 1
                case "S": v = 2
                case "W": v = 3
                case "F": v = 4
                default: v = 0
                }
                if v == 0 { continue }
                for dy in 0..<2 {
                    for dx in 0..<2 {
                        grid[ty * 2 + dy][tx * 2 + dx] = v
                    }
                }
            }
        }
        // Clear spawn areas and bottom row
        for x in 0..<gridN { grid[0][x] = 0; grid[1][x] = 0 }
        for y in 22..<gridN {
            for x in 0..<gridN where !(x >= 11 && x <= 14 && y >= 23) {
                if y >= 24 { grid[y][x] = 0 }
            }
        }
        // Base enclosure (brick)
        let cells = [(11, 23), (12, 23), (13, 23), (14, 23), (11, 24), (14, 24), (11, 25), (14, 25)]
        for (x, y) in cells { grid[y][x] = 1 }
        // Base cells empty
        grid[24][12] = 0; grid[24][13] = 0; grid[25][12] = 0; grid[25][13] = 0
        return grid
    }
}
