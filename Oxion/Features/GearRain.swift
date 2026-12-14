import SwiftUI
import SpriteKit
import CoreHaptics

// Премиальная заставка OXION: спортивный инвентарь падает «дождём» с настоящей 2D-физикой (SpriteKit),
// скакалка — гибкий трос на шарнирах, удары отдаются вибрацией (Core Haptics).
// Картинки — каталог LoadingGear (PNG с прозрачностью). Их можно заменить файлами с теми же именами.

// MARK: - Виды инвентаря

private enum Gear: CaseIterable {
    case plate20, plate15, kettlebell16, kettlebell24, dumbbell10, dumbbell7, dumbbell5, dumbbellBar, barbell
    case shaker, gloveL, gloveR, belt

    var image: String {
        switch self {
        case .plate20: return "gear_plate_20"
        case .plate15: return "gear_plate_15"
        case .kettlebell16: return "gear_kettlebell_16"
        case .kettlebell24: return "gear_kettlebell_24"
        case .dumbbell10: return "gear_dumbbell_10"
        case .dumbbell7: return "gear_dumbbell_7"
        case .dumbbell5: return "gear_dumbbell_5"
        case .dumbbellBar: return "gear_dumbbell_bar"
        case .barbell: return "gear_barbell"
        case .shaker: return "gear_shaker"
        case .gloveL: return "gear_glove_l"
        case .gloveR: return "gear_glove_r"
        case .belt: return "gear_belt"
        }
    }
    /// ширина на экране — доля ширины экрана
    var widthFactor: ClosedRange<CGFloat> {
        switch self {
        case .plate20: return 0.27...0.33
        case .plate15: return 0.24...0.30
        case .kettlebell16: return 0.20...0.24
        case .kettlebell24: return 0.22...0.27
        case .dumbbell10: return 0.27...0.32
        case .dumbbell7: return 0.22...0.27
        case .dumbbell5: return 0.24...0.29
        case .dumbbellBar: return 0.41...0.49
        case .barbell: return 0.75...0.86
        case .shaker: return 0.14...0.17
        case .gloveL, .gloveR: return 0.14...0.17
        case .belt: return 0.26...0.30
        }
    }
    /// плотность: масса = плотность × площадь тела
    var density: CGFloat {
        switch self {
        case .plate20: return 2.8
        case .plate15: return 2.4
        case .kettlebell16: return 2.8
        case .kettlebell24: return 3.4
        case .dumbbell10: return 2.8
        case .dumbbell7: return 2.4
        case .dumbbell5: return 2.1
        case .dumbbellBar: return 3.0
        case .barbell: return 3.6
        case .shaker: return 0.5
        case .gloveL, .gloveR: return 0.3
        case .belt: return 0.6
        }
    }
    var friction: CGFloat {
        switch self {
        case .gloveL, .gloveR, .belt: return 0.8
        case .plate20, .plate15: return 0.5
        default: return 0.35
        }
    }
    var restitution: CGFloat {
        switch self {
        case .shaker: return 0.35
        case .gloveL, .gloveR, .belt: return 0.05
        case .barbell, .kettlebell24: return 0.08
        default: return 0.16
        }
    }
    /// «тяжесть» для вибрации: 0…1
    var heft: Float {
        switch self {
        case .barbell: return 1.0
        case .kettlebell24, .dumbbellBar: return 0.85
        case .plate20, .kettlebell16: return 0.7
        case .plate15, .dumbbell10: return 0.6
        case .dumbbell7, .dumbbell5: return 0.45
        case .shaker: return 0.2
        case .gloveL, .gloveR, .belt: return 0.1
        }
    }
    /// как часто выпадает
    var weight: Int {
        switch self {
        case .barbell, .dumbbellBar: return 1
        case .belt, .shaker: return 2
        case .gloveL, .gloveR: return 1
        case .plate20, .plate15, .kettlebell16, .kettlebell24: return 3
        default: return 3
        }
    }
    /// лёгкие и мягкие вещи сильнее тормозятся воздухом
    var damping: ClosedRange<CGFloat> {
        switch self {
        case .gloveL, .gloveR, .belt: return 0.6...1.0
        case .shaker: return 0.3...0.5
        default: return 0.05...0.25
        }
    }
    var big: Bool { self == .barbell || self == .dumbbellBar }
}

/// выпуклые контуры предметов (доли размера картинки, центр — 0,0): простые тела не дрожат в куче
private enum GearHull {
    static let points: [String: [(CGFloat, CGFloat)]] = [
        "gear_barbell": [(0.446, 0.299), (0.378, 0.368), (-0.420, 0.496), (-0.499, 0.132), (-0.430, -0.303), (0.320, -0.491), (0.436, -0.436), (0.498, -0.111)],
        "gear_belt": [(0.445, 0.402), (0.272, 0.484), (-0.209, 0.417), (-0.497, 0.148), (-0.465, -0.277), (-0.197, -0.490), (0.111, -0.433), (0.497, -0.060)],
        "gear_dumbbell_10": [(0.338, 0.465), (0.206, 0.492), (-0.444, 0.078), (-0.497, -0.160), (-0.366, -0.410), (-0.184, -0.492), (0.494, 0.078), (0.472, 0.301)],
        "gear_dumbbell_5": [(0.396, 0.441), (0.247, 0.483), (-0.446, 0.032), (-0.487, -0.213), (-0.389, -0.424), (-0.241, -0.487), (0.439, -0.023), (0.490, 0.230)],
        "gear_dumbbell_7": [(0.397, 0.455), (0.262, 0.487), (-0.440, 0.156), (-0.492, -0.175), (-0.433, -0.379), (-0.298, -0.494), (0.433, -0.111), (0.496, 0.194)],
        "gear_dumbbell_bar": [(0.435, 0.124), (-0.188, 0.448), (-0.365, 0.497), (-0.496, 0.265), (-0.423, -0.105), (0.174, -0.428), (0.372, -0.493), (0.495, -0.219)],
        "gear_glove_l": [(0.489, 0.223), (0.207, 0.479), (-0.120, 0.479), (-0.304, 0.411), (-0.489, 0.243), (-0.391, -0.081), (-0.185, -0.484), (0.402, -0.348)],
        "gear_glove_r": [(0.169, 0.475), (-0.123, 0.495), (-0.396, 0.424), (-0.494, -0.378), (-0.130, -0.480), (0.104, -0.475), (0.357, -0.043), (0.487, 0.338)],
        "gear_kettlebell_16": [(0.487, -0.212), (0.430, 0.368), (0.143, 0.491), (-0.306, 0.466), (-0.496, 0.306), (-0.443, -0.306), (-0.218, -0.478), (0.267, -0.459)],
        "gear_kettlebell_24": [(0.493, -0.191), (0.351, 0.407), (0.115, 0.497), (-0.347, 0.441), (-0.496, 0.287), (-0.424, -0.340), (-0.136, -0.495), (0.325, -0.425)],
        "gear_plate_15": [(0.380, 0.321), (0.060, 0.496), (-0.337, 0.383), (-0.497, 0.042), (-0.408, -0.277), (-0.057, -0.489), (0.318, -0.386), (0.494, -0.049)],
        "gear_plate_20": [(0.393, 0.284), (0.087, 0.490), (-0.282, 0.419), (-0.487, 0.119), (-0.409, -0.268), (-0.096, -0.481), (0.276, -0.429), (0.487, -0.119)],
        "gear_shaker": [(0.025, 0.498), (-0.212, 0.380), (-0.477, -0.449), (0.066, -0.488), (0.491, 0.273), (0.432, 0.439)],
    ]
}

private enum Cat {
    static let gear: UInt32 = 1 << 0
    static let rope: UInt32 = 1 << 1
    static let floor: UInt32 = 1 << 2
}

// MARK: - Сцена

final class GearRainScene: SKScene, SKPhysicsContactDelegate {
    /// своя вибрация на ударах
    var haptics: GearHaptics?
    /// для проверки: сразу скакалка в центре
    var ropeFirst = false

    private var textures: [String: SKTexture] = [:]
    private var bodies: [String: SKPhysicsBody] = [:]
    private var lastSpawn: TimeInterval = 0
    private var nextGap: TimeInterval = 0
    private var lastFar: TimeInterval = 0
    private var ropes: [JumpRope] = []
    private var started = false

    private let maxGear = 14

    override func didMove(to view: SKView) {
        backgroundColor = .black
        scaleMode = .resizeFill
        physicsWorld.gravity = CGVector(dx: 0, dy: -3.6)
        physicsWorld.contactDelegate = self
        anchorPoint = .zero
        guard !started else { return }
        started = true
        // пол и стенки: предметы копятся внизу, как монеты в PRO
        let edge = CGMutablePath()
        edge.move(to: CGPoint(x: 0, y: size.height * 3))
        edge.addLine(to: .zero)
        edge.addLine(to: CGPoint(x: size.width, y: 0))
        edge.addLine(to: CGPoint(x: size.width, y: size.height * 3))
        let floorNode = SKNode()
        floorNode.name = "floor"
        let fb = SKPhysicsBody(edgeChainFrom: edge)
        fb.categoryBitMask = Cat.floor
        fb.friction = 0.7
        fb.restitution = 0.1
        floorNode.physicsBody = fb
        addChild(floorNode)
        // первые предметы уже в кадре — экран не пустой с первой секунды
        if ropeFirst {
            ropes.append(JumpRope(scene: self, handleA: texture("gear_rope1_handle_a"), handleB: texture("gear_rope1_handle_b"),
                                  at: CGPoint(x: size.width * 0.2, y: size.height * 0.55)))
        }
        for i in 0..<3 { spawnGear(at: CGPoint(x: .random(in: 0.15...0.85) * size.width, y: size.height * (0.55 + 0.15 * CGFloat(i)))) }
        for _ in 0..<5 { spawnFar(y: .random(in: 0...size.height)) }
    }

    private func texture(_ name: String) -> SKTexture {
        if let t = textures[name] { return t }
        let t = SKTexture(imageNamed: name)
        t.filteringMode = .linear
        textures[name] = t
        return t
    }

    /// тело — выпуклый многоугольник по контуру предмета (до 8 вершин): стабильно лежит в куче и не дрожит
    private func body(for g: Gear, size s: CGSize) -> SKPhysicsBody? {
        guard let pts = GearHull.points[g.image], pts.count >= 3 else { return SKPhysicsBody(rectangleOf: s) }
        let path = CGMutablePath()
        for (i, p) in pts.enumerated() {
            let q = CGPoint(x: p.0 * s.width * 0.96, y: p.1 * s.height * 0.96)
            if i == 0 { path.move(to: q) } else { path.addLine(to: q) }
        }
        path.closeSubpath()
        return SKPhysicsBody(polygonFrom: path)
    }

    private func pickGear() -> Gear {
        let busyBig = children.contains { $0.name == "gear_barbell" || $0.name == "gear_dumbbell_bar" }
        let pool = Gear.allCases.filter { !(busyBig && $0.big) }
        let total = pool.reduce(0) { $0 + $1.weight }
        var r = Int.random(in: 0..<total)
        for g in pool { r -= g.weight; if r < 0 { return g } }
        return .plate20
    }

    private func spawnGear(at p: CGPoint? = nil) {
        let g = pickGear()
        let tex = texture(g.image)
        let w = size.width * .random(in: g.widthFactor)
        let s = CGSize(width: w, height: w * tex.size().height / max(1, tex.size().width))
        let node = SKSpriteNode(texture: tex, size: s)
        node.name = g.image
        node.position = p ?? CGPoint(x: .random(in: 0.12...0.88) * size.width, y: size.height + s.height * 0.7)
        node.zRotation = .random(in: -.pi...(.pi))
        node.zPosition = CGFloat.random(in: 1...10)
        // чуть темнее/светлее — «глубина» и разнообразие
        node.colorBlendFactor = .random(in: 0...0.06)
        node.color = .black
        guard let b = body(for: g, size: s) else { return }
        b.density = g.density * .random(in: 0.85...1.15)
        b.friction = g.friction
        b.restitution = g.restitution
        b.linearDamping = .random(in: g.damping)
        b.angularDamping = .random(in: 0.2...0.5)
        b.categoryBitMask = Cat.gear
        b.collisionBitMask = Cat.gear | Cat.rope | Cat.floor
        b.contactTestBitMask = Cat.gear | Cat.floor
        // быстрые предметы не «проходят» друг сквозь друга
        b.usesPreciseCollisionDetection = true
        node.physicsBody = b
        node.userData = ["heft": g.heft]
        addChild(node)
        // случайный толчок и закрутка — у всех разные траектории
        b.velocity = CGVector(dx: .random(in: -70...70), dy: .random(in: -160 ... -20))
        b.angularVelocity = .random(in: -2.4...2.4)
        if g.big { b.angularVelocity *= 0.3 }
    }

    /// дальний план: размытые предметы без физики, медленнее и тусклее
    private func spawnFar(y: CGFloat? = nil) {
        let names = ["gear_far_dumbbell", "gear_far_plate", "gear_far_plate2"]
        let tex = texture(names.randomElement()!)
        let w = size.width * .random(in: 0.16...0.28)
        let n = SKSpriteNode(texture: tex, size: CGSize(width: w, height: w * tex.size().height / max(1, tex.size().width)))
        n.name = "far"
        n.alpha = .random(in: 0.25...0.5)
        n.zPosition = -5
        n.zRotation = .random(in: -.pi...(.pi))
        n.position = CGPoint(x: .random(in: 0...size.width), y: y ?? size.height + n.size.height)
        addChild(n)
        let dur = TimeInterval.random(in: 9...15) * Double((n.position.y + n.size.height) / max(1, size.height))
        n.run(.group([
            .moveTo(y: -n.size.height, duration: max(2, dur)),
            .rotate(byAngle: .random(in: -1.5...1.5), duration: max(2, dur))
        ])) { [weak n] in n?.removeFromParent() }
    }

    private func spawnRope() {
        let r = JumpRope(scene: self, handleA: texture("gear_rope1_handle_a"), handleB: texture("gear_rope1_handle_b"),
                         at: CGPoint(x: .random(in: 0.1...0.3) * size.width, y: size.height + 60))
        ropes.append(r)
    }

    override func update(_ t: TimeInterval) {
        if lastSpawn == 0 { lastSpawn = t; lastFar = t; nextGap = 0.3 }
        // новые предметы — по случайным интервалам, с ограничением количества
        if t - lastSpawn > nextGap {
            lastSpawn = t
            nextGap = .random(in: 0.16...0.34)
            let count = children.filter { $0.physicsBody?.categoryBitMask == Cat.gear }.count
            if count < maxGear {
                if ropes.isEmpty && Int.random(in: 0..<5) == 0 { spawnRope() } else { spawnGear() }
            }
        }
        if t - lastFar > 1.1 { lastFar = t; spawnFar() }
        // кто упал за экран — удаляем (и тела, и узлы)
        let floor: CGFloat = -size.height * 0.35
        for n in children where n.physicsBody?.categoryBitMask == Cat.gear && n.position.y < floor {
            n.removeFromParent()
        }
        ropes.removeAll { r in
            if r.highestY < floor { r.remove(); return true }
            return false
        }
        for r in ropes { r.redraw() }
        settle(t)
    }

    /// улёгшиеся предметы «засыпают» (становятся неподвижными): куча не трясётся и не проваливается
    private func settle(_ t: TimeInterval) {
        for n in children {
            guard let b = n.physicsBody, b.isDynamic, b.categoryBitMask == Cat.gear, n.position.y < size.height * 0.75 else { continue }
            let still = hypot(b.velocity.dx, b.velocity.dy) < 14 && abs(b.angularVelocity) < 0.35
            if still {
                let since = (n.userData?["rest"] as? TimeInterval) ?? t
                if n.userData == nil { n.userData = [:] }
                n.userData?["rest"] = since
                if t - since > 0.35 {
                    b.velocity = .zero
                    b.angularVelocity = 0
                    b.isDynamic = false
                }
            } else {
                n.userData?["rest"] = nil
            }
        }
    }

    // удар двух предметов — короткая вибрация по силе удара и тяжести
    func didBegin(_ contact: SKPhysicsContact) {
        let imp = Float(contact.collisionImpulse)
        guard imp > 12 else { return }
        let h1 = (contact.bodyA.node?.userData?["heft"] as? Float) ?? 0.3
        let h2 = (contact.bodyB.node?.userData?["heft"] as? Float) ?? 0.3
        // только то, что видно на экране
        guard contact.contactPoint.y > 0, contact.contactPoint.y < size.height else { return }
        haptics?.hit(heft: max(h1, h2), impulse: imp)
    }
}

// MARK: - Скакалка: рукоятки + гибкий трос из звеньев

private final class JumpRope {
    private weak var scene: SKScene?
    private var links: [SKNode] = []
    private var joints: [SKPhysicsJoint] = []
    private let a: SKSpriteNode
    private let b: SKSpriteNode
    private let cord = SKShapeNode()
    private let glow = SKShapeNode()
    private let shine = SKShapeNode()

    /// верхний конец рукоятки (откуда выходит шнур) в координатах сцены
    private static func tip(_ h: SKSpriteNode, in scene: SKNode) -> CGPoint {
        h.convert(CGPoint(x: 0, y: h.size.height * 0.5), to: scene)
    }

    init(scene: SKScene, handleA: SKTexture, handleB: SKTexture, at p: CGPoint) {
        self.scene = scene
        // рукоятки вертикальные, шнур выходит сверху
        let hh = scene.size.width * 0.17
        func handle(_ t: SKTexture) -> SKSpriteNode {
            let n = SKSpriteNode(texture: t, size: CGSize(width: hh * t.size().width / max(1, t.size().height), height: hh))
            let body = SKPhysicsBody(rectangleOf: CGSize(width: n.size.width * 0.9, height: n.size.height * 0.94))
            body.density = 1.2
            body.friction = 0.7
            body.restitution = 0.15
            body.angularDamping = 0.4
            body.linearDamping = 0.2
            body.categoryBitMask = Cat.gear
            body.collisionBitMask = Cat.gear | Cat.floor
            body.contactTestBitMask = Cat.gear | Cat.floor
            n.physicsBody = body
            n.userData = ["heft": Float(0.2)]
            n.zPosition = 11
            return n
        }
        a = handle(handleA)
        b = handle(handleB)

        let segments = 12
        let seg: CGFloat = scene.size.width * 0.05
        // рукоятка A: наклон, верхний конец — начало шнура
        a.zRotation = .random(in: -0.5...0.5)
        a.position = p
        scene.addChild(a)
        var prev: SKNode = a
        var anchor = Self.tip(a, in: scene)
        // шнур — провисшая дуга вправо, каждый раз немного другая
        let sag = CGFloat.random(in: 0.6...1.2) * seg * 2.2
        for i in 0..<segments {
            let t = CGFloat(i + 1) / CGFloat(segments + 1)
            let l = SKNode()
            l.position = CGPoint(x: anchor.x + seg * 0.95, y: Self.tip(a, in: scene).y + seg * 0.6 - sag * sin(t * .pi) + CGFloat(i) * 0)
            // держим шаг между звеньями ровным
            let dx = l.position.x - anchor.x, dy = l.position.y - anchor.y
            let k = seg / max(1, hypot(dx, dy))
            l.position = CGPoint(x: anchor.x + dx * k, y: anchor.y + dy * k)
            let body = SKPhysicsBody(circleOfRadius: seg * 0.18)
            body.density = 0.5
            body.friction = 0.4
            body.linearDamping = 1.2
            body.angularDamping = 2.0
            body.categoryBitMask = Cat.rope
            body.collisionBitMask = Cat.gear | Cat.floor
            body.contactTestBitMask = 0
            l.physicsBody = body
            scene.addChild(l)
            let j = SKPhysicsJointPin.joint(withBodyA: prev.physicsBody!, bodyB: body, anchor: anchor)
            scene.physicsWorld.add(j)
            joints.append(j)
            links.append(l)
            prev = l
            anchor = l.position
        }
        // рукоятка B: её верхний конец ровно в последнем звене
        b.zRotation = .random(in: -0.5...0.5)
        b.position = .zero
        let rot = b.zRotation
        let tipOffset = CGPoint(x: -sin(rot) * b.size.height * 0.5, y: cos(rot) * b.size.height * 0.5)
        b.position = CGPoint(x: anchor.x - tipOffset.x, y: anchor.y - tipOffset.y)
        scene.addChild(b)
        let jb = SKPhysicsJointPin.joint(withBodyA: prev.physicsBody!, bodyB: b.physicsBody!, anchor: anchor)
        scene.physicsWorld.add(jb)
        joints.append(jb)

        // шнур — глянцевая трубка, как на рукоятках: тёмный край, лаймовое тело, блик по центру
        let w = a.size.width * 0.24
        glow.strokeColor = UIColor(red: 0.16, green: 0.36, blue: 0.0, alpha: 1)
        glow.lineWidth = w * 1.25
        glow.lineCap = .round
        glow.lineJoin = .round
        glow.zPosition = 10
        cord.strokeColor = UIColor(red: 0.55, green: 0.93, blue: 0.10, alpha: 1)
        cord.lineWidth = w
        cord.lineCap = .round
        cord.lineJoin = .round
        cord.isAntialiased = true
        cord.zPosition = 10.2
        shine.strokeColor = UIColor(red: 0.88, green: 1.0, blue: 0.7, alpha: 0.75)
        shine.lineWidth = max(1, w * 0.22)
        shine.lineCap = .round
        shine.lineJoin = .round
        shine.zPosition = 10.4
        scene.addChild(shine)
        scene.addChild(glow)
        scene.addChild(cord)

        // лёгкий разлёт рукояток — трос сразу оживает
        a.physicsBody?.velocity = CGVector(dx: .random(in: -60 ... -10), dy: .random(in: -60...20))
        b.physicsBody?.velocity = CGVector(dx: .random(in: 10...60), dy: .random(in: -60...20))
        a.physicsBody?.angularVelocity = .random(in: -1.5...1.5)
        b.physicsBody?.angularVelocity = .random(in: -1.5...1.5)
        redraw()
    }

    /// самая высокая точка скакалки — если и она ниже экрана, скакалку убираем
    var highestY: CGFloat { max(a.position.y, b.position.y, links.map(\.position.y).max() ?? 0) }

    /// плавная кривая (Катмулл — Ром) через концы рукояток и звенья
    func redraw() {
        guard let sc = scene else { return }
        let pts = [Self.tip(a, in: sc)] + links.map(\.position) + [Self.tip(b, in: sc)]
        let path = CGMutablePath()
        path.move(to: pts[0])
        for i in 0..<(pts.count - 1) {
            let p0 = pts[max(0, i - 1)], p1 = pts[i], p2 = pts[i + 1], p3 = pts[min(pts.count - 1, i + 2)]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
        cord.path = path
        glow.path = path
        // блик чуть смещён вверх-влево — объём трубки
        var tr = CGAffineTransform(translationX: -cord.lineWidth * 0.18, y: cord.lineWidth * 0.18)
        shine.path = path.copy(using: &tr)
    }

    func remove() {
        for j in joints { scene?.physicsWorld.remove(j) }
        joints.removeAll()
        links.forEach { $0.removeFromParent() }
        links.removeAll()
        [a, b, cord, glow, shine].forEach { $0.removeFromParent() }
    }
}

// MARK: - Вибрация на ударах

final class GearHaptics {
    private var engine: CHHapticEngine?
    private var last: CFTimeInterval = 0
    private let level: Float

    init(level: Float) {
        self.level = level
        guard level > 0, CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        engine = try? CHHapticEngine()
        engine?.isAutoShutdownEnabled = true
        engine?.playsHapticsOnly = true
        engine?.resetHandler = { [weak self] in try? self?.engine?.start() }
        try? engine?.start()
    }

    /// лёгкое — коротко и слабо, тяжёлое — сильнее и глуше; не чаще ~6 раз в секунду
    func hit(heft: Float, impulse: Float) {
        guard let engine, level > 0 else { return }
        let now = CACurrentMediaTime()
        guard now - last > 0.07 else { return }
        last = now
        let force = min(1, impulse / 500)
        let intensity = min(1, (0.18 + 0.62 * heft) * (0.4 + 0.6 * force)) * level
        guard intensity > 0.08 else { return }
        let sharp = 0.75 - 0.55 * heft
        let ev = CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharp)
        ], relativeTime: 0)
        if let p = try? CHHapticPattern(events: [ev], parameters: []), let pl = try? engine.makePlayer(with: p) {
            try? pl.start(atTime: CHHapticTimeImmediate)
        }
    }

    func stop() { engine?.stop(completionHandler: nil); engine = nil }
}

// MARK: - Экран загрузки

struct GearRainLoadingView: View {
    var ropeFirst = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scene: GearRainScene?
    @State private var appear = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let scene, !reduceMotion {
                SpriteView(scene: scene, transition: nil, isPaused: false,
                           preferredFramesPerSecond: UIScreen.main.maximumFramesPerSecond,
                           options: [.ignoresSiblingOrder, .shouldCullNonVisibleNodes])
                    .ignoresSafeArea()
                    .transition(.opacity)
            }
            // мягкая виньетка — логотип читается поверх инвентаря
            RadialGradient(colors: [.black.opacity(0.75), .black.opacity(0.2), .clear], center: .center, startRadius: 10, endRadius: 170)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            VStack(spacing: 22) {
                VStack(spacing: 4) {
                    FlameMark(size: 64)
                    Text("OXION")
                        .font(.system(size: 52, weight: .heavy, design: .default).width(.expanded))
                        .italic()
                        .tracking(1)
                        .foregroundStyle(LinearGradient(colors: [.white, Color(white: 0.72), .white, Color(white: 0.6)],
                                                        startPoint: .top, endPoint: .bottom))
                        .shadow(color: .black.opacity(0.9), radius: 10)
                }
                LoadingRing()
            }
            .scaleEffect(appear ? 1 : 0.94)
            .opacity(appear ? 1 : 0)
        }
        .preferredColorScheme(.dark)
        .onAppear {
            withAnimation(.easeOut(duration: 0.5)) { appear = true }
            guard scene == nil, !reduceMotion, PowerSaver.allowsNow(.interface) else { return }
            let b = UIScreen.main.bounds.size
            let s = GearRainScene(size: b)
            s.ropeFirst = ropeFirst
            s.haptics = GearHaptics(level: OxHaptics.level)
            withAnimation(.easeOut(duration: 0.4)) { scene = s }
        }
        // в фоне — пауза, при возвращении — продолжаем (пока экран неактивен на миг, не замираем:
        // иначе SpriteKit не успевает нарисовать первый кадр и виден серый фон)
        .onChange(of: phase) { scene?.isPaused = phase == .background }
        .onDisappear {
            scene?.haptics?.stop()
            scene?.isPaused = true
            scene?.removeAllChildren()
            scene = nil
        }
    }
}

/// фирменный индикатор: лаймовая дуга со свечением на тонком кольце
private struct LoadingRing: View {
    @State private var spin = false
    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.14), lineWidth: 3)
            Circle()
                .trim(from: 0, to: 0.28)
                .stroke(Color(hex: 0xB6FF00), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                .shadow(color: Color(hex: 0xB6FF00).opacity(0.9), radius: 6)
                .rotationEffect(.degrees(spin ? 360 : 0))
        }
        .frame(width: 44, height: 44)
        // тёмная подложка — кольцо видно, даже когда за ним пролетает гиря
        .background(Circle().fill(.black.opacity(0.6)).frame(width: 70, height: 70).blur(radius: 10))
        .onAppear { withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) { spin = true } }
        .accessibilityLabel("Загрузка")
    }
}
