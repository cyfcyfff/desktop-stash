import SwiftUI

/// 通过 AnimatableModifier 在 90° 中点精准切面，实现正反面均正立不镜像的实体 3D 卡片翻转
private struct CardFaceFlipModifier: AnimatableModifier {
    var angle: Double
    let isBackFace: Bool

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    func body(content: Content) -> some View {
        let isVisible = isBackFace ? (angle >= 90) : (angle < 90)
        let renderedDegrees = isBackFace ? (angle - 180) : angle

        return content
            .opacity(isVisible ? 1 : 0)
            .rotation3DEffect(
                .degrees(renderedDegrees),
                axis: (x: 0, y: 1, z: 0),
                perspective: 0.34
            )
    }
}

/// 承载正面文件面板与背面自定义名片的 3D 双面翻转容器
/// 轻量化策略：仅在翻转动画期间（~0.6s）双面同时挂载，静置时自动卸载不可见一面以释放双层毛玻璃与 IOSurface 显存
struct FlippableCardContainer<Front: View, Back: View>: View {
    let isFlipped: Bool
    @ViewBuilder let front: () -> Front
    @ViewBuilder let back: () -> Back

    @State private var animatedAngle: Double
    @State private var isAnimatingFlip = false
    @State private var flipGeneration = 0

    init(
        isFlipped: Bool,
        @ViewBuilder front: @escaping () -> Front,
        @ViewBuilder back: @escaping () -> Back
    ) {
        self.isFlipped = isFlipped
        self.front = front
        self.back = back
        self._animatedAngle = State(initialValue: isFlipped ? 180 : 0)
    }

    var body: some View {
        let mountFront = !isFlipped || isAnimatingFlip
        let mountBack = isFlipped || isAnimatingFlip

        ZStack {
            if mountFront {
                front()
                    .modifier(CardFaceFlipModifier(angle: animatedAngle, isBackFace: false))
                    .allowsHitTesting(!isFlipped && !isAnimatingFlip)
                    .zIndex(isFlipped ? 0 : 1)
            }

            if mountBack {
                back()
                    .modifier(CardFaceFlipModifier(angle: animatedAngle, isBackFace: true))
                    .allowsHitTesting(isFlipped && !isAnimatingFlip)
                    .zIndex(isFlipped ? 1 : 0)
            }
        }
        .onChange(of: isFlipped) { _, newValue in
            flipGeneration += 1
            let currentGen = flipGeneration
            isAnimatingFlip = true

            withAnimation(.spring(response: 0.52, dampingFraction: 0.84)) {
                animatedAngle = newValue ? 180 : 0
            }

            // 弹簧动画稳定后卸载隐藏面，彻底释放多余的 NSVisualEffectView 与离屏显存
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) {
                guard flipGeneration == currentGen else { return }
                isAnimatingFlip = false
            }
        }
    }
}
