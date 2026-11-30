import SwiftUI

/// 在图标、菜单栏、侧栏和提醒中共用同一个沙漏轮廓。
struct QuotaBrandMark: View {
    var tint: Color = Color(red: 0.09, green: 0.19, blue: 0.17)

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            context.translateBy(x: (size.width - side) / 2, y: (size.height - side) / 2)
            context.scaleBy(x: side / 100, y: side / 100)
            var glass = Path()
            glass.move(to: CGPoint(x: 20, y: 10))
            glass.addLine(to: CGPoint(x: 80, y: 10))
            glass.move(to: CGPoint(x: 23, y: 11))
            glass.addQuadCurve(to: CGPoint(x: 43, y: 43), control: CGPoint(x: 23, y: 32))
            glass.addQuadCurve(to: CGPoint(x: 43, y: 57), control: CGPoint(x: 55, y: 50))
            glass.addQuadCurve(to: CGPoint(x: 23, y: 89), control: CGPoint(x: 23, y: 68))
            glass.move(to: CGPoint(x: 77, y: 11))
            glass.addQuadCurve(to: CGPoint(x: 57, y: 43), control: CGPoint(x: 77, y: 32))
            glass.addQuadCurve(to: CGPoint(x: 57, y: 57), control: CGPoint(x: 45, y: 50))
            glass.addQuadCurve(to: CGPoint(x: 77, y: 89), control: CGPoint(x: 77, y: 68))
            glass.move(to: CGPoint(x: 20, y: 90))
            glass.addLine(to: CGPoint(x: 80, y: 90))
            context.stroke(glass, with: .color(tint),
                           style: StrokeStyle(lineWidth: 7.5, lineCap: .round, lineJoin: .round))
            var sand = Path()
            sand.move(to: CGPoint(x: 31, y: 87))
            sand.addQuadCurve(to: CGPoint(x: 50, y: 69), control: CGPoint(x: 38, y: 75))
            sand.addQuadCurve(to: CGPoint(x: 69, y: 87), control: CGPoint(x: 62, y: 75))
            sand.closeSubpath()
            context.fill(sand, with: .color(tint))
        }.accessibilityHidden(true)
    }
}

/// 无文字的薄荷色品牌底板，小尺寸通知也能辨认；颜色不代表账户状态。
struct QuotaBrandBadge: View {
    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            QuotaBrandMark().padding(side * 0.12)
                .frame(width: side, height: side)
                .background(LinearGradient(colors: [Color(red: 0.78, green: 0.98, blue: 0.87),
                                                     Color(red: 0.42, green: 0.85, blue: 0.66)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: side * 0.225, style: .continuous))
        }.accessibilityHidden(true)
    }
}

/// 传统 ICNS 的安全边距；与现代 App Store 的系统遮罩画布分开。
struct QuotaAppIcon: View {
    var body: some View {
        GeometryReader { geometry in
            QuotaBrandBadge().padding(geometry.size.width * 0.10)
        }
    }
}
