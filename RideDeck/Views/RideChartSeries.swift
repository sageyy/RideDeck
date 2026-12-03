import Foundation

/// 选中读数使用原始采样索引；仅绘制时降采样，避免长途记录滑动时过度重绘。
struct RideChartSeries {
    struct Sample: Equatable {
        let index: Int
        let value: Double
    }

    let samples: [Sample]
    let minimum: Double
    let maximum: Double
    private let drawingIndices: [Int]
    private let sourceCount: Int

    init(_ values: [Double], drawingLimit: Int = 500) {
        let valid = values.enumerated().compactMap { entry in
            entry.element.isFinite ? Sample(index: entry.offset, value: entry.element) : nil
        }
        samples = valid
        sourceCount = values.count
        minimum = valid.lazy.map(\.value).min() ?? 0
        maximum = valid.lazy.map(\.value).max() ?? 0
        let limit = max(4, drawingLimit)
        guard valid.count > limit else {
            drawingIndices = Array(valid.indices)
            return
        }
        // 每组保留最低、最高点，且保留首尾；不把末点相同的数值误当成同一个采样。
        let bucketCount = (limit - 2) / 2
        let interiorCount = valid.count - 2
        var indices = [0]
        for bucket in 0..<bucketCount {
            let start = 1 + bucket * interiorCount / bucketCount
            let end = 1 + (bucket + 1) * interiorCount / bucketCount
            var low = start, high = start
            for index in (start + 1)..<end {
                if valid[index].value < valid[low].value { low = index }
                if valid[index].value > valid[high].value { high = index }
            }
            indices.append(min(low, high))
            if low != high { indices.append(max(low, high)) }
        }
        indices.append(valid.count - 1)
        drawingIndices = indices
    }

    func progress(for sample: Sample) -> Double {
        guard samples.count > 1, sourceCount > 1 else { return 0.5 }
        return Double(sample.index) / Double(sourceCount - 1)
    }

    /// 返回 samples 中最接近手指横向位置的有效采样，跳过无效值。
    func nearest(to progress: Double) -> Int? {
        guard !samples.isEmpty, progress.isFinite else { return nil }
        let target = min(1, max(0, progress)) * Double(sourceCount - 1)
        var low = 0, high = samples.count
        while low < high {
            let mid = low + (high - low) / 2
            if Double(samples[mid].index) < target { low = mid + 1 }
            else { high = mid }
        }
        if low == 0 { return 0 }
        if low == samples.count { return samples.count - 1 }
        let left = target - Double(samples[low - 1].index)
        let right = Double(samples[low].index) - target
        return left < right ? low - 1 : low
    }

    func drawingSamples(including selected: Int?) -> [Sample] {
        var indices = drawingIndices
        if let selected, samples.indices.contains(selected),
           let next = indices.firstIndex(where: { $0 >= selected }), indices[next] != selected {
            indices.insert(selected, at: next)
        }
        return indices.map { samples[$0] }
    }
}
