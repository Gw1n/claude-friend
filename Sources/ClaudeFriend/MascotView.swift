import SwiftUI

enum Mood: Equatable {
    case sleeping, idle, working, waiting, happy
}

/// Короткая реакция на событие, поверх настроения
enum Reaction: Equatable {
    case oops   // команда упала
    case yay    // коммит, тесты прошли
}

struct MascotRow: Identifiable {
    let id: String
    let emoji: String
    let project: String
    let activity: String
    let cwd: String
}

final class MascotModel: ObservableObject {
    @Published var mood: Mood = .sleeping
    @Published var bubble: String?
    @Published var dots: [Color] = []
    @Published var rows: [MascotRow] = []

    @Published var docked = false       // живёт в чёлке
    @Published var expanded = false     // остров раскрыт вниз
    @Published var nearNotch = false    // его тащат к чёлке
    @Published var absorbing = false    // втягивается в чёлку
    @Published var notchSize = CGSize(width: 200, height: 32)
    @Published var permission: PermissionCardData?
    @Published var gaze = CGVector.zero       // куда смотрит: -1…1 по осям
    @Published var reaction: Reaction?
    @Published var goo: GooState?             // жидкий слой у чёлки
    @Published var absorbStart: Date?         // когда началось втягивание
    @Published var dancing = false            // играет музыка
    @Published var beat: BeatInfo?            // последняя доля

    var onTap: (() -> Void)?
    var onDragChanged: (() -> Void)?
    var onDragEnded: (() -> Void)?
    var onHover: ((Bool) -> Void)?
    var onOpen: ((String) -> Void)?
    var onPermission: ((UUID, PermissionAction) -> Void)?
}

struct MascotView: View {
    @ObservedObject var model: MascotModel

    var body: some View {
        ZStack(alignment: .bottom) {
            if model.docked {
                IslandView(model: model)
            } else {
                GooView(model: model)
                FreeMascotView(model: model)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: model.docked ? .top : .bottom)
        // жест висит на корне, чтобы перетаскивание не обрывалось при смене режима
        .gesture(
            DragGesture(minimumDistance: 3, coordinateSpace: .global)
                .onChanged { _ in model.onDragChanged?() }
                .onEnded { _ in model.onDragEnded?() }
        )
    }
}

// MARK: - Свободный режим

struct FreeMascotView: View {
    @ObservedObject var model: MascotModel

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            VStack(spacing: 4) {
                if let ask = model.permission, !model.nearNotch {
                    PermissionCard(ask: ask, dark: false) { model.onPermission?(ask.id, $0) }
                        .padding(10)
                        .frame(width: 244)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.regularMaterial))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.orange, lineWidth: 1.5))
                } else if let text = model.bubble, !model.nearNotch {
                    Bubble(text: text, urgent: model.mood == .waiting)
                }
                // Во сне рисуем реже — меньше нагрузка
                TimelineView(.animation(minimumInterval: model.mood == .sleeping ? 1.0 / 8 : 1.0 / 30)) { ctx in
                    Creature(t: ctx.date.timeIntervalSinceReferenceDate, mood: model.mood, dark: model.nearNotch,
                             gaze: model.gaze, reaction: model.reaction,
                             beat: model.dancing ? model.beat : nil)
                }
                .frame(width: 80, height: 80)
                // у чёлки вытягивается вверх, будто его туда засасывает
                .scaleEffect(x: model.nearNotch ? 0.88 : 1, y: model.nearNotch ? 1.18 : 1, anchor: .bottom)
                .scaleEffect(model.absorbing ? 0.15 : 1, anchor: .top)
                .opacity(model.absorbing ? 0 : 1)

                HStack(spacing: 4) {
                    ForEach(Array(model.dots.enumerated()), id: \.offset) { _, color in
                        Circle().fill(color).frame(width: 6, height: 6)
                    }
                }
                .frame(height: 6)
                .opacity(model.absorbing || model.nearNotch ? 0 : 1)
            }
            .contentShape(Rectangle())
            .onTapGesture { model.onTap?() }
        }
        .frame(width: MascotController.size.width, height: MascotController.size.height, alignment: .bottom)
        .animation(.easeOut(duration: 0.2), value: model.bubble)
        .animation(.easeOut(duration: 0.2), value: model.permission)
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: model.nearNotch)
        .animation(.easeIn(duration: 0.18), value: model.absorbing)
    }
}

/// Пузырь с текстом над головой
struct Bubble: View {
    let text: String
    let urgent: Bool

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: urgent ? .semibold : .regular))
            .foregroundColor(.primary)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.regularMaterial))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(urgent ? Color.orange : Color.secondary.opacity(0.35), lineWidth: urgent ? 1.5 : 0.5)
            )
            .frame(maxWidth: 220)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Сам персонаж: «Каретка» — кусочек бумаги с текстовым курсором вместо антенны.
struct Creature: View {
    let t: Double
    let mood: Mood
    var dark = false            // у чёлки темнеет до её цвета
    var gaze = CGVector.zero
    var reaction: Reaction? = nil
    var beat: BeatInfo? = nil

    private var paper: Color { dark ? Color(white: 0.07) : Color(red: 0.99, green: 0.96, blue: 0.89) }
    private var ink: Color { dark ? Color(red: 0.99, green: 0.96, blue: 0.89) : Color(red: 0.16, green: 0.20, blue: 0.36) }
    let amber = Color(red: 0.98, green: 0.66, blue: 0.18)
    let sweat = Color(red: 0.55, green: 0.78, blue: 0.98)

    var body: some View {
        Canvas { ctx, size in
            var lift = 0.0, squash = 1.0, tilt = 0.0
            switch mood {
            case .sleeping: squash = 1 + 0.035 * sin(t * 1.6)
            case .idle:     squash = 1 + 0.02 * sin(t * 2.2)
            case .working:  lift = 1.5 * abs(sin(t * 9)); squash = 1 + 0.02 * sin(t * 18)
            case .waiting:  lift = 9 * abs(sin(t * 5)); tilt = 0.08 * sin(t * 10)
            case .happy:    lift = 12 * abs(sin(t * 7)); tilt = 0.18 * sin(t * 7)
            }
            // музыка: подпрыгивает на каждую долю и качается то влево, то вправо
            let pulse = Self.pulse(beat, at: t, mood: mood)
            if let b = beat, pulse > 0 || vibing {
                if mood == .working {
                    lift = 2.5 * pulse
                } else if vibing {
                    let progress = min(max((t - b.time) / max(b.period, 0.25), 0), 1)
                    lift = 8 * pulse
                    squash = 1 + 0.06 * pulse
                    tilt = 0.1 * sin(.pi * progress) * (b.index % 2 == 0 ? 1 : -1)
                }
            }
            switch reaction {
            case .oops: lift = 0; tilt = 0.06 * sin(t * 45); squash = 0.94   // вздрогнул и сжался
            case .yay:  lift = 6 * abs(sin(t * 9)); tilt = 0.1 * sin(t * 9)
            case nil:   break
            }
            let baseY = size.height - 6

            // тень
            let sw = 40 - lift * 1.2
            ctx.fill(Path(ellipseIn: CGRect(x: size.width / 2 - sw / 2, y: baseY - 2, width: sw, height: 5)),
                     with: .color(.black.opacity(0.18)))

            var c = ctx
            c.translateBy(x: size.width / 2, y: baseY - lift)
            c.rotate(by: .radians(tilt))
            c.scaleBy(x: 2 - squash, y: squash)

            // антенна-каретка: мигает как курсор
            let caretOn: Bool
            switch mood {
            case .sleeping: caretOn = false
            case .waiting:  caretOn = sin(t * 12) > 0
            default:        caretOn = beat != nil ? pulse > 0.3 : sin(t * 6) > -0.2   // под музыку мигает в такт
            }
            let caretColor = mood == .waiting ? amber : ink
            let caretAlpha = caretOn ? 1.0 : (mood == .sleeping ? 0.25 : 0.15)
            c.fill(Path(roundedRect: CGRect(x: -1.75 + gaze.dx * 1.5, y: -54, width: 3.5, height: 11), cornerRadius: 1.5),
                   with: .color(caretColor.opacity(caretAlpha)))

            // тело
            let body = Path(roundedRect: CGRect(x: -25, y: -42, width: 50, height: 42), cornerRadius: 19)
            c.fill(body, with: .color(paper))
            c.stroke(body, with: .color(ink), lineWidth: 2.2)

            // румянец, когда радуется или зовёт
            if mood == .happy || mood == .waiting || reaction == .yay {
                for x in [-15.0, 11.0] {
                    c.fill(Path(ellipseIn: CGRect(x: x + gaze.dx * 1.5, y: -16, width: 5, height: 3)),
                           with: .color(amber.opacity(0.45)))
                }
            }

            // капелька пота, когда что-то упало
            if reaction == .oops {
                var drop = Path()
                drop.move(to: CGPoint(x: 20, y: -40))
                drop.addQuadCurve(to: CGPoint(x: 20, y: -30), control: CGPoint(x: 25, y: -31))
                drop.addQuadCurve(to: CGPoint(x: 20, y: -40), control: CGPoint(x: 15, y: -31))
                c.fill(drop, with: .color(sweat))
            }

            drawEyes(&c)

            // «z» во сне
            if mood == .sleeping && reaction == nil {
                let phase = (t / 3).truncatingRemainder(dividingBy: 1)
                ctx.draw(
                    Text("z").font(.system(size: 9 + 5 * phase, weight: .semibold, design: .rounded))
                        .foregroundColor(ink.opacity(1 - phase)),
                    at: CGPoint(x: size.width / 2 + 22 + 6 * phase, y: baseY - 44 - 14 * phase)
                )
            }
        }
    }

    /// Свободен и играет музыка — кайфует с закрытыми от удовольствия глазами
    private var vibing: Bool {
        beat != nil && reaction == nil && (mood == .idle || mood == .sleeping)
    }

    /// 1 в момент доли, дальше быстро затухает
    static func pulse(_ beat: BeatInfo?, at t: Double, mood: Mood) -> Double {
        guard let b = beat, mood != .waiting, mood != .happy else { return 0 }
        let since = t - b.time
        return since >= 0 ? exp(-since * 7) : 0
    }

    private func drawEyes(_ c: inout GraphicsContext) {
        let y = -23.0
        let xs = [-9.0, 9.0]
        let line = StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)

        if reaction == .oops {              // зажмурился: > <
            for (i, x) in xs.enumerated() {
                let dir = i == 0 ? 1.0 : -1.0
                var p = Path()
                p.move(to: CGPoint(x: x - 3 * dir, y: y - 3))
                p.addLine(to: CGPoint(x: x + 3 * dir, y: y))
                p.addLine(to: CGPoint(x: x - 3 * dir, y: y + 3))
                c.stroke(p, with: .color(ink), style: line)
            }
            return
        }

        let shape: Mood = reaction == .yay || vibing ? .happy : mood
        switch shape {
        case .sleeping, .happy:
            for x in xs {
                var p = Path()
                if shape == .sleeping {   // закрытые ‿
                    p.move(to: CGPoint(x: x - 4, y: y))
                    p.addQuadCurve(to: CGPoint(x: x + 4, y: y), control: CGPoint(x: x, y: y + 4))
                } else {                  // довольные ^
                    p.move(to: CGPoint(x: x - 4, y: y + 2))
                    p.addQuadCurve(to: CGPoint(x: x + 4, y: y + 2), control: CGPoint(x: x, y: y - 5))
                }
                c.stroke(p, with: .color(ink), style: line)
            }
        default:
            let blink = t.truncatingRemainder(dividingBy: 4.3) < 0.13
            // если рядом мышка — смотрит на неё, иначе за работой «читает строки»
            let following = abs(gaze.dx) + abs(gaze.dy) > 0.05
            let lookX = following ? gaze.dx * 4 : (mood == .working ? 3 * sin(t * 2.5) : 0.0)
            let lookY = following ? gaze.dy * 3 : 0.0
            let h = blink ? 1.5 : (mood == .waiting ? 9.0 : 7.0)
            let w = mood == .waiting ? 6.0 : 5.0
            for x in xs {
                c.fill(Path(ellipseIn: CGRect(x: x + lookX - w / 2, y: y + lookY - h / 2, width: w, height: h)),
                       with: .color(ink))
            }
        }
    }
}
