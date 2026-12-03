import Foundation

@main
struct RideChartSmoke {
    static func main() {
        let empty = RideChartSeries([])
        precondition(empty.nearest(to: 0.5) == nil && empty.drawingSamples(including: nil).isEmpty)
        let single = RideChartSeries([18])
        precondition(single.nearest(to: 0) == 0 && single.nearest(to: 1) == 0)
        precondition(single.progress(for: single.samples[0]) == 0.5)

        var values = Array(repeating: 32.0, count: 1_001)
        values[333] = 104.7
        values[660] = -12.0
        values[679] = 33.1
        let long = RideChartSeries(values)
        let drawing = long.drawingSamples(including: nil)
        precondition(drawing.count <= 500)
        precondition(drawing.first?.index == 0 && drawing.last?.index == 1_000, "首尾读数相同也不能丢失末点")
        precondition(drawing.contains { $0.value == 104.7 } && drawing.contains { $0.value == -12 })
        precondition(long.nearest(to: -1) == 0 && long.nearest(to: 2) == 1_000)
        precondition(long.nearest(to: 0.679) == 679)
        precondition(long.samples[679].value == 33.1 && long.progress(for: long.samples[679]) == 0.679)

        let sparse = RideChartSeries(Array(repeating: 1, count: 20), drawingLimit: 4)
        precondition(!sparse.drawingSamples(including: nil).contains { $0.index == 7 })
        precondition(sparse.drawingSamples(including: 7).map(\.index) == [0, 1, 7, 19], "图中游标必须落在实际采样点上")

        let withMissing = RideChartSeries([10, .nan, .infinity, 22, 27])
        precondition(withMissing.nearest(to: .nan) == nil)
        precondition(withMissing.nearest(to: 0.25) == 0 && withMissing.nearest(to: 0.5) == 1)
        precondition(withMissing.samples[1] == .init(index: 3, value: 22))
        precondition(withMissing.progress(for: withMissing.samples[1]) == 0.75, "跳过无效值时保留实际横坐标")
        print("骑行曲线原始采样取值、范围边界与长记录降采样测试通过")
    }
}
