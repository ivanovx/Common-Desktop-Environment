public struct AspectRatio: Equatable, Sendable {
    public let numerator: Int
    public let denominator: Int

    public init(_ numerator: Int, _ denominator: Int) {
        self.numerator = numerator
        self.denominator = denominator
    }
}

public struct ClientSizeConstraints: Equatable, Sendable {
    public var minimumWidth: Int
    public var minimumHeight: Int
    public var maximumWidth: Int?
    public var maximumHeight: Int?
    public var baseWidth: Int
    public var baseHeight: Int
    public var widthIncrement: Int
    public var heightIncrement: Int
    public var minimumAspect: AspectRatio?
    public var maximumAspect: AspectRatio?

    public init(
        minimumWidth: Int = 1,
        minimumHeight: Int = 1,
        maximumWidth: Int? = nil,
        maximumHeight: Int? = nil,
        baseWidth: Int = 0,
        baseHeight: Int = 0,
        widthIncrement: Int = 1,
        heightIncrement: Int = 1,
        minimumAspect: AspectRatio? = nil,
        maximumAspect: AspectRatio? = nil
    ) {
        let minWidth = max(minimumWidth, 1)
        let minHeight = max(minimumHeight, 1)
        self.minimumWidth = minWidth
        self.minimumHeight = minHeight
        self.maximumWidth = maximumWidth.map { max($0, minWidth) }
        self.maximumHeight = maximumHeight.map { max($0, minHeight) }
        self.baseWidth = max(baseWidth, 0)
        self.baseHeight = max(baseHeight, 0)
        self.widthIncrement = max(widthIncrement, 1)
        self.heightIncrement = max(heightIncrement, 1)
        let validMinimumAspect = minimumAspect.flatMap {
            $0.numerator > 0 && $0.denominator > 0 ? $0 : nil
        }
        let validMaximumAspect = maximumAspect.flatMap {
            $0.numerator > 0 && $0.denominator > 0 ? $0 : nil
        }
        if let validMinimumAspect, let validMaximumAspect,
           Double(validMinimumAspect.numerator) / Double(validMinimumAspect.denominator)
            > Double(validMaximumAspect.numerator) / Double(validMaximumAspect.denominator) {
            // Contradictory PAspect hints cannot be satisfied. Ignore the pair
            // rather than oscillating between impossible width/height fixes.
            self.minimumAspect = nil
            self.maximumAspect = nil
        } else {
            self.minimumAspect = validMinimumAspect
            self.maximumAspect = validMaximumAspect
        }
    }

    public func constrain(width: Int, height: Int) -> (width: Int, height: Int) {
        var constrainedWidth = dimension(
            width,
            minimum: minimumWidth,
            maximum: maximumWidth,
            base: baseWidth,
            increment: widthIncrement
        )
        var constrainedHeight = dimension(
            height,
            minimum: minimumHeight,
            maximum: maximumHeight,
            base: baseHeight,
            increment: heightIncrement
        )
        if let minimumAspect {
            let lowerBound = Double(minimumAspect.numerator) / Double(minimumAspect.denominator)
            if Double(constrainedWidth) / Double(constrainedHeight) < lowerBound {
                let requestedWidth = Int((Double(constrainedHeight) * lowerBound).rounded(.up))
                if requestedWidth <= (maximumWidth ?? Int.max) {
                    constrainedWidth = dimension(
                        requestedWidth,
                        minimum: minimumWidth,
                        maximum: maximumWidth,
                        base: baseWidth,
                        increment: widthIncrement
                    )
                } else {
                    constrainedHeight = dimension(
                        Int((Double(constrainedWidth) / lowerBound).rounded(.down)),
                        minimum: minimumHeight,
                        maximum: maximumHeight,
                        base: baseHeight,
                        increment: heightIncrement
                    )
                }
            }
        }
        if let maximumAspect {
            let upperBound = Double(maximumAspect.numerator) / Double(maximumAspect.denominator)
            if Double(constrainedWidth) / Double(constrainedHeight) > upperBound {
                let requestedHeight = Int((Double(constrainedWidth) / upperBound).rounded(.up))
                if requestedHeight <= (maximumHeight ?? Int.max) {
                    constrainedHeight = dimension(
                        requestedHeight,
                        minimum: minimumHeight,
                        maximum: maximumHeight,
                        base: baseHeight,
                        increment: heightIncrement
                    )
                } else {
                    constrainedWidth = dimension(
                        Int((Double(constrainedHeight) * upperBound).rounded(.down)),
                        minimum: minimumWidth,
                        maximum: maximumWidth,
                        base: baseWidth,
                        increment: widthIncrement
                    )
                }
            }
        }
        return (constrainedWidth, constrainedHeight)
    }

    private func dimension(_ value: Int, minimum: Int, maximum: Int?, base: Int, increment: Int) -> Int {
        let upper = max(minimum, maximum ?? Int(Int32.max))
        let clamped = min(max(value, minimum), upper)
        let first = base >= minimum ? base : base + ((minimum - base + increment - 1) / increment) * increment
        guard first <= upper else { return clamped }
        if clamped < first { return first }
        return first + ((clamped - first) / increment) * increment
    }
}
